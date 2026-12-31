//! User-selected CPA API base. Redirects and URL credentials are never accepted.
use crate::storage::R;
use employee_config_core::SecretString;
use serde_json::{json, Value};
use std::{
    collections::BTreeSet, os::windows::process::CommandExt, path::PathBuf, process::Command,
    time::Duration,
};
pub const BASE: &str = "https://cpa.aishui.ren/v1";
pub(crate) const ETHERGATE: &str = "https://ethergate.cn/v1";
pub const DEFAULT: &str = "gpt-6.3-astra";
pub const PROVIDER: &str = "cpa_aishui";
pub fn codex_exe() -> Option<PathBuf> {
    let root = dirs::data_local_dir()?.join("OpenAI/Codex/bin");
    let latest = std::fs::read_dir(&root)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| {
            e.file_name()
                .to_str()
                .is_some_and(|n| n.len() == 16 && n.chars().all(|c| c.is_ascii_hexdigit()))
        })
        .map(|e| e.path().join("codex.exe"))
        .filter(|p| p.is_file())
        .max_by_key(|p| p.metadata().and_then(|m| m.modified()).ok());
    latest.or_else(|| {
        let p = root.join("codex.exe");
        p.is_file().then_some(p)
    })
}
fn version() -> String {
    codex_exe()
        .and_then(|p| {
            Command::new(p)
                .arg("--version")
                .creation_flags(0x08000000)
                .output()
                .ok()
        })
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .and_then(|s| s.trim().strip_prefix("codex-cli ").map(String::from))
        .filter(|v| {
            v.len() < 64
                && v.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b".-+".contains(&b))
        })
        .unwrap_or_default()
}
pub struct Catalog {
    pub bytes: Vec<u8>,
    pub visible: Vec<String>,
    pub total: usize,
}
pub(crate) fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 200
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"-._:/@+()".contains(&b))
}
// Require an unambiguous per-model capability, not a guessed model prefix.
pub(crate) fn declared_models(list: &Value, endpoint: &str) -> BTreeSet<String> {
    let mut seen = BTreeSet::new();
    let mut result = BTreeSet::new();
    for row in list["data"].as_array().into_iter().flatten() {
        let Some(id) = row["id"].as_str().filter(|s| valid_id(s)) else { continue };
        if !seen.insert(id) {
            result.remove(id);
        } else if row["supported_endpoint_types"].as_array().is_some_and(|types|
            types.iter().all(Value::is_string) && types.iter().any(|v| v == endpoint)
        ) {
            result.insert(id.to_owned());
        }
    }
    result
}

pub(crate) fn list_ok(value: &Value) -> bool {
    value.get("error").is_none() && value["success"] != false
        && value["data"].as_array().is_some_and(|rows| !rows.is_empty() && rows.len() <= 4096)
}

impl Catalog {
    pub fn parse(response: Value, ids: Option<&BTreeSet<String>>) -> R<Self> {
        let rows = response["models"]
            .as_array()
            .filter(|r| !r.is_empty() && r.len() <= 4096)
            .ok_or("服务器没有返回有效的 Codex 模型目录")?;
        let mut models = Vec::new();
        let mut seen = BTreeSet::new();
        let mut visible = Vec::new();
        for m in rows {
            let slug = m["slug"]
                .as_str()
                .filter(|s| valid_id(s))
                .ok_or("模型标识无效")?;
            if ids.is_some_and(|set| !set.contains(slug)) {
                continue;
            }
            if !seen.insert(slug) {
                return Err("服务端模型目录存在重复记录".into());
            }
            if !m["display_name"].is_string()
                || !m["visibility"].is_string()
                || !m["supported_in_api"].is_boolean()
                || !m["priority"].is_number()
                || !m["supported_reasoning_levels"].is_array()
                || !m["base_instructions"].is_string()
            {
                return Err("模型目录字段不完整，已保留原配置".into());
            }
            if m["visibility"] == "list" && m["supported_in_api"] == true {
                visible.push(slug.to_owned())
            }
            models.push(m);
        }
        if visible.is_empty() {
            return Err("当前 Key 暂无可用 Codex 模型".into());
        }
        let bytes =
            serde_json::to_vec(&json!({"models": models})).map_err(|_| "模型目录序列化失败")?;
        Ok(Self {
            bytes,
            visible,
            total: models.len(),
        })
    }
    pub fn preferred(&self) -> String {
        self.visible
            .iter()
            .find(|s| s.as_str() == DEFAULT)
            .unwrap_or(&self.visible[0])
            .clone()
    }
}
// Test the exact catalog with the locally installed engine, without using the
// user's Codex settings, credentials, project or model cache.
#[derive(Debug, PartialEq)]
enum Compatibility {
    Accepted,
    NoAudio,
}
const INCOMPATIBLE: &str = "当前 Codex 无法加载模型目录，请更新 Codex。已保留原配置。";
const PROBE_ERROR: &str = "无法完成 Codex 兼容性检查，请稍后重试";
fn engine_output(exe: &std::path::Path, home: &std::path::Path, bundled: bool) -> R<(bool, String)> {
    use std::io::{Read, Seek, SeekFrom};
    use std::process::Stdio;
    let mut output = tempfile::tempfile().map_err(|_| PROBE_ERROR)?;
    let capture = Stdio::from(output.try_clone().map_err(|_| PROBE_ERROR)?);
    let errors = Stdio::from(output.try_clone().map_err(|_| PROBE_ERROR)?);
    let mut child = Command::new(exe)
        .args(if bundled { &["debug", "models", "--bundled"][..] } else { &["debug", "models"][..] })
        .current_dir(home)
        .env("CODEX_HOME", home)
        .env_remove("OPENAI_API_KEY")
        .env_remove("CODEX_API_KEY")
        .env_remove("OPENAI_BASE_URL")
        .creation_flags(0x08000000)
        .stdin(Stdio::null())
        .stdout(if bundled { capture } else { Stdio::null() })
        .stderr(if bundled { Stdio::null() } else { errors })
        .spawn()
        .map_err(|_| PROBE_ERROR)?;
    let start = std::time::Instant::now();
    let success = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status.success(),
            Ok(None) if start.elapsed() < Duration::from_secs(20) => {
                std::thread::sleep(Duration::from_millis(50))
            }
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(PROBE_ERROR.into());
            }
        }
    };
    output.seek(SeekFrom::Start(0)).map_err(|_| PROBE_ERROR)?;
    let mut detail = String::new();
    output
        .take(if bundled { 16 * 1024 * 1024 } else { 16384 })
        .read_to_string(&mut detail)
        .map_err(|_| PROBE_ERROR)?;
    Ok((success, detail))
}

fn bundled_catalog(ids: BTreeSet<String>) -> R<Catalog> {
    let exe = codex_exe().ok_or("此网关未提供专用目录，请先安装新版 Codex 再配置")?;
    let home = tempfile::tempdir().map_err(|_| PROBE_ERROR)?;
    let (success, text) = engine_output(&exe, home.path(), true)?;
    if !success { return Err(INCOMPATIBLE.into()); }
    let manifest = serde_json::from_str(&text).map_err(|_| INCOMPATIBLE)?;
    Catalog::parse(manifest, Some(&ids))
}

fn probe(exe: &std::path::Path, bytes: &[u8]) -> R<Compatibility> {
    let home = tempfile::tempdir().map_err(|_| PROBE_ERROR)?;
    let file = home.path().join("models.json");
    std::fs::write(&file, bytes).map_err(|_| PROBE_ERROR)?;
    let mut cfg = toml_edit::DocumentMut::new();
    cfg["model_catalog_json"] = toml_edit::value(file.to_str().ok_or(PROBE_ERROR)?);
    cfg["model_provider"] = toml_edit::value(PROVIDER);
    cfg["model_providers"] = toml_edit::Item::Table(toml_edit::Table::new());
    cfg["model_providers"][PROVIDER] = toml_edit::Item::Table(toml_edit::Table::new());
    cfg["model_providers"][PROVIDER]["name"] = toml_edit::value("CPA");
    cfg["model_providers"][PROVIDER]["wire_api"] = toml_edit::value("responses");
    // No real API endpoint or authentication is needed to parse the local catalog.
    cfg["model_providers"][PROVIDER]["base_url"] = toml_edit::value("http://127.0.0.1:1/v1");
    std::fs::write(home.path().join("config.toml"), cfg.to_string()).map_err(|_| PROBE_ERROR)?;
    let (success, detail) = engine_output(exe, home.path(), false)?;
    if success { return Ok(Compatibility::Accepted); }
    if detail.contains("model_catalog_json")
        && detail.contains("unknown variant `audio`")
        && detail.contains("expected `text` or `image`")
    {
        Ok(Compatibility::NoAudio)
    } else {
        Err(INCOMPATIBLE.into())
    }
}

impl Catalog {
    fn adapt(&mut self, mut check: impl FnMut(&[u8]) -> R<Compatibility>) -> R<()> {
        if check(&self.bytes)? == Compatibility::Accepted {
            return Ok(());
        }
        let mut catalog: Value = serde_json::from_slice(&self.bytes).map_err(|_| INCOMPATIBLE)?;
        let mut modified = false;
        for row in catalog["models"].as_array_mut().ok_or(INCOMPATIBLE)? {
            if let Some(inputs) = row
                .get_mut("input_modalities")
                .and_then(Value::as_array_mut)
            {
                let count = inputs.len();
                inputs.retain(|v| v != "audio");
                if inputs.len() < count {
                    if inputs.is_empty() {
                        return Err(INCOMPATIBLE.into());
                    }
                    modified = true;
                }
            }
        }
        if !modified {
            return Err(INCOMPATIBLE.into());
        }
        let candidate = serde_json::to_vec(&catalog).map_err(|_| INCOMPATIBLE)?;
        if check(&candidate)? != Compatibility::Accepted {
            return Err(INCOMPATIBLE.into());
        }
        self.bytes = candidate;
        Ok(())
    }
    pub async fn for_installed_engine(mut self) -> R<Self> {
        if let Some(exe) = codex_exe() {
            return tokio::task::spawn_blocking(move || {
                self.adapt(|bytes| probe(&exe, bytes))?;
                Ok(self)
            })
            .await
            .map_err(|_| PROBE_ERROR)?;
        }
        Ok(self)
    }
}

pub const TEMPORARY: &str = "CPA 暂时不可用，请稍后重试";
pub const NET: &str = "无法连接 CPA，请检查网络后重试";
pub(crate) const UNSUPPORTED: &str = "网关不支持此请求";
pub(crate) async fn get(req: reqwest::RequestBuilder) -> R<Value> {
    read_response(req.send().await.map_err(|_| NET)?).await
}
pub(crate) async fn read_response(mut r: reqwest::Response) -> R<Value> {
    match r.status().as_u16() {
        200 => (),
        401 => return Err("Key 无效或已停用".into()),
        403 => return Err("当前 Key 无访问权限".into()),
        429 => return Err("请求过于频繁，请稍后重试".into()),
        400 | 404 | 405 | 422 => return Err(UNSUPPORTED.into()),
        500..=599 => return Err(TEMPORARY.into()),
        _ => return Err("无法获取模型列表，请检查服务状态".into()),
    }
    let mut body = Vec::new();
    while let Some(chunk) = r.chunk().await.map_err(|_| NET)? {
        if body.len() + chunk.len() > 16 * 1024 * 1024 {
            return Err("模型目录超出大小限制".into());
        }
        body.extend_from_slice(&chunk)
    }
    serde_json::from_slice(&body).map_err(|_| "CPA 返回的模型目录格式无效".into())
}
pub fn endpoint(input: &str) -> R<String> {
    const INVALID: &str = "请填写 HTTPS 接口地址，不含账号、参数或片段。HTTP 仅限本机。";
    let text = input.trim().trim_end_matches('/');
    if text.len() > 1024 || !text.bytes().all(|b| b.is_ascii_alphanumeric() || b":/[]-._~".contains(&b))
        || text.split('/').any(|part| matches!(part, "." | ".."))
        || !text.starts_with("https://") && !text.starts_with("http://")
        || text.contains(":///")
    {
        return Err(INVALID.into());
    }
    let mut url = reqwest::Url::parse(text).map_err(|_| INVALID)?;
    let host = url.host_str().ok_or(INVALID)?;
    if url.port() == Some(0)
        || url.scheme() == "http" && !matches!(host, "localhost" | "127.0.0.1" | "[::1]")
    {
        return Err(INVALID.into());
    }
    if url.path() == "/" {
        url.set_path("/v1");
    }
    Ok(url.to_string())
}

pub(crate) async fn model_list(client: &reqwest::Client, base: &str, token: &str) -> R<Value> {
    let request = || client.get(format!("{base}/models")).bearer_auth(token);
    let list = get(request()).await?;
    // New API populates endpoint metadata on the first pricing request.
    // Never attach the user's bearer token to this public, same-origin route.
    if let Some(prefix) = base.strip_suffix("/v1") {
        if list_ok(&list) && list["success"] == true && list["object"] == "list"
            && list.get("models").is_none() && list["data"].as_array().is_some_and(|rows|
                rows.iter().all(|r| r["supported_endpoint_types"].as_array().is_some_and(Vec::is_empty)))
            && get(client.get(format!("{prefix}/api/pricing"))).await
                .is_ok_and(|v| v["success"] == true)
        {
            return get(request()).await;
        }
    }
    Ok(list)
}

fn catalog_query<'a>(base: &str, version: &'a str) -> (&'static str, &'a str) {
    if !version.is_empty() {
        ("client_version", version)
    } else if base == ETHERGATE {
        // EtherGate requires a nonempty client_version to select the Codex schema.
        ("client_version", "0.0.0")
    } else {
        ("format", "codex")
    }
}

pub async fn fetch(key: &SecretString, base: &str) -> R<Catalog> {
    let base = endpoint(base)?;
    let token = key.expose_secret().trim();
    if token.is_empty() || token.len() > 2048 || !token.bytes().all(|b| b.is_ascii_graphic()) {
        return Err("请检查 API Key 格式".into());
    }
    let client = reqwest::Client::builder()
        .https_only(base.starts_with("https:"))
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(20))
        .build()
        .map_err(|_| NET)?;
    let request = || client.get(format!("{base}/models")).bearer_auth(token);
    let plain = model_list(&client, &base, token).await?;
    let ids = plain["data"]
        .as_array()
        .ok_or("无法解析模型列表")?
        .iter()
        .filter_map(|entry| entry["id"].as_str().map(String::from))
        .collect::<BTreeSet<_>>();
    if ids.is_empty() {
        return Err("当前 Key 暂无可用模型".into());
    }
    let version = version();
    let param = catalog_query(&base, &version);
    let response = get(request().query(&[param])).await?;
    if response.get("models").is_some() {
        return Catalog::parse(response, Some(&ids));
    }
    let permitted = fallback_ids(&plain, &response)?;
    tokio::task::spawn_blocking(move || bundled_catalog(permitted))
        .await.map_err(|_| PROBE_ERROR)?
}

fn fallback_ids(plain: &Value, response: &Value) -> R<BTreeSet<String>> {
    const INVALID: &str = "服务器没有返回有效的 Codex 模型目录";
    if response.get("models").is_some() || !list_ok(plain) || !list_ok(response) {
        return Err(INVALID.into());
    }
    let mut ids = declared_models(plain, "openai-response");
    let current = declared_models(response, "openai-response");
    ids.retain(|id| current.contains(id));
    if ids.is_empty() { return Err(INVALID.into()); }
    Ok(ids)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_ethergate_uses_unknown_version_for_preconfiguration() {
        assert_eq!(catalog_query(ETHERGATE, ""), ("client_version", "0.0.0"));
        assert_eq!(catalog_query(ETHERGATE, "0.178.0-alpha.5"), ("client_version", "0.178.0-alpha.5"));
        for base in [BASE, "https://ethergate.cn.example/v1", "https://ethergate.cn/custom/v1"] {
            assert_eq!(catalog_query(base, ""), ("format", "codex"));
        }
    }
    #[test]
    fn validates_api_bases() {
        assert_eq!(endpoint(" https://CPA.aishui.ren/ ").unwrap(), BASE);
        assert_eq!(endpoint("http://127.0.0.1:8317/path/v1/").unwrap(), "http://127.0.0.1:8317/path/v1");
        for bad in ["", "file:///test", "http://api.example/v1", "https://key@ex.com",
                    "https://ex.com/v1?q=x", "https://ex.com/#x", "https://ex.com/../v1",
                    "http://localhost.example/", "https://bad host", "https://a:0"] {
            assert!(endpoint(bad).is_err(), "{bad}");
        }
    }
    #[test]
    fn only_explicit_responses_in_both_lists_can_use_bundled_metadata() {
        let item = |id: &str| json!({"id":id, "supported_endpoint_types":["openai-response"]});
        let a = json!({"data":[item("ok"), item("denied"), item("dup"), item("dup"),
            {"id":"chat","supported_endpoint_types":["openai"]}]});
        let b = json!({"data":[item("ok"), item("dup"), item("chat"), item("new")]});
        assert_eq!(fallback_ids(&a, &b).unwrap(), BTreeSet::from(["ok".to_owned()]));
        for bad in [json!({"data":[{"id":"ok"}]}), json!({"data":[item("ok")],"models":[]}),
                    json!({"data":[item("ok")],"success":false}), json!({"data":[item("ok")],"error":{}})] {
            assert!(fallback_ids(&a, &bad).is_err());
        }
    }
    #[test]
    fn installed_codex_can_parse_local_intersection() {
        let Some(exe) = codex_exe() else { return };
        // The installed engine may predate our preferred model.
        let home = tempfile::tempdir().unwrap();
        let (ok, text) = engine_output(&exe, home.path(), true).unwrap();
        assert!(ok);
        let local = Catalog::parse(serde_json::from_str(&text).unwrap(), None).unwrap();
        let selected = local.preferred();
        let ids = BTreeSet::from([selected.clone(), "unknown-fixture".to_owned()]);
        let catalog = bundled_catalog(ids).unwrap();
        assert_eq!(catalog.visible, [selected]);
        let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        assert!(rt.block_on(catalog.for_installed_engine()).is_ok());
    }
    fn row(name: &str) -> Value {
        json!({"slug":name,"priority":1,"visibility":"list","supported_in_api":true,"display_name":name,"supported_reasoning_levels":[],"base_instructions":""})
    }
    #[test]
    fn respects_key_and_visibility() {
        let mut image = row("image");
        image["visibility"] = json!("hide");
        let c = Catalog::parse(
            json!({"models":[row("other"),row(DEFAULT),image,row("denied")]}),
            Some(&["other".into(), "image".into(), DEFAULT.into()].into()),
        )
        .unwrap();
        assert_eq!(c.total, 3);
        assert_eq!(c.visible, vec!["other", DEFAULT]);
        assert_eq!(c.preferred(), DEFAULT)
    }
    #[test]
    fn rejects_bad_snapshots() {
        for rows in [
            json!([]),
            json!([row("x"), row("x")]),
            json!([{"slug":"oops"}]),
        ] {
            assert!(Catalog::parse(json!({"models":rows}), None).is_err())
        }
    }

    #[test]
    fn engine_probe_is_nondestructive_and_narrow() {
        let mut model = row(DEFAULT);
        model["input_modalities"] = json!(["text", "image", "audio"]);
        model["description"] = json!("audio");
        let mut cat = Catalog::parse(json!({"models":[model]}), None).unwrap();
        let before = cat.bytes.clone();
        cat.adapt(|_| Ok(Compatibility::Accepted)).unwrap();
        assert_eq!(before, cat.bytes);
        assert!(cat.adapt(|_| Ok(Compatibility::NoAudio)).is_err());
        assert_eq!(before, cat.bytes);
        let mut attempts = 0;
        cat.adapt(|data| {
            attempts += 1;
            Ok(if data == before {
                Compatibility::NoAudio
            } else {
                Compatibility::Accepted
            })
        })
        .unwrap();
        assert_eq!(attempts, 2);
        let after: Value = serde_json::from_slice(&cat.bytes).unwrap();
        assert_eq!(
            after["models"][0]["input_modalities"],
            json!(["text", "image"])
        );
        assert_eq!(after["models"][0]["description"], "audio");
        assert_eq!(cat.preferred(), DEFAULT);
    }
    #[test]
    fn never_turn_audio_only_into_text() {
        let mut m = row("voice");
        m["input_modalities"] = json!(["audio"]);
        let mut cat = Catalog::parse(json!({"models":[m]}), None).unwrap();
        assert!(cat.adapt(|_| Ok(Compatibility::NoAudio)).is_err());
    }
}
