//! Claude Code uses the Messages protocol and a separate, encrypted per-directory profile.
use crate::{
    catalog::{self, DEFAULT, NET},
    profile::{self, Status, Summary},
    storage::{check_path, hash, protect, read, Paths, Target, IO, R},
};
use employee_config_core::SecretString;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{path::Path, time::Duration};
use zeroize::{Zeroize, Zeroizing};

const BAD: &str = "Claude Code 备份无法读取";
const FORMAT: &str = "无法解析 Claude Code 的 settings.json，未修改配置";
const CONFLICT: &str = "Claude Code 已有其他认证或配置被修改，已保留原设置";
const UNSUPPORTED: &str = "未找到支持 Messages 计数接口的模型，未修改配置";
const ENV: [&str; 5] = ["ANTHROPIC_BASE_URL", "ANTHROPIC_MODEL", "ANTHROPIC_DEFAULT_HAIKU_MODEL",
    "ANTHROPIC_DEFAULT_SONNET_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL"];
const AUTH: [&str; 8] = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN",
    "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
    "ANTHROPIC_CUSTOM_HEADERS", "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR"];

#[derive(Serialize, Deserialize)]
struct Profile {
    id: String,
    key: String,
    original: Option<String>,
    installed: String,
    summary: Summary,
}
impl Drop for Profile {
    fn drop(&mut self) {
        self.key.zeroize();
        self.original.zeroize();
        self.installed.zeroize();
    }
}

fn decode(p: &Paths, data: &[u8]) -> R<Profile> {
    let pr: Profile = serde_json::from_slice(&protect(data, false)?).map_err(|_| BAD)?;
    if pr.id != p.id { return Err(BAD.into()); }
    Ok(pr)
}
fn load(p: &Paths) -> R<Profile> {
    decode(p, &read(&p.state())?.ok_or("请先配置 Claude Code")?)
}
fn settings(data: Option<&[u8]>) -> R<Value> {
    let v: Value = serde_json::from_slice(data.unwrap_or(b"{}")).map_err(|_| FORMAT)?;
    if !v.is_object() || v.get("env").is_some_and(|e| !e.is_object()) {
        return Err(FORMAT.into());
    }
    Ok(v)
}
fn check_owned(doc: &Value, saved: Option<&Profile>) -> R<()> {
    if AUTH.iter().any(|k| doc["env"].get(*k).is_some()) { return Err(CONFLICT.into()); }
    if let Some(pr) = saved {
        let prior = settings(Some(pr.installed.as_bytes()))?;
        if ["apiKeyHelper","model"].iter().any(|k| doc.get(*k) != prior.get(*k))
            || ENV.iter().any(|k| doc["env"].get(*k) != prior["env"].get(*k)) {
            return Err(CONFLICT.into());
        }
    } else if doc.get("apiKeyHelper").is_some() || doc["env"].get(ENV[0]).is_some() {
        return Err(CONFLICT.into());
    }
    Ok(())
}
fn pretty(v: &Value) -> R<String> {
    serde_json::to_string_pretty(v).map(|s| s + "\n").map_err(|_| FORMAT.into())
}
fn scope(p: &Paths, base: &str) -> String {
    hash(format!("{}\n{base}", p.id).as_bytes())
}
// Keep the shared account address for key binding. Only Messages uses this prefix.
fn messages_base(base: &str) -> R<&str> {
    if base == catalog::ETHERGATE {
        return Ok("https://ethergate.cn/anthropic");
    }
    base.strip_suffix("/v1").ok_or_else(|| "Claude Code 接口地址需以 /v1 结尾".into())
}

fn ethergate_model(data: &Value) -> R<&'static str> {
    // EtherGate has no count_tokens route. Only use its known Messages route
    // when the authenticated catalog grants access to this exact model.
    const FLASH: &str = "deepseek-official/deepseek-flash";
    if catalog::list_ok(data) && data.get("success").is_none_or(|v| v == true)
        && data["data"].as_array().is_some_and(|rows| {
            rows.iter().all(Value::is_object)
                && rows.iter().filter(|m| m["id"] == FLASH).count() == 1
        })
    {
        return Ok(FLASH);
    }
    Err("当前 Key 暂无可用于 Claude Code 的 EtherGate 模型，已保留原配置".into())
}

fn configure(doc: &mut Value, p: &Paths, s: &Summary, exe: &Path) -> R<()> {
    let path = exe.to_str().ok_or(IO)?.replace('\\', "/");
    if !exe.is_absolute() || path.chars().any(|c| c.is_control() || "\"%!$\u{60}".contains(c)) {
        return Err("请将 CPA 安装到不含特殊字符的路径".into());
    }
    let gateway = messages_base(&s.api_url)?;
    doc["apiKeyHelper"] = json!(format!("\"{path}\" --claude-auth {}", scope(p, &s.api_url)));
    // Claude Code removes redundant model overrides on launch.
    doc.as_object_mut().ok_or(FORMAT)?.remove("model");
    doc["env"][ENV[0]] = json!(gateway);
    for name in &ENV[1..] { doc["env"][*name] = json!(s.model); }
    Ok(())
}

pub fn info() -> R<Status> {
    let p = Paths::claude()?;
    let _guard = p.lock()?;
    let profile = read(&p.state())?.as_deref().map(|b| decode(&p, b)).transpose()?;
    let warning = profile.as_ref().and_then(|pr| {
        read(&p.config()).and_then(|raw| settings(raw.as_deref()))
            .and_then(|v| check_owned(&v, Some(pr))).err()
    });
    Ok(Status {
        history: p.prior_addresses()?, detected: crate::detection::claude(), configured: profile.is_some(),
        summary: profile.as_ref().map(|pr| pr.summary.clone()), warning })
}
pub fn auth(tag: &str) -> R<SecretString> {
    let p = Paths::claude()?;
    let pr = load(&p)?;
    if tag != scope(&p, &pr.summary.api_url) { return Err("请重新启动 Claude Code".into()); }
    if let Ok(url) = std::env::var("ANTHROPIC_BASE_URL") {
        if messages_base(&pr.summary.api_url)? != url.trim_end_matches('/') {
            return Err(CONFLICT.into());
        }
    }
    check_owned(&settings(read(&p.config())?.as_deref())?, Some(&pr))?;
    Ok(SecretString::new(pr.key.clone()))
}
pub fn saved_key(base: &str) -> R<SecretString> {
    let p = Paths::claude()?;
    auth(&scope(&p, &catalog::endpoint(base)?))
}
fn candidates(data: &Value) -> Vec<String> {
    let mut models = data["data"].as_array().into_iter().flatten()
        .filter_map(|m| m["id"].as_str()).filter(|id| catalog::valid_id(id))
        .map(str::to_owned).collect::<Vec<_>>();
    models.sort();
    models.dedup();
    models.reverse();
    models.sort_by_key(|id| {
        if id.starts_with("claude-sonnet") { 0 } else if id.starts_with("claude-") { 1 }
        else if id == DEFAULT { 2 } else { 3 }
    });
    models
}

pub async fn verify(key: &SecretString, base: &str) -> R<Summary> {
    let base = catalog::endpoint(base)?;
    if !base.ends_with("/v1") { return Err("Claude Code 接口地址需以 /v1 结尾".into()); }
    let token = key.expose_secret().trim();
    if token.is_empty() || token.len() > 2048 || !token.bytes().all(|c| c.is_ascii_graphic()) {
        return Err("请检查 API Key 格式".into());
    }
    let client = reqwest::Client::builder().https_only(base.starts_with("https:"))
        .redirect(reqwest::redirect::Policy::none()).timeout(Duration::from_secs(15))
        .build().map_err(|_| NET)?;
    let data = catalog::model_list(&client, &base, token).await?;
    let models = candidates(&data);
    if models.is_empty() { return Err("当前 Key 暂无可用模型".into()); }
    if base == catalog::ETHERGATE {
        let model = ethergate_model(&data)?.to_string();
        return Ok(Summary { models: vec![model.clone()], model, api_url: base,
            total: models.len(), ..Default::default() });
    }
    // Only a missing count route can use an explicit Messages declaration.
    // Verification never generates billable replies.
    let declared = catalog::declared_models(&data, "anthropic");
    let mut fallback = None;
    for id in models.iter().take(4) {
        let response = client.post(format!("{base}/messages/count_tokens"))
            .header("anthropic-version", "2023-06-01").header("x-api-key", token)
            .json(&json!({"model":id,"messages":[{"role":"user","content":"ok"}]})).send().await.map_err(|_| NET)?;
        if matches!(response.status().as_u16(), 404 | 405) {
            if fallback.is_none() && catalog::list_ok(&data) && declared.contains(id) {
                fallback = Some(id.clone());
            }
            continue;
        }
        match catalog::read_response(response).await {
            Ok(v) if v["input_tokens"].as_u64().is_some() => return Ok(Summary {
                model: id.clone(), models: vec![id.clone()], api_url: base, total: models.len(),
                ..Default::default()
            }),
            Err(e) if e != catalog::UNSUPPORTED => return Err(e),
            _ => continue,
        }
    }
    let id = fallback.ok_or(UNSUPPORTED)?;
    Ok(Summary { model: id.clone(), models: vec![id], api_url: base, total: models.len(),
        ..Default::default() })
}
pub async fn update(change: Option<(Option<SecretString>, String)>) -> R<Summary> {
    let p = Paths::claude()?;
    let (old, raw) = {
        let _guard = p.lock()?;
        (read(&p.state())?, read(&p.config())?)
    };
    let prior = old.as_deref().map(|b| decode(&p, b)).transpose()?;
    check_owned(&settings(raw.as_deref())?, prior.as_ref())?;
    let syncing = change.is_none();
    let (key, base) = match change {
        Some((Some(k), url)) => (k, url),
        Some((None, url)) => (crate::tools::switch_key(&p, &url, prior.as_ref().map(|s| &s.summary))?, url),
        None => {
            let pr = prior.as_ref().ok_or("请先配置 Claude Code")?;
            (SecretString::new(pr.key.clone()), pr.summary.api_url.clone())
        }
    };
    let summary = verify(&key, &base).await?;
    let _guard = p.lock()?;
    save(&p, old.as_deref(), raw.as_deref(), &key, summary, &std::env::current_exe().map_err(|_| IO)?, syncing)
}
fn save(p: &Paths, old: Option<&[u8]>, raw: Option<&[u8]>, key: &SecretString,
        mut summary: Summary, exe: &Path, syncing: bool) -> R<Summary> {
    let prior = old.map(|b| decode(p, b)).transpose()?;
    let mut doc = settings(raw)?;
    check_owned(&doc, prior.as_ref())?;
    // A second copy of CPA must never take over the installed credential helper
    // just because the tray performed a catalog refresh on startup.
    let installed = if syncing {
        let pr = prior.as_ref().ok_or(BAD)?;
        if pr.summary.api_url != summary.api_url { return Err(CONFLICT.into()); }
        let gateway = messages_base(&summary.api_url)?;
        if pr.summary.model == summary.model && doc["env"][ENV[0]] == gateway {
            std::str::from_utf8(raw.ok_or(CONFLICT)?).map_err(|_| FORMAT)?.to_owned()
        } else {
            doc["env"][ENV[0]] = json!(gateway);
            for name in &ENV[1..] { doc["env"][*name] = json!(summary.model); }
            pretty(&doc)?
        }
    } else {
        configure(&mut doc, p, &summary, exe)?;
        pretty(&doc)?
    };
    let original = match prior.as_ref() {
        Some(pr) => pr.original.clone(),
        None => raw.map(|b| String::from_utf8(b.to_vec()).map_err(|_| FORMAT)).transpose()?,
    };
    summary.updated = profile::now();
    summary.changed = raw != Some(installed.as_bytes()) ||
        prior.as_ref().is_none_or(|pr| pr.key != key.expose_secret().trim());
    let pr = Profile { id: p.id.clone(), key: key.expose_secret().trim().to_owned(),
        original, installed, summary: summary.clone() };
    let blob = protect(&Zeroizing::new(serde_json::to_vec(&pr).map_err(|_| BAD)?), true)?;
    check_path(&p.home)?;
    std::fs::create_dir_all(&p.home).map_err(|_| IO)?;
    let previous = prior.as_ref().map(|s| s.summary.api_url.as_str()).filter(|url| *url != summary.api_url);
    p.commit_gateway(&[(Target::State, old, Some(&blob)), (Target::Config, raw, Some(pr.installed.as_bytes()))], previous)?;
    Ok(summary)
}

pub fn restore(p: &Paths) -> R<()> {
    let _guard = p.lock()?;
    let blob = read(&p.state())?.ok_or(BAD)?;
    let pr = decode(p, &blob)?;
    let raw = read(&p.config())?;
    let mut doc = settings(raw.as_deref())?;
    check_owned(&doc, Some(&pr))?;
    let original = pr.original.as_deref().map(str::as_bytes);
    let before = settings(original)?;
    for k in ["model", "apiKeyHelper"] {
        if let Some(v) = before.get(k) { doc[k] = v.clone(); }
        else { doc.as_object_mut().unwrap().remove(k); }
    }
    for k in ENV {
        if let Some(v) = before["env"].get(k) { doc["env"][k] = v.clone(); }
        else { doc["env"].as_object_mut().unwrap().remove(k); }
    }
    if before.get("env").is_none() && doc["env"] == json!({}) {
        doc.as_object_mut().unwrap().remove("env");
    }
    let merged = pretty(&doc)?;
    let restored = if doc == before { original } else { Some(merged.as_bytes()) };
    p.commit(&[(Target::Config, raw.as_deref(), restored), (Target::State, Some(&blob), None)])
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    #[test]
    fn ethergate_messages_are_bound_to_the_exact_gateway_and_grant() {
        assert_eq!(messages_base(catalog::ETHERGATE).unwrap(), "https://ethergate.cn/anthropic");
        assert_eq!(messages_base("https://ethergate.cn/custom/v1").unwrap(), "https://ethergate.cn/custom");
        let model = "deepseek-official/deepseek-flash";
        let row = json!({"id":model});
        assert_eq!(ethergate_model(&json!({"data":[row]})).unwrap(), model);
        for invalid in [json!({"data":[{"id":"deepseek/deepseek-flash"}]}),
                        json!({"data":[row,row]}), json!({"data":[row],"error":{}}),
                        json!({"data":[row],"success":false}),
                        json!({"data":[row],"success":"false"}), json!({"data":[row,null]})] {
            assert!(ethergate_model(&invalid).is_err());
        }
    }
    #[test]
    fn ethergate_settings_sync_and_restore_keep_the_account_url() {
        let dir = tempfile::tempdir().unwrap();
        let p = Paths::new_claude(dir.path().join("home"), dir.path().join("profiles")).unwrap();
        fs::create_dir_all(&p.home).unwrap();
        let original = br#"{"env":{"OTHER":"keep"},"theme":"dark"}"#;
        fs::write(p.config(), original).unwrap();
        let update = |sync| {
            let _guard = p.lock()?;
            let summary = Summary { api_url: catalog::ETHERGATE.into(),
                model: "deepseek-official/deepseek-flash".into(), ..Default::default() };
            save(&p, read(&p.state())?.as_deref(), read(&p.config())?.as_deref(),
                 &SecretString::new("test-fixture"), summary, Path::new(r"C:\Test\CPA.exe"), sync)
        };
        assert!(update(false).unwrap().changed);
        let saved = fs::read_to_string(p.config()).unwrap();
        let doc = settings(Some(saved.as_bytes())).unwrap();
        assert_eq!(doc["env"]["ANTHROPIC_BASE_URL"], "https://ethergate.cn/anthropic");
        assert_eq!(doc["env"]["OTHER"], "keep");
        assert_eq!(load(&p).unwrap().summary.api_url, catalog::ETHERGATE);
        assert!(doc["apiKeyHelper"].as_str().unwrap().ends_with(&scope(&p, catalog::ETHERGATE)));
        assert!(!saved.contains("test-fixture"));
        assert!(!update(true).unwrap().changed);
        let edited = saved.replace("ethergate.cn/anthropic", "example.org/other");
        fs::write(p.config(), &edited).unwrap();
        assert!(update(true).is_err());
        assert_eq!(fs::read_to_string(p.config()).unwrap(), edited);
        fs::write(p.config(), saved).unwrap();
        restore(&p).unwrap();
        assert_eq!(fs::read(p.config()).unwrap(), original);
    }
    #[test]
    fn verifies_only_declared_messages_if_counting_is_absent() {
        use std::io::{BufRead, BufReader, Read, Write};
        use std::net::TcpListener;
        let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        for (code, capability, allowed) in [
            (404, "anthropic", true), (405, "anthropic", true), (404, "openai", false),
            (401, "anthropic", false), (403, "anthropic", false), (422, "anthropic", false),
            (429, "anthropic", false), (500, "anthropic", false), (200, "openai", true),
        ] {
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            let base = format!("http://{}/custom/v1", listener.local_addr().unwrap());
            let task = std::thread::spawn(move || {
                for count in [false, true] {
                    let (mut stream, _) = listener.accept().unwrap();
                    stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
                    let mut req = BufReader::new(&stream);
                    let mut line = String::new();
                    req.read_line(&mut line).unwrap();
                    let path = if count { "POST /custom/v1/messages/count_tokens " } else { "GET /custom/v1/models " };
                    assert!(line.starts_with(path));
                    let mut len = 0;
                    loop {
                        line.clear();
                        assert_ne!(req.read_line(&mut line).unwrap(), 0);
                        if line == "\r\n" { break; }
                        if let Some(value) = line.to_lowercase().strip_prefix("content-length:") {
                            len = value.trim().parse::<usize>().unwrap();
                        }
                    }
                    req.read_exact(&mut vec![0;len]).unwrap();
                    let (status, body) = if count {
                        (code, json!({"input_tokens":1}))
                    } else {
                        (200, json!({"data":[{"id":"claude-sonnet-test","supported_endpoint_types":[capability]}]}))
                    };
                    let body = body.to_string();
                    write!(stream, "HTTP/1.1 {status} Test\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()).unwrap();
                }
            });
            let result = rt.block_on(verify(&SecretString::new("local-fixture"), &base));
            assert_eq!(result.is_ok(), allowed, "count status {code}, endpoint {capability}");
            task.join().unwrap();
        }
    }
    #[test]
    fn independent_profile_and_restore() {
        let d = tempfile::tempdir().unwrap();
        let home = d.path().join("home");
        fs::create_dir(&home).unwrap();
        let base = d.path().join("profiles");
        let codex = Paths::new(home.clone(), base.clone()).unwrap();
        let p = Paths::new_claude(home, base).unwrap();
        assert_ne!(p.dir, codex.dir);
        fs::write(codex.config(), "untouched").unwrap();
        let before = br#"{"env":{"OTHER":"1"},"model":"original","permissions":{}}"#;
        fs::write(p.config(), before).unwrap();
        let apply = || {
            let _guard = p.lock()?;
            let s = Summary { api_url: "https://example.org/abc/v1".into(), model:"claude-test".into(), ..Default::default() };
            save(&p, read(&p.state())?.as_deref(), read(&p.config())?.as_deref(),
                &SecretString::new("unit-fixture"), s, Path::new(r"C:\Test App\CPA.exe"), false)
        };
        assert!(apply().unwrap().changed);
        let text = fs::read_to_string(p.config()).unwrap();
        assert!(!text.contains("unit-fixture"));
        let doc = settings(Some(text.as_bytes())).unwrap();
        assert!(doc.get("model").is_none());
        assert_eq!(doc["env"]["ANTHROPIC_MODEL"], "claude-test");
        assert_eq!(doc["env"]["OTHER"], "1");
        assert!(text.contains("https://example.org/abc\""));
        assert!(!apply().unwrap().changed);
        let previous = fs::read(p.state()).unwrap();
        {
            let _guard = p.lock().unwrap();
            let next = Summary { api_url: "https://infistar.cc/v1".into(), model: "test-next".into(), ..Default::default() };
            save(&p, Some(&previous), Some(text.as_bytes()), &SecretString::new("second-fixture"),
                next, Path::new(r"C:\Test App\CPA.exe"), false).unwrap();
        }
        let prior = p.archived_key("https://example.org/abc/v1").unwrap().unwrap();
        assert_eq!(prior.expose_secret(), "unit-fixture");
        assert!(p.archived_key("https://example.org/v1").unwrap().is_none());
        let switched = fs::read_to_string(p.config()).unwrap();
        fs::write(p.config(), format!("{switched}\n")).unwrap();
        assert!(restore(&p).is_err());
        assert_eq!(fs::read_to_string(p.config()).unwrap(), format!("{switched}\n"));
        fs::write(p.config(), switched).unwrap();
        restore(&p).unwrap();
        assert_eq!(fs::read(p.state()).unwrap(), previous);
        assert_eq!(fs::read_to_string(p.config()).unwrap(), text);
        assert_eq!(fs::read(codex.config()).unwrap(), b"untouched");
        {
            let _guard = p.lock().unwrap();
            let state = read(&p.state()).unwrap().unwrap();
            let raw = format!("{text}\n");
            fs::write(p.config(), &raw).unwrap();
            let summary = decode(&p, &state).unwrap().summary.clone();
            let result = save(&p, Some(&state), Some(raw.as_bytes()),
                &SecretString::new("unit-fixture"), summary, Path::new(r"C:\Preview\CPA.exe"), true).unwrap();
            assert!(!result.changed);
            assert_eq!(fs::read_to_string(p.config()).unwrap(), raw);
        }
        fs::write(p.config(), text.replace("claude-test","user")).unwrap();
        assert!(apply().is_err() && restore(&p).is_err());
        fs::write(p.config(), &text).unwrap();
        restore(&p).unwrap();
        assert_eq!(fs::read(p.config()).unwrap().as_slice(), before);
        fs::remove_file(p.config()).unwrap();
        apply().unwrap();
        restore(&p).unwrap();
        assert!(!p.config().exists());
        apply().unwrap();
        let mut unrelated = settings(read(&p.config()).unwrap().as_deref()).unwrap();
        unrelated["theme"] = json!("dark");
        fs::write(p.config(), pretty(&unrelated).unwrap()).unwrap();
        apply().unwrap();
        restore(&p).unwrap();
        assert_eq!(settings(read(&p.config()).unwrap().as_deref()).unwrap(), json!({"theme":"dark"}));
        assert_eq!(fs::read_to_string(codex.config()).unwrap(), "untouched");
    }
    #[test]
    fn reject_existing_credentials_and_bad_settings() {
        assert!(settings(Some(b"[]")).is_err());
        assert!(check_owned(&json!({"env":{"ANTHROPIC_API_KEY":"other"}}), None).is_err());
        assert!(check_owned(&json!({"apiKeyHelper":"external"}), None).is_err());
        assert_eq!(candidates(&json!({"data":[{"id":"other"},{"id":"claude-sonnet-a"},{"id":"bad id"}]})),
            vec!["claude-sonnet-a","other"]);
    }
}
