use crate::{
    catalog::{self, Catalog, BASE, PROVIDER},
    storage::{check_path, hash, protect, read, Paths, Target, R},
};
use employee_config_core::SecretString;
use serde::{Deserialize, Serialize};
use std::{
    fs,
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};
use toml_edit::{value, Array, DocumentMut, Item, Table};
use zeroize::{Zeroize, Zeroizing};

const CONFLICT: &str = "Codex 配置已由其他程序修改，CPA 已暂停覆盖。请检查供应商或恢复备份";
const FORMAT: &str = "无法解析现有 config.toml，未修改配置";
const BAD: &str = "本机配置记录异常，请检查备份";
const FIELDS: [&str; 3] = ["model_provider", "model_catalog_json", "model"];
#[derive(Serialize, Deserialize)]
struct Profile {
    id: String,
    key: String,
    #[serde(default = "default_base")]
    api_url: String,
    original: Option<String>,
    installed: String,
    provider_hash: String,
    model: String,
    visible: Vec<String>,
    total: usize,
    updated: u64,
    #[serde(default)]
    missing: Vec<String>,
}
fn default_base() -> String { BASE.to_string() }

// Keep the legacy command for the original gateway. A stale Codex session must
// not retrieve a credential saved for another gateway before it restarts.
fn audience(base: &str) -> Option<String> {
    (base != BASE).then(|| hash(base.as_bytes()))
}
impl Drop for Profile {
    fn drop(&mut self) {
        self.key.zeroize();
        self.original.zeroize();
    }
}
impl Profile {
    fn encode(&self) -> R<Zeroizing<Vec<u8>>> {
        protect(
            &Zeroizing::new(serde_json::to_vec(self).map_err(|_| BAD)?),
            true,
        )
    }
    fn decode(data: &[u8], id: &str) -> R<Self> {
        let p: Self = serde_json::from_slice(&protect(data, false)?).map_err(|_| BAD)?;
        if p.id != id {
            return Err(BAD.into());
        }
        Ok(p)
    }
    fn summary(&self) -> Summary {
        Summary {
            api_url: self.api_url.clone(),
            models: self.visible.clone(),
            total: self.total,
            model: self.model.clone(),
            updated: self.updated,
            changed: false,
            pending: !self.missing.is_empty(),
        }
    }
}
#[derive(Serialize, Deserialize, Clone, Default)]
pub struct Summary {
    pub api_url: String,
    pub models: Vec<String>,
    pub total: usize,
    pub model: String,
    pub updated: u64,
    pub changed: bool,
    pub pending: bool,
}
#[derive(Serialize)]
pub struct Status {
    pub history: Vec<String>,
    pub detected: bool,
    pub configured: bool,
    pub summary: Option<Summary>,
    pub warning: Option<String>,
}
pub(crate) fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn doc(bytes: Option<&[u8]>) -> R<DocumentMut> {
    let s = std::str::from_utf8(bytes.unwrap_or_default())
        .map_err(|_| FORMAT)?
        .trim_start_matches('\u{feff}');
    s.parse().map_err(|_| FORMAT.into())
}
fn get_provider(d: &DocumentMut) -> Option<&Item> {
    d.get("model_providers")?.get(PROVIDER)
}
fn provider_hash(d: &DocumentMut) -> R<String> {
    let provider = get_provider(d).and_then(Item::as_table).ok_or(CONFLICT)?;
    // A table rendered as an Item includes its child tables only in a document.
    let mut copy = DocumentMut::new();
    copy["provider"] = Item::Table(provider.clone());
    Ok(hash(copy.to_string().trim().as_bytes()))
}
fn ensure_owned(p: &Paths, d: &DocumentMut, profile: &Profile) -> R<()> {
    if d.get("model_provider").and_then(Item::as_str) != Some(PROVIDER)
        || d.get("model_catalog_json").and_then(Item::as_str) != p.catalog().to_str()
        || provider_hash(d)? != profile.provider_hash
    {
        return Err(CONFLICT.into());
    }
    Ok(())
}
fn configure(d: &mut DocumentMut, p: &Paths, model: &str, exe: &Path, base: &str) -> R<()> {
    let mut provider = Table::new();
    provider["name"] = value("CPA");
    provider["base_url"] = value(base);
    provider["wire_api"] = value("responses");
    provider["requires_openai_auth"] = value(false);
    provider["supports_websockets"] = value(false);
    let mut auth = Table::new();
    auth["command"] = value(exe.to_str().ok_or(FORMAT)?);
    let mut args = Array::new();
    args.push("--codex-auth");
    args.push(p.id.as_str());
    if let Some(tag) = audience(base) {
        args.push(tag.as_str());
    }
    auth["args"] = value(args);
    provider["auth"] = Item::Table(auth);
    if !d.contains_key("model_providers") {
        let mut parent = Table::new();
        parent.set_implicit(true);
        d["model_providers"] = Item::Table(parent)
    }
    let providers = d["model_providers"].as_table_mut().ok_or(FORMAT)?;
    providers[PROVIDER] = Item::Table(provider);
    d["model_provider"] = value(PROVIDER);
    d["model"] = value(model);
    d["model_catalog_json"] = value(p.catalog().to_str().ok_or(FORMAT)?);
    Ok(())
}
pub fn info() -> R<Status> {
    let p = Paths::current()?;
    let _guard = p.lock()?;
    let detected = crate::detection::installed();
    let data = read(&p.state())?;
    let profile = data
        .as_deref()
        .map(|b| Profile::decode(b, &p.id))
        .transpose()?;
    let mut warning = None;
    if let Some(pr) = &profile {
        warning = doc(read(&p.config())?.as_deref())
            .and_then(|d| ensure_owned(&p, &d, pr))
            .err();
    }
    Ok(Status {
        history: p.prior_addresses()?,
        detected,
        configured: profile.is_some(),
        summary: profile.as_ref().map(Profile::summary),
        warning,
    })
}
pub fn auth(id: &str, expected: Option<&str>) -> R<SecretString> {
    if id.len() != 64 || !id.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(BAD.into());
    }
    let file = dirs::data_local_dir()
        .ok_or(BAD)?
        .join("AishuiCPA/profiles")
        .join(id)
        .join("profile.dpapi");
    let profile = Profile::decode(&read(&file)?.ok_or(BAD)?, id)?;
    if audience(&profile.api_url).as_deref() != expected {
        return Err("接口地址已变化，请重启 Codex".into());
    }
    Ok(SecretString::new(profile.key.clone()))
}
pub fn saved_key(base: &str) -> R<SecretString> {
    auth(&Paths::current()?.id, audience(base).as_deref())
}

pub async fn verify(key: SecretString, base: &str) -> R<Summary> {
    let api_url = catalog::endpoint(base)?;
    let cat = catalog::fetch(&key, &api_url).await?;
    Ok(Summary {
        api_url,
        model: cat.preferred(),
        models: cat.visible,
        total: cat.total,
        ..Default::default()
    })
}
pub async fn update(change: Option<(SecretString, String)>) -> R<Summary> {
    let p = Paths::current()?;
    let before = {
        let _guard = p.lock()?;
        read(&p.state())?
    };
    let applying = change.is_some();
    // Background sync always uses the URL and key from the same encrypted snapshot.
    let (key, base) = match change {
        Some((key, base)) => (key, catalog::endpoint(&base)?),
        None => {
            let saved = Profile::decode(before.as_deref().ok_or("请先配置 Codex")?, &p.id)?;
            (SecretString::new(saved.key.clone()), saved.api_url.clone())
        }
    };
    let cat = catalog::fetch(&key, &base).await?.for_installed_engine().await?;
    let _guard = p.lock()?;
    if read(&p.state())? != before {
        return Err("配置已更新，请重试".into());
    }
    save(
        &p,
        cat,
        applying.then_some((&key, base.as_str())),
        &std::env::current_exe().map_err(|_| BAD)?,
    )
}
fn save(p: &Paths, cat: Catalog, key: Option<(&SecretString, &str)>, exe: &Path) -> R<Summary> {
    let cfg = read(&p.config())?;
    let prev = read(&p.state())?;
    let old_models = read(&p.catalog())?;
    let mut d = doc(cfg.as_deref())?;
    let mut pr = if let Some(data) = &prev {
        let pr = Profile::decode(data, &p.id)?;
        ensure_owned(p, &d, &pr)?;
        pr
    } else {
        if key.is_none()
            || get_provider(&d).is_some()
            || old_models.is_some()
            || d.get("model_provider").and_then(Item::as_str) == Some(PROVIDER)
        {
            return Err(CONFLICT.into());
        }
        Profile {
            id: p.id.clone(),
            key: String::new(),
            api_url: default_base(),
            original: cfg
                .as_ref()
                .map(|v| String::from_utf8(v.clone()).map_err(|_| FORMAT))
                .transpose()?,
            installed: String::new(),
            provider_hash: String::new(),
            model: String::new(),
            visible: Vec::new(),
            total: 0,
            updated: 0,
            missing: Vec::new(),
        }
    };
    let previous_url = pr.api_url.clone();
    let mut changed_config = false;
    let mut exact = prev.is_none() || cfg.as_deref().map(hash).as_ref() == Some(&pr.installed);
    if let Some((k, base)) = key {
        pr.api_url = catalog::endpoint(base)?;
        pr.key = k.expose_secret().trim().to_owned();
        pr.model = cat.preferred();
        configure(&mut d, p, &pr.model, exe, &pr.api_url)?;
        changed_config = true;
    } else {
        // A temporary upstream cooldown must not immediately remove working options.
        let missing: Vec<_> = pr
            .visible
            .iter()
            .filter(|id| !cat.visible.contains(id))
            .cloned()
            .collect();
        if !missing.is_empty() && pr.missing != missing {
            pr.missing = missing;
            let data = pr.encode()?;
            p.commit(&[(Target::State, prev.as_deref(), Some(&data))])?;
            return Ok(pr.summary());
        }
        let current = d
            .get("model")
            .and_then(Item::as_str)
            .ok_or(CONFLICT)?
            .to_owned();
        if current != pr.model {
            if !cat.visible.contains(&current) {
                return Err("用户选择的模型暂不可用，已保留原配置".into());
            }
            pr.model = current;
            exact = false;
        } else if !cat.visible.contains(&current) {
            pr.model = cat.preferred();
            d["model"] = value(pr.model.clone());
            changed_config = true;
        }
    }
    pr.missing.clear();
    let new_config = if changed_config {
        d.to_string().into_bytes()
    } else {
        cfg.clone().ok_or(CONFLICT)?
    };
    let parsed = doc(Some(&new_config))?;
    pr.provider_hash = provider_hash(&parsed)?;
    ensure_owned(p, &parsed, &pr)?;
    if exact {
        pr.installed = hash(&new_config)
    }
    pr.total = cat.total;
    pr.visible = cat.visible;
    pr.updated = now();
    let encrypted = pr.encode()?;
    check_path(&p.home)?;
    fs::create_dir_all(&p.home).map_err(|_| "无法创建 Codex 目录")?;
    p.commit_gateway(&[
        (Target::Catalog, old_models.as_deref(), Some(&cat.bytes)),
        (Target::State, prev.as_deref(), Some(&encrypted)),
        (Target::Config, cfg.as_deref(), Some(&new_config)),
    ], (prev.is_some() && previous_url != pr.api_url).then_some(previous_url.as_str()))?;
    let mut summary = pr.summary();
    summary.changed = cfg.as_ref() != Some(&new_config)
        || old_models.as_ref() != Some(&cat.bytes)
        || key.is_some();
    Ok(summary)
}
pub fn restore_at(p: &Paths) -> R<()> {
    let _guard = p.lock()?;
    let blob = read(&p.state())?.ok_or("尚未配置 CPA")?;
    let pr = Profile::decode(&blob, &p.id)?;
    let cfg = read(&p.config())?.ok_or(CONFLICT)?;
    let mut current = doc(Some(&cfg))?;
    ensure_owned(p, &current, &pr)?;
    let restored = if hash(&cfg) == pr.installed {
        pr.original.as_ref().map(|s| s.as_bytes().to_vec())
    } else {
        // Preserve unrelated edits to projects, MCP, hooks and approval policy.
        let original = doc(pr.original.as_ref().map(|s| s.as_bytes()))?;
        for k in FIELDS {
            if let Some(old) = original.get(k) {
                current[k] = old.clone()
            } else {
                current.remove(k);
            }
        }
        let providers = current["model_providers"].as_table_mut().ok_or(FORMAT)?;
        providers.remove(PROVIDER);
        if providers.is_empty() && !original.contains_key("model_providers") {
            current.remove("model_providers");
        }
        Some(current.to_string().into_bytes())
    };
    doc(restored.as_deref())?;
    let models = read(&p.catalog())?;
    p.commit(&[
        (Target::Config, Some(&cfg), restored.as_deref()),
        (Target::Catalog, models.as_deref(), None),
        (Target::State, Some(&blob), None),
    ])
}
#[cfg(test)]
mod tests {
    use super::*;
    fn setup() -> (tempfile::TempDir, Paths) {
        let t = tempfile::tempdir().unwrap();
        let p = Paths::new(t.path().join("home"), t.path().join("base")).unwrap();
        fs::create_dir_all(&p.home).unwrap();
        (t, p)
    }
    fn cat(ids: &[&str]) -> Catalog {
        Catalog {
            bytes: serde_json::to_vec(ids).unwrap(),
            visible: ids.iter().map(|s| s.to_string()).collect(),
            total: ids.len(),
        }
    }
    fn change(p: &Paths, ids: &[&str], first: bool) -> R<Summary> {
        let _guard = p.lock()?;
        let token = SecretString::new("fixture-secret");
        save(
            p,
            cat(ids),
            first.then_some((&token, BASE)),
            Path::new(r"C:\Program Files\CPA\CPA.exe"),
        )
    }
    #[test]
    fn custom_endpoint_round_trip_and_legacy_profile() {
        let (_t, p) = setup();
        change(&p, &["a"], true).unwrap();
        let original = [p.state(), p.config(), p.catalog()].map(|path| fs::read(path).unwrap());
        let mut old = serde_json::to_value(Profile::decode(&read(&p.state()).unwrap().unwrap(), &p.id).unwrap()).unwrap();
        old.as_object_mut().unwrap().remove("api_url");
        assert_eq!(serde_json::from_value::<Profile>(old).unwrap().api_url, BASE);
        let token = SecretString::new("new-synthetic");
        save(&p, cat(&["b"]), Some((&token, "https://alt.example/test/v1/")), Path::new(r"C:\CPA.exe")).unwrap();
        let synced = change(&p, &["b"], false).unwrap();
        assert_eq!(synced.api_url, "https://alt.example/test/v1");
        let config = fs::read_to_string(p.config()).unwrap();
        assert!(config.contains(&synced.api_url));
        assert!(config.contains(&audience(&synced.api_url).unwrap()));
        assert_eq!(audience(BASE), None);
        assert_ne!(audience(&synced.api_url), audience("https://other.example/v1"));
        assert_eq!(p.prior_addresses().unwrap(), vec![BASE]);
        assert!(p.archived_key("https://unrelated.example/v1").unwrap().is_none());
        assert_eq!(p.archived_key(BASE).unwrap().unwrap().expose_secret(), "fixture-secret");
        restore_at(&p).unwrap();
        assert_eq!([p.state(), p.config(), p.catalog()].map(|path| fs::read(path).unwrap()), original);
        assert!(p.prior_addresses().unwrap().is_empty());
        restore_at(&p).unwrap();
        assert!(!p.config().exists());
    }

    #[test]
    fn initial_sync_remove_restore() {
        let (_t, p) = setup();
        let orig = b"# keep\r\nmodel = 'old'\r\n[projects.demo]\r\ntrust_level='trusted'\r\n";
        fs::write(p.config(), orig).unwrap();
        let m = change(&p, &["alt", catalog::DEFAULT], true).unwrap();
        assert_eq!(m.model, catalog::DEFAULT);
        assert!(!fs::read_to_string(p.config())
            .unwrap()
            .contains("fixture-secret"));
        assert!(
            change(&p, &["new", "alt", catalog::DEFAULT], false)
                .unwrap()
                .changed
        );
        assert!(
            !change(&p, &["new", "alt", catalog::DEFAULT], false)
                .unwrap()
                .changed
        );
        assert!(change(&p, &["alt"], false).unwrap().pending);
        assert_eq!(change(&p, &["alt"], false).unwrap().model, "alt");
        restore_at(&p).unwrap();
        assert_eq!(fs::read(p.config()).unwrap(), orig);
        assert!(!p.catalog().exists() && !p.state().exists());
    }
    #[test]
    fn conflict_and_merge() {
        let (_t, p) = setup();
        change(&p, &["test"], true).unwrap();
        let bytes = fs::read_to_string(p.config()).unwrap();
        fs::write(p.config(), bytes.replace("cpa_aishui", "other")).unwrap();
        assert!(change(&p, &["new"], false).is_err());
        assert!(restore_at(&p).is_err());
        fs::write(
            p.config(),
            format!("{bytes}\n[projects.new]\ntrust_level='trusted'\n"),
        )
        .unwrap();
        restore_at(&p).unwrap();
        let after = fs::read_to_string(p.config()).unwrap();
        assert!(after.contains("projects.new") && !after.contains("cpa_aishui"));
    }
    #[test]
    fn no_config_and_bad_config() {
        let (_t, p) = setup();
        change(&p, &["test"], true).unwrap();
        restore_at(&p).unwrap();
        assert!(!p.config().exists());
        fs::write(p.config(), "[invalid").unwrap();
        assert!(change(&p, &["test"], true).is_err());
        assert_eq!(fs::read_to_string(p.config()).unwrap(), "[invalid");
    }
}
