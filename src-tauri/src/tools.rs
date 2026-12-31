//! Tool-specific projections adapted from CC Switch (MIT, Jason Young).
//! See third_party/cc-switch/{LICENSE,ADAPTATIONS.md}. All writes use CPA's DPAPI journal.
use crate::{
    catalog::{self, DEFAULT, NET},
    profile::{self, Status, Summary},
    storage::{check_path, hash, protect, read, Paths, Target, IO, R},
};
use employee_config_core::SecretString;
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::{
    env, fs,
    path::{Path, PathBuf},
    time::Duration,
};
use zeroize::{Zeroize, Zeroizing};

const BAD: &str = "工具的加密备份无法读取";
const CONFLICT: &str = "检测到已有 CPA 配置或外部修改，已保留原设置";
const FORMAT: &str = "配置格式不兼容，已保留原文件。请检查 JSON 和配置目录";
const ID: &str = "aishui-cpa";

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Debug)]
#[serde(rename_all = "lowercase")]
pub enum Tool {
    OpenCode,
    OpenClaw,
    Pi,
    Hermes,
    Desktop,
    Gemini,
    Grok,
    Mcode,
    Kimi,
    Dsh,
    Agy,
    Omp,
    Copilot,
    Workbuddy,
    Codebuddy,
    Zcode,
    Qoder,
    Stepcode,
}
pub const TOOLS: [Tool; 18] = [Tool::OpenCode, Tool::OpenClaw, Tool::Pi, Tool::Hermes,
    Tool::Desktop, Tool::Gemini, Tool::Grok, Tool::Mcode, Tool::Kimi, Tool::Dsh, Tool::Agy, Tool::Omp, Tool::Copilot, Tool::Workbuddy, Tool::Codebuddy, Tool::Zcode, Tool::Qoder, Tool::Stepcode];

fn dir(name: &str) -> Option<PathBuf> {
    env::var_os(name)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
}
impl Tool {
    pub fn name(self) -> &'static str {
        match self {
            Self::OpenCode => "opencode",
            Self::OpenClaw => "openclaw",
            Self::Pi => "pi",
            Self::Hermes => "hermes",
            Self::Desktop => "desktop",
            Self::Gemini => "gemini",
            Self::Grok => "grok",
            Self::Mcode => "mcode",
            Self::Kimi => "kimi",
            Self::Dsh => "dsh",
            Self::Agy => "agy",
            Self::Omp => "omp",
            Self::Copilot => "copilot",
            Self::Workbuddy => "workbuddy",
            Self::Codebuddy => "codebuddy",
            Self::Zcode => "zcode",
            Self::Qoder => "qoder",
            Self::Stepcode => "stepcode",
        }
    }
    fn paths(self) -> R<Paths> {
        #[cfg(test)]
        if let Some(root) = dir("CPA_TEST_ROOT") {
            if !root.join(".isolated").is_file() { return Err(IO.into()); }
            let sub = if self == Self::Hermes { "agent" } else { self.name() };
            return self.at(root.join(sub), root.join("profiles"));
        }
        let h = dirs::home_dir().ok_or(IO)?;
        let home = match self {
            Self::OpenCode => dir("XDG_CONFIG_HOME")
                .unwrap_or_else(|| h.join(".config"))
                .join("opencode"),
            Self::OpenClaw => dir("OPENCLAW_STATE_DIR").unwrap_or_else(|| h.join(".openclaw")),
            Self::Hermes => {
                if dir("HERMES_DATA_DIR_SUFFIX").is_some() { return Err(HERMES_FORMAT.into()); }
                dir("HERMES_HOME").unwrap_or(dirs::data_local_dir().ok_or(IO)?.join("hermes"))
            }
            Self::Desktop => dirs::data_local_dir().ok_or(IO)?.join("Claude-3p/configLibrary"),
            Self::Gemini => h.join(".gemini"),
            Self::Grok => dir("GROK_HOME").unwrap_or_else(|| h.join(".grok")),
            Self::Mcode => dir("MINIMAX_DATA_DIR").unwrap_or_else(|| h.join(".minimax")),
            Self::Kimi => dir("KIMI_CODE_HOME").unwrap_or_else(|| h.join(".kimi-code")),
            Self::Dsh => dir("DSH_HOME").unwrap_or_else(|| h.join(".dsh")),
            Self::Agy => h.join(".gemini/config"),
            Self::Omp => h.join(".omp/agent"),
            Self::Copilot => dir("COPILOT_HOME").unwrap_or_else(|| h.join(".copilot")),
            Self::Workbuddy => dir("WORKBUDDY_CONFIG_DIR").unwrap_or_else(|| h.join(".workbuddy")),
            Self::Codebuddy => dir("CODEBUDDY_CONFIG_DIR").unwrap_or_else(|| h.join(".codebuddy")),
            Self::Zcode => h.join(".zcode/v2"),
            Self::Qoder => {
                let global = h.join(".qoder");
                let cn = h.join(".qoder-cn");
                if global.exists() && cn.exists() { return Err("检测到两个 Qoder 版本，已保留两份配置".into()); }
                if cn.exists() || (!global.exists() && self.has_cli("qodercn")) { cn } else { global }
            },
            Self::Stepcode => h.join(".stepcode"),
            Self::Pi => dir("PI_CODING_AGENT_DIR").unwrap_or_else(|| h.join(".pi/agent")),
        };
        let base = dirs::data_local_dir().ok_or(IO)?.join("AishuiCPA/profiles");
        self.at(home, base)
    }
    fn at(self, home: PathBuf, base: PathBuf) -> R<Paths> {
        let mut p = Paths::new(home, base.clone())?;
        p.id = format!("{}-{}", self.name(), p.id);
        p.dir = base.join(&p.id);
        check_path(&p.dir)?;
        Ok(p)
    }
    fn preview(self) -> bool {
        !matches!(self, Self::OpenCode | Self::Pi | Self::Hermes | Self::OpenClaw)
    }
    fn paired(self) -> bool {
        matches!(self, Self::OpenCode | Self::Pi | Self::Hermes | Self::Desktop | Self::Gemini | Self::Dsh)
    }
    fn detected(self) -> bool {
        if self == Self::Hermes && dirs::data_local_dir()
            .is_some_and(|d| d.join("hermes/bin/hermes.exe").is_file()) {
            return true;
        }
        let app = match self {
            Self::Desktop => Some("Claude"),
            Self::Workbuddy => Some("WorkBuddy"),
            Self::Zcode => Some("ZCode"),
            Self::Agy => Some("Antigravity"),
            Self::Dsh => Some("DeepSeek Harness"),
            _ => None,
        };
        if let Some(app) = app {
            if [dir("ProgramFiles"), dir("ProgramFiles(x86)"), dirs::data_local_dir(),
                dirs::data_local_dir().map(|p|p.join("Programs"))]
                .into_iter().flatten().any(|p| p.join(app).join(format!("{app}.exe")).is_file()) {
                return true;
            }
            if self == Self::Desktop {
                return dirs::data_local_dir().is_some_and(|p|p.join("Claude").is_dir() ||
                    p.join("Microsoft/WindowsApps/Claude.exe").is_file());
            }
            if self == Self::Workbuddy {
                return dirs::home_dir().is_some_and(|p| p.join(".workbuddy/models.json").is_file());
            }
        }
        match self {
            Self::Codebuddy => self.has_cli("codebuddy") || self.has_cli("cbc"),
            Self::Qoder => self.has_cli("qoder") || self.has_cli("qodercn"),
            Self::Mcode => self.has_cli("mcode") || self.has_cli("minimax"),
            Self::Agy => self.has_cli("agy") || self.has_cli("antigravity"),
            Self::Kimi => self.has_cli("kimi") || self.has_cli("kimi-code"),
            Self::Stepcode => self.has_cli("step") || self.has_cli("stepcode"),
            _ => self.has_cli(self.name()),
        }
    }
    fn has_cli(self, name: &str) -> bool {
        env::split_paths(&env::var_os("PATH").unwrap_or_default())
            .chain(dirs::home_dir().map(|h| h.join(".local/bin")))
            .chain(dirs::data_dir().map(|h| h.join("npm")))
            .filter(|d| d.is_absolute() && !d.to_string_lossy().starts_with(r"\\"))
            .any(|d| {
                ["exe", "cmd", "bat", "ps1"]
                    .iter()
                    .any(|ext| d.join(format!("{name}.{ext}")).is_file())
            })
    }
    // Only these paths belong to CPA. Defaults may already exist and are backed up.
    fn fields(self) -> &'static [&'static str] {
        match self {
            Self::OpenCode => &["/provider/aishui-cpa", "/model"],
            Self::OpenClaw => &[
                "/models/providers/aishui-cpa",
                "/secrets/providers/aishui-cpa",
                "/agents/defaults/model",
            ],
            Self::Pi => &["/providers/aishui-cpa"],
            _ => &[], // Whole-file snapshot.
        }
    }
}
#[derive(Serialize, Deserialize, Default, Clone, PartialEq)]
struct Files {
    config: Option<String>,
    companion: Option<String>,
}
impl Drop for Files {
    fn drop(&mut self) {
        self.config.zeroize();
        self.companion.zeroize();
    }
}
#[derive(Serialize, Deserialize)]
struct Record {
    id: String,
    key: String,
    summary: Summary,
    original: Files,
    installed: Files,
}
impl Drop for Record {
    fn drop(&mut self) {
        self.key.zeroize();
    }
}
fn decode(p: &Paths, bytes: &[u8]) -> R<Record> {
    let rec: Record = serde_json::from_slice(&protect(bytes, false)?).map_err(|_| BAD)?;
    if rec.id != p.id {
        return Err(BAD.into());
    }
    Ok(rec)
}
fn scope(p: &Paths, base: &str) -> String {
    hash(format!("{}\n{base}", p.id).as_bytes())
}
fn text(path: &Path) -> R<Option<String>> {
    read(path)?
        .map(|b| String::from_utf8(b).map_err(|_| FORMAT.into()))
        .transpose()
}
fn parse(s: &Option<String>) -> R<Value> {
    let v: Value =
        serde_json::from_str(s.as_deref().unwrap_or("{}").trim_start_matches('\u{feff}'))
            .map_err(|_| FORMAT)?;
    if !v.is_object() {
        return Err(FORMAT.into());
    }
    Ok(v)
}
fn pretty(v: &Value) -> R<String> {
    serde_json::to_string_pretty(v)
        .map(|s| s + "\n")
        .map_err(|_| FORMAT.into())
}
fn object(v: &mut Value) -> R<&mut Map<String, Value>> {
    v.as_object_mut().ok_or_else(|| FORMAT.into())
}
fn providers_mut(document: &mut Value) -> R<&mut Map<String, Value>> {
    let root = object(document)?;
    let value = root
        .entry("providers".to_string())
        .or_insert_with(|| Value::Object(Map::new()));
    object(value)
}
fn section<'a>(v: &'a mut Value, k: &str) -> R<&'a mut Value> {
    let entry = object(v)?.entry(k.to_owned()).or_insert_with(|| json!({}));
    if !entry.is_object() {
        return Err(FORMAT.into());
    }
    Ok(entry)
}

impl Files {
    fn get(t: Tool, p: &Paths) -> R<Self> {
        let overrides: &[&str] = match t {
            Tool::Copilot => &["COPILOT_PROVIDERS_CONFIG","COPILOT_PROVIDER_BASE_URL"],
            Tool::Omp => &["OMP_PROFILE","PI_PROFILE","PI_CONFIG_DIR","OMP_AGENT_DIR","PI_CODING_AGENT_DIR"],
            Tool::Stepcode => &["STEPCODE_CONFIG_DIR","STEP_CODING_AGENT_DIR"],
            Tool::Dsh => &["CPA_DSH_API_KEY"],
            Tool::Mcode => &["MAVIS_DATA_DIR"],
            _ => &[],
        };
        if t.preview() && (overrides.iter().any(|var|dir(var).is_some()) ||
            PathBuf::from(format!("{}.lock",p.config().display())).exists()) {
            return Err("检测到自定义目录、凭据覆盖或文件锁，已保留原配置".into());
        }
        if t == Tool::Hermes && text(&p.home.join("active_profile"))?
            .is_some_and(|v| !matches!(v.trim(), "" | "default")) {
            return Err(HERMES_FORMAT.into());
        }
        if t == Tool::OpenCode
            && (p.home.join("opencode.jsonc").exists()
                || dir("OPENCODE_CONFIG").is_some()
                || dir("OPENCODE_CONFIG_DIR").is_some())
            || t == Tool::OpenClaw && dir("OPENCLAW_CONFIG_PATH").is_some_and(|v| v != p.config())
        {
            return Err("检测到其他配置路径或 JSONC，请先检查工具设置".into());
        }
        Ok(Self {
            config: text(&p.config())?,
            companion: if !t.paired() {
                None
            } else {
                text(&p.companion())?
            },
        })
    }
    fn validate(&self, t: Tool, prior: Option<&Record>) -> R<()> {
        if t == Tool::Hermes || t.preview() {
            if prior.is_some_and(|pr| *self != pr.installed) { return Err(CONFLICT.into()); }
            return Ok(());
        }
        let doc = parse(&self.config)?;
        if t == Tool::OpenCode && doc.get("providers").is_some() {
            return Err("已有 OpenCode V2 格式配置，已保留原文件".into());
        }
        if t == Tool::OpenClaw
            && doc
                .pointer("/agents/defaults/models")
                .is_some_and(|v| v.as_object().is_none_or(|o| !o.is_empty()))
        {
            return Err("OpenClaw 已限制可选模型，已保留原白名单".into());
        }
        if let Some(pr) = prior {
            let old = parse(&pr.installed.config)?;
            if t.fields().iter().any(|k| doc.pointer(k) != old.pointer(k)) {
                return Err(CONFLICT.into());
            }
            if t == Tool::Pi {
                let prefs = parse(&self.companion)?;
                let prev = parse(&pr.installed.companion)?;
                if ["defaultProvider", "defaultModel"]
                    .iter()
                    .any(|k| prefs.get(*k) != prev.get(*k))
                {
                    return Err(CONFLICT.into());
                }
            } else if self.companion != pr.installed.companion {
                return Err(CONFLICT.into());
            }
        } else if doc.pointer(t.fields()[0]).is_some()
            || t == Tool::OpenClaw && doc.pointer(t.fields()[1]).is_some()
            || t == Tool::OpenCode && self.companion.is_some()
        {
            return Err(CONFLICT.into());
        }
        Ok(())
    }
    fn project(&self, t: Tool, p: &Paths, s: &Summary, exe: &Path) -> R<Self> {
        let path = exe.to_str().ok_or(IO)?;
        if !exe.is_absolute()
            || path
                .chars()
                .any(|c| c.is_control() || "\"%!$&|<>^\u{60}".contains(c))
        {
            return Err("请将 CPA 安装到不含特殊字符的目录".into());
        }
        let tag = scope(p, &s.api_url);
        let model = format!("{ID}/{}", s.model);
        let models = s
            .models
            .iter()
            .map(|id| json!({"id":id,"name":id}))
            .collect::<Vec<_>>();
        let mut doc = parse(&self.config)?;
        let companion = match t {
            Tool::OpenCode => {
                let rows = s
                    .models
                    .iter()
                    .map(|id| (id.clone(), json!({"name":id})))
                    .collect::<Map<_, _>>();
                let config = json!({"name":"CPA","api":s.api_url,"npm":"@ai-sdk/openai-compatible",
                    "options":{"baseURL":s.api_url},"models":rows});
                section(&mut doc, "provider")?[ID] = config;
                doc["model"] = json!(model);
                let args = json!([path, tag, s.api_url]);
                Some(format!(
                    "const [exe, tag, endpoint] = {args};\n{}",
                    include_str!("opencode.js")
                ))
            }
            Tool::OpenClaw => {
                let provider_config = json!({"baseUrl":s.api_url,"api":"openai-completions",
                    "apiKey":{"source":"exec","provider":ID,"id":"client"},"models":models});
                let root = object(&mut doc)?;
                let models = root
                    .entry("models".to_string())
                    .or_insert_with(|| json!({"mode":"merge","providers":{}}));
                providers_mut(models)?.insert(ID.to_string(), provider_config);
                providers_mut(section(&mut doc,"secrets")?)?.insert(ID.to_string(),json!({
                    "source":"exec","command":path,"args":["--tool-auth","openclaw",tag],
                    "passEnv":["USERPROFILE","LOCALAPPDATA","APPDATA","SYSTEMROOT","OPENCLAW_STATE_DIR","OPENCLAW_CONFIG_PATH"],
                    "jsonOnly":true
                }));
                let defaults = section(section(&mut doc, "agents")?, "defaults")?;
                let mut choice = defaults
                    .get("model")
                    .filter(|v| v.is_object())
                    .cloned()
                    .unwrap_or_else(|| json!({}));
                choice["primary"] = json!(model);
                defaults["model"] = choice;
                None
            }
            Tool::Pi => {
                let cmd = format!("!\"{}\" --tool-auth pi {tag}", path.replace('\\', "/"));
                providers_mut(&mut doc)?.insert(ID.to_owned(),json!({"baseUrl":s.api_url,"api":"openai-completions","apiKey":cmd,"models":models}));
                let mut prefs = parse(&self.companion)?;
                prefs["defaultProvider"] = json!(ID);
                prefs["defaultModel"] = json!(s.model);
                Some(pretty(&prefs)?)
            }
            _ => return Err(BAD.into()),
        };
        Ok(Self {
            config: Some(pretty(&doc)?),
            companion,
        })
    }
    fn restore(&self, t: Tool, original: &Files) -> R<Files> {
        if t == Tool::Hermes || t.preview() { return Ok(original.clone()); }
        let mut config = undo(&self.config, &original.config, t.fields())?;
        if t == Tool::OpenClaw && parse(&original.config)?.get("models").is_none() {
            let mut v = parse(&config)?;
            if v["models"] == json!({"mode":"merge"}) {
                object(&mut v)?.remove("models");
                config = if v == parse(&original.config)? {
                    original.config.clone()
                } else {
                    Some(pretty(&v)?)
                };
            }
        }
        let companion = if t == Tool::Pi {
            undo(
                &self.companion,
                &original.companion,
                &["/defaultProvider", "/defaultModel"],
            )?
        } else {
            original.companion.clone()
        };
        Ok(Files { config, companion })
    }
    fn commit(
        &self,
        t: Tool,
        p: &Paths,
        old: Option<&[u8]>,
        new: Option<&[u8]>,
        next: &Files,
        previous: Option<&str>,
    ) -> R<()> {
        let mut parts = vec![(
            Target::Config,
            self.config.as_deref().map(str::as_bytes),
            next.config.as_deref().map(str::as_bytes),
        )];
        if t.paired() {
            parts.push((
                Target::Companion,
                self.companion.as_deref().map(str::as_bytes),
                next.companion.as_deref().map(str::as_bytes),
            ));
        }
        parts.push((Target::State, old, new));
        p.commit_gateway(&parts, previous)
    }
}
// Remove empty parent objects only when CPA created them, preserving unrelated edits.
fn undo(now: &Option<String>, old: &Option<String>, fields: &[&str]) -> R<Option<String>> {
    let mut doc = parse(now)?;
    let before = parse(old)?;
    for &field in fields {
        if let Some(value) = before.pointer(field) {
            *doc.pointer_mut(field).ok_or(CONFLICT)? = value.clone();
        } else {
            let mut path = field;
            while let Some((parent, leaf)) = path.rsplit_once('/') {
                let group = object(doc.pointer_mut(parent).ok_or(CONFLICT)?)?;
                group.remove(leaf);
                if !group.is_empty() || before.pointer(parent).is_some() {
                    break;
                }
                path = parent;
            }
        }
    }
    if doc == before {
        Ok(old.clone())
    } else {
        Ok(Some(pretty(&doc)?))
    }
}

pub fn info(t: Tool) -> R<Status> {
    let p = t.paths()?;
    let _guard = p.lock()?;
    let rec = read(&p.state())?
        .as_deref()
        .map(|b| decode(&p, b))
        .transpose()?;
    let warning = rec
        .as_ref()
        .and_then(|r| Files::get(t, &p).and_then(|f| f.validate(t, Some(r))).err());
    Ok(Status {
        history: p.prior_addresses()?,
        detected: t.detected(),
        configured: rec.is_some(),
        summary: rec.as_ref().map(|r| r.summary.clone()),
        warning,
    })
}

fn credential(t: Tool, tag: &str) -> R<SecretString> {
    let p = t.paths()?;
    let _guard = p.lock()?;
    let rec = decode(&p, &read(&p.state())?.ok_or(BAD)?)?;
    if tag != scope(&p, &rec.summary.api_url) {
        return Err(CONFLICT.into());
    }
    Files::get(t, &p)?.validate(t, Some(&rec))?;
    Ok(SecretString::new(rec.key.clone()))
}
pub fn auth(name: &str, tag: &str) -> R<()> {
    use std::io::{self, Read, Write};
    let t = TOOLS.into_iter().find(|t| t.name() == name && *t != Tool::Hermes && !t.preview()).ok_or(BAD)?;
    if t == Tool::OpenClaw {
        let req: Value = serde_json::from_reader(io::stdin().lock().take(4096)).map_err(|_| BAD)?;
        if req["protocolVersion"] != 1 || req["provider"] != ID || req["ids"] != json!(["client"]) {
            return Err(BAD.into());
        }
    }
    let key = credential(t, tag)?;
    let mut out = io::stdout().lock();
    if t == Tool::OpenClaw {
        out.write_all(br#"{"protocolVersion":1,"values":{"client":"#)
            .map_err(|_| IO)?;
        serde_json::to_writer(&mut out, key.expose_secret()).map_err(|_| IO)?;
        out.write_all(b"}}\n").map_err(|_| IO)?;
    } else {
        out.write_all(key.expose_secret().as_bytes())
            .map_err(|_| IO)?;
    }
    Ok(())
}
pub fn switch_key(p: &Paths, base: &str, prior: Option<&Summary>) -> R<SecretString> {
    let url = catalog::endpoint(base)?;
    if prior.is_some_and(|s| s.api_url == url) { return Err("已配置，请刷新再试".into()); }
    if let Some(key) = p.archived_key(&url)? { return Ok(key); }
    if let Ok(key) = saved_key(&url) { return Ok(key); }
    for candidate in [Paths::current(), Paths::claude()].into_iter()
        .chain(TOOLS.into_iter().map(|t| t.paths())).flatten() {
        if let Ok(Some(key)) = candidate.archived_key(&url) { return Ok(key); }
    }
    Err("当前地址没有可复用的 Key，请重新输入。".into())
}
pub fn saved_key(base: &str) -> R<SecretString> {
    let url = catalog::endpoint(base)?;
    if let Ok(key) = profile::saved_key(&url) {
        return Ok(key);
    }
    if let Ok(key) = crate::claude::saved_key(&url) {
        return Ok(key);
    }
    for t in TOOLS {
        if let Ok(p) = t.paths() {
            if let Ok(k) = credential(t, &scope(&p, &url)) {
                return Ok(k);
            }
        }
    }
    Err("当前地址没有可复用的 Key，请重新输入".into())
}

fn select(data: Value, api_url: String) -> R<Summary> {
    let rows = data["data"]
        .as_array()
        .filter(|a| a.len() <= 4096)
        .ok_or(FORMAT)?;
    let mut models = rows
        .iter()
        .filter_map(|m| m["id"].as_str())
        .filter(|id| {
            let name = id.to_ascii_lowercase();
            catalog::valid_id(id)
                && !["__proto__", "prototype", "constructor"].contains(id)
                && ![
                    "embedding",
                    "rerank",
                    "whisper",
                    "tts-",
                    "audio",
                    "realtime",
                    "image",
                    "moderation",
                    "transcribe",
                    "dall-e",
                    "sora-",
                ]
                .iter()
                .any(|v| name.contains(v))
        })
        .map(str::to_owned)
        .collect::<Vec<_>>();
    models.sort();
    models.dedup();
    let model = models
        .iter()
        .find(|id| id.as_str() == DEFAULT)
        .or_else(|| models.first())
        .ok_or("当前 Key 暂无可用文本模型")?
        .clone();
    Ok(Summary {
        api_url,
        model,
        models,
        total: rows.len(),
        ..Default::default()
    })
}
pub async fn verify(t: Tool, key: &SecretString, base: &str) -> R<Summary> {
    let base = catalog::endpoint(base)?;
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
    let data = catalog::get(client.get(format!("{base}/models")).bearer_auth(token)).await?;
    let mut endpoints = Map::new();
    if let Some(rows) = data["data"].as_array() {
        for row in rows {
            if let (Some(id), Some(types)) = (row["id"].as_str(), row.get("supported_endpoint_types")) {
                endpoints.insert(id.to_string(), types.clone());
            }
        }
    }
    let mut summary = select(data, base)?;
    if t.preview() { project_native(t, &mut summary, None, endpoints)?; }
    Ok(summary)
}

pub async fn update(t: Tool, change: Option<(Option<SecretString>, String)>) -> R<Summary> {
    let p = t.paths()?;
    let (old, files) = {
        let _guard = p.lock()?;
        (read(&p.state())?, Files::get(t, &p)?)
    };
    let prior = old.as_deref().map(|b| decode(&p, b)).transpose()?;
    files.validate(t, prior.as_ref())?;
    let (key, base) = match change {
        Some((Some(key), base)) => (key, base),
        Some((None, base)) => (switch_key(&p, &base, prior.as_ref().map(|s| &s.summary))?, base),
        None => {
            let pr = prior.as_ref().ok_or("请先配置工具")?;
            (
                SecretString::new(pr.key.clone()),
                pr.summary.api_url.clone(),
            )
        }
    };
    let summary = verify(t, &key, &base).await?;
    let _guard = p.lock()?;
    save(
        t,
        &p,
        old.as_deref(),
        &files,
        &key,
        summary,
        &env::current_exe().map_err(|_| IO)?,
    )
}
fn save(
    t: Tool,
    p: &Paths,
    old: Option<&[u8]>,
    files: &Files,
    key: &SecretString,
    mut summary: Summary,
    exe: &Path,
) -> R<Summary> {
    let prior = old.map(|b| decode(p, b)).transpose()?;
    files.validate(t, prior.as_ref())?;
    let original = prior
        .as_ref()
        .map(|r| r.original.clone())
        .unwrap_or_else(|| files.clone());
    let installed = if t.preview() {
        project_native(t, &mut summary, Some((&original, key.expose_secret().trim())), Map::new())?
    } else if t == Tool::Hermes {
        hermes_files(&original, &summary, key.expose_secret().trim())?
    } else {
        files.project(t, p, &summary, exe)?
    };
    summary.updated = profile::now();
    summary.changed = files != &installed
        || prior
            .as_ref()
            .is_none_or(|r| r.key != key.expose_secret().trim());
    let rec = Record {
        id: p.id.clone(),
        key: key.expose_secret().trim().to_owned(),
        summary: summary.clone(),
        original,
        installed,
    };
    let blob = protect(
        &Zeroizing::new(serde_json::to_vec(&rec).map_err(|_| BAD)?),
        true,
    )?;
    let folder = if t == Tool::OpenCode {
        p.home.join("plugins")
    } else if t == Tool::Dsh {
        p.home.join("profiles/desktop")
    } else {
        p.home.clone()
    };
    check_path(&folder)?;
    fs::create_dir_all(&folder).map_err(|_| IO)?;
    if Files::get(t, p)? != *files {
        return Err(CONFLICT.into());
    }
    let previous = prior.as_ref().map(|s| s.summary.api_url.as_str()).filter(|url| *url != summary.api_url);
    files.commit(t, p, old, Some(&blob), &rec.installed, previous)?;
    Ok(summary)
}
pub fn restore(t: Tool) -> R<()> {
    restore_at(t, &t.paths()?)
}
fn restore_at(t: Tool, p: &Paths) -> R<()> {
    let _guard = p.lock()?;
    let old = read(&p.state())?.ok_or(BAD)?;
    let rec = decode(p, &old)?;
    let current = Files::get(t, p)?;
    current.validate(t, Some(&rec))?;
    let after = current.restore(t, &rec.original)?;
    current.commit(t, p, Some(&old), None, &after, None)
}

fn project_native(
    tool: Tool,
    summary: &mut Summary,
    write: Option<(&Files, &str)>,
    endpoints: Map<String, Value>,
) -> R<Files> {
    use std::ffi::{c_char, CStr};
    extern "C" {
        fn cpa_project(request: *const c_char, status: *mut i32) -> *mut c_char;
        fn cpa_project_free(result: *mut c_char);
    }
    #[derive(Serialize)]
    struct Input<'a> {
        tool: Tool,
        ids: &'a [String],
        preferred: &'a str,
        api: &'a str,
        endpoints: Map<String, Value>,
        #[serde(skip_serializing_if = "Option::is_none")]
        key: Option<&'a str>,
        config: &'a str,
        companion: &'a str,
    }
    let (config, companion) = write.map_or(("", ""), |(f, _)| (
        f.config.as_deref().unwrap_or(""), f.companion.as_deref().unwrap_or("")));
    if config.len().max(companion.len()) > 4 * 1024 * 1024 { return Err(FORMAT.into()); }
    let request = Input {
        tool, ids: &summary.models, preferred: &summary.model, api: &summary.api_url,
        endpoints, key: write.map(|v| v.1), config, companion,
    };
    let mut bytes = Zeroizing::new(serde_json::to_vec(&request).map_err(|_| BAD)?);
    bytes.push(0);
    #[derive(Deserialize)]
    struct Output {
        ids: Vec<String>,
        config: Option<String>,
        companion: Option<String>,
    }
    let mut status = 0;
    // The input is a nul-terminated JSON document, borrowed for this call only.
    let out: Output = unsafe {
        let ptr = cpa_project(bytes.as_ptr().cast(), &mut status);
        if ptr.is_null() {
            return Err(match status {
                2 => CONFLICT,
                3 => "没有匹配此工具协议的模型",
                _ => "工具配置格式不兼容，已保留原文件",
            }.into());
        }
        let result = serde_json::from_slice(CStr::from_ptr(ptr).to_bytes());
        cpa_project_free(ptr);
        result.map_err(|_| BAD)?
    };
    if write.is_some() && (out.config.is_none() || tool.paired() != out.companion.is_some()) {
        return Err(BAD.into());
    }
    summary.model = out.ids.first().ok_or(BAD)?.clone();
    summary.models = out.ids;
    Ok(Files { config: out.config, companion: out.companion })
}

const HERMES_FORMAT: &str = "请检查 Hermes 的配置目录、当前档案和 YAML 格式，已保留原设置";
fn hermes_files(original: &Files, s: &Summary, key: &str) -> R<Files> {
    use std::ffi::{c_char, CStr, CString};
    const VARIABLE: &str = "AISHUI_CPA_HERMES_API_KEY";
    unsafe extern "C" {
        fn cpa_hermes_edit(original: *const c_char, model: *const c_char, provider: *const c_char) -> *mut c_char;
        fn cpa_hermes_free(text: *mut c_char);
    }
    let yaml = original.config.as_deref().unwrap_or("");
    let mut companion = original.companion.clone().unwrap_or_default();
    if key.is_empty() || !key.bytes().all(|b| b.is_ascii_graphic() && ![34,36,39,92,96].contains(&b))
        || companion.contains('\0') {
        return Err(HERMES_FORMAT.into());
    }
    if env::var_os(VARIABLE).is_some() || yaml.contains(VARIABLE)
        || companion.to_ascii_uppercase().contains(VARIABLE) {
        return Err(CONFLICT.into());
    }
    let entry = json!({
        "name":"CPA", "api":s.api_url, "key_env":VARIABLE, "transport":"chat_completions",
        "default_model":s.model, "discover_models":false, "models":s.models
    });
    let source = CString::new(yaml).map_err(|_| HERMES_FORMAT)?;
    let model = CString::new(json!(s.model).to_string()).map_err(|_| HERMES_FORMAT)?;
    let provider = CString::new(entry.to_string()).map_err(|_| HERMES_FORMAT)?;
    // The editor never receives the credential. Inputs live through the call and
    // the sole returned allocation is copied before being released by its owner.
    let config = unsafe {
        let ptr = cpa_hermes_edit(source.as_ptr(), model.as_ptr(), provider.as_ptr());
        if ptr.is_null() { return Err(HERMES_FORMAT.into()); }
        let result = CStr::from_ptr(ptr).to_str().map(str::to_owned).map_err(|_| HERMES_FORMAT);
        cpa_hermes_free(ptr);
        result?
    };
    let nl = if companion.contains("\r\n") { "\r\n" } else { "\n" };
    if !companion.is_empty() && !companion.ends_with('\n') { companion.push_str(nl); }
    companion.push_str(VARIABLE);
    companion.push_str("='");
    companion.push_str(key);
    companion.push('\'');
    companion.push_str(nl);
    Ok(Files { config: Some(config), companion: Some(companion) })
}

#[cfg(test)]
mod tests {
    use super::*;
    // script/test_preview.py passes a disposable loopback credential over stdin only.
    #[test]
    #[ignore]
    fn preview_cli_driver() {
        use std::io::BufRead;
        let root = dir("CPA_TEST_ROOT").unwrap();
        assert!(root.is_absolute() && root.join(".isolated").is_file());
        let base = env::var("CPA_LOOPBACK").unwrap();
        assert!(base.starts_with("http://127.0.0.1:"));
        let name = env::var("CPA_TEST_TOOL").unwrap();
        let t = TOOLS.into_iter().find(|t| t.preview() && t.name() == name).unwrap();
        assert_eq!(t.paths().unwrap().home, root.join(&name));
        let rt = tokio::runtime::Runtime::new().unwrap();
        match env::var("CPA_TEST_STEP").unwrap().as_str() {
            "configure" => {
                let token = SecretString::new(std::io::stdin().lock().lines().next().unwrap().unwrap());
                rt.block_on(update(t, Some((Some(token), base)))).unwrap();
            }
            "sync" => { rt.block_on(update(t, None)).unwrap(); }
            "restore" => restore(t).unwrap(),
            _ => panic!("unknown test step"),
        }
    }

    // Invoked only by script/test_hermes.py with a private, disposable test root.
    #[test]
    #[ignore]
    fn hermes_cli_driver() {
        use std::io::BufRead;
        let root = PathBuf::from(env::var_os("CPA_TEST_ROOT").unwrap());
        assert!(root.is_absolute() && root.join(".isolated").is_file());
        let base = env::var("CPA_LOOPBACK").unwrap();
        assert!(base.starts_with("http://127.0.0.1:"));
        let tool = Tool::Hermes;
        assert_eq!(tool.paths().unwrap().home, root.join("agent"));
        assert_eq!(Tool::Pi.paths().unwrap().home, root.join("pi"));
        let rt = tokio::runtime::Runtime::new().unwrap();
        match env::var("CPA_TEST_STEP").unwrap().as_str() {
            "apply" => {
                assert!(tool.detected());
                let key = SecretString::new(std::io::stdin().lock().lines().next().unwrap().unwrap());
                rt.block_on(update(Tool::Pi, Some((Some(key), base.clone())))).unwrap();
                rt.block_on(update(tool, Some((None, base)))).unwrap();
            }
            "sync" => { rt.block_on(update(tool, None)).unwrap(); }
            "restore" => restore(tool).unwrap(),
            "finish" => {
                assert!(!info(tool).unwrap().configured && info(Tool::Pi).unwrap().configured);
                restore(Tool::Pi).unwrap();
            }
            _ => panic!("unknown test step"),
        }
    }
    #[test]
    fn preview_tools_sync_and_restore_independently() {
        let root = tempfile::tempdir().unwrap();
        let key = SecretString::new("private-test-fixture");
        for t in TOOLS.into_iter().filter(|t| t.preview()) {
            for existing in [false, true] {
                let path = root.path().join(format!("{}-{existing}", t.name()));
                let p = t.at(path, root.path().join("state")).unwrap();
                let exe = root.path().join("CPA.exe");
                if existing {
                    fs::create_dir_all(p.config().parent().unwrap()).unwrap();
                    let data = match t {
                        Tool::Workbuddy | Tool::Codebuddy => r#"{"models":[{"id":"old"}],"availableModels":["old"]}"#,
                        Tool::Kimi | Tool::Grok => "# keep\nunrelated = true\n",
                        Tool::Dsh => "- id: old\n  config: {}\n",
                        Tool::Mcode | Tool::Omp => "# keep\nunrelated: true\n",
                        _ => r#"{"other":true}"#,
                    };
                    if t != Tool::Desktop { fs::write(p.config(),data).unwrap(); }
                    if t.paired() {
                        fs::write(p.companion(),match t {
                            Tool::Dsh => "version: 1\nrefs: {OLD: test}\n",
                            Tool::Gemini => "OTHER=keep\n",
                            _ => r#"{"entries":[{"id":"other","name":"old"}]}"#,
                        }).unwrap();
                    }
                }
                let before = Files::get(t,&p).unwrap();
                let mut summary = select(json!({"data":[{"id":"gemini-flash"},{"id":"claude-sonnet"},{"id":"gpt-test"}]}),
                                         "https://example.test/v1".to_owned()).unwrap();
                for i in 0..2 {
                    let _lock = p.lock().unwrap();
                    let old = read(&p.state()).unwrap();
                    let files = Files::get(t,&p).unwrap();
                    if i == 1 {
                        summary.api_url = "https://new.example.test/v1".to_owned();
                        summary.models = vec!["gemini-pro".to_string(),"claude-opus".to_string()];
                    }
                    save(t,&p,old.as_deref(),&files,&key,summary.clone(),&exe).unwrap();
                }
                let installed = Files::get(t,&p).unwrap();
                let config = installed.config.as_ref().unwrap();
                assert!(config.contains("new.example.test") || t == Tool::Gemini);
                assert!(!config.contains("gpt-test"));
                fs::write(p.config(),"external").unwrap();
                assert!(restore_at(t,&p).is_err());
                assert_eq!(fs::read(p.config()).unwrap(),b"external");
                fs::write(p.config(),config).unwrap();
                restore_at(t,&p).unwrap(); // previous gateway
                restore_at(t,&p).unwrap(); // original
                assert!(Files::get(t,&p).unwrap()==before);
            }
        }
    }

    #[test]
    fn projection_sync_conflict_and_restore() {
        for t in TOOLS.into_iter().filter(|t| !t.preview()) {
            for existing in [false, true] {
                let root = tempfile::tempdir().unwrap();
                let p = t
                    .at(root.path().join("user"), root.path().join("state"))
                    .unwrap();
                let exe = root.path().join("CPA Test/CPA.exe");
                let key = SecretString::new("test-only-no-credential");
                if existing {
                    fs::create_dir_all(&p.home).unwrap();
                    if t == Tool::Hermes {
                        fs::write(p.config(), "# 已有🌱\r\nmodel:\r\n  default: old\r\n  context_length: 2048\r\nproviders:\r\n  other: {api: local}\r\n").unwrap();
                        fs::write(p.companion(), "FOO=old").unwrap();
                    } else {
                        fs::write(p.config(), "{\"other\":true}  \n").unwrap();
                    }
                    if t == Tool::Pi {
                        fs::write(
                            p.companion(),
                            "{\"defaultProvider\":\"other\",\"theme\":\"light\"}",
                        )
                        .unwrap()
                    }
                }
                // update() acquires the per-profile lock before save(). This also
                // prepares the private journal and state directory.
                let guard = p.lock().unwrap();
                let before = Files::get(t, &p).unwrap();
                let mut s = select(
                    json!({"data":[{"id":"gpt-image-1"},{"id":"b"},{"id":DEFAULT},{"id":"b"}]}),
                    catalog::BASE.into(),
                )
                .unwrap();
                assert_eq!(s.models.len(), 2);
                assert_eq!(s.model, DEFAULT);
                save(t, &p, None, &before, &key, s.clone(), &exe).unwrap();
                let files = Files::get(t, &p).unwrap();
                assert!(!files.config.as_ref().unwrap().contains("test-only"));
                let doc = if t == Tool::Hermes { Value::Null } else { parse(&files.config).unwrap() };
                match t {
                    Tool::OpenCode => {
                        assert_eq!(doc["provider"][ID]["api"], s.api_url);
                        assert_eq!(doc["provider"][ID]["options"]["baseURL"], s.api_url);
                    }
                    Tool::OpenClaw => {
                        let names = doc["secrets"]["providers"][ID]["passEnv"]
                            .as_array()
                            .unwrap();
                        assert!(names.iter().all(|n| n
                            .as_str()
                            .unwrap()
                            .chars()
                            .all(|c| c.is_ascii_uppercase() || c == '_')));
                    }
                    Tool::Hermes => {
                        let yaml = files.config.as_deref().unwrap();
                        assert!(yaml.contains("custom:aishui-cpa") && yaml.contains("key_env"));
                        if existing {
                            assert!(yaml.contains("context_length: 2048") && yaml.contains("other: {api: local}"));
                        }
                    }
                    Tool::Pi => assert_eq!(parse(&files.companion).unwrap()["defaultProvider"], ID),
                    _ => unreachable!(),
                }
                assert_eq!(t == Tool::Hermes, files
                    .companion
                    .as_deref()
                    .unwrap_or("")
                    .contains("test-only"));
                if existing && t != Tool::Hermes {
                    assert_eq!(parse(&files.config).unwrap()["other"], true)
                }
                let previous = fs::read(p.state()).unwrap();
                let mut alternate = s.clone();
                alternate.api_url = "https://api.88api.net/v1".to_string();
                save(t, &p, Some(&previous), &files, &SecretString::new("alternate-fixture"),
                     alternate, &exe).unwrap();
                drop(guard);
                assert_eq!(p.prior_addresses().unwrap(), vec![catalog::BASE]);
                let original_key = p.archived_key(catalog::BASE).unwrap().unwrap();
                assert_eq!(original_key.expose_secret(), key.expose_secret());
                restore_at(t, &p).unwrap();
                assert_eq!(fs::read(p.state()).unwrap(), previous);
                assert!(Files::get(t, &p).unwrap() == files);
                let guard = p.lock().unwrap();
                s.model = "b".into();
                s.models = vec!["b".into()];
                save(
                    t,
                    &p,
                    read(&p.state()).unwrap().as_deref(),
                    &files,
                    &key,
                    s,
                    &exe,
                )
                .unwrap();
                let changed = Files::get(t, &p).unwrap();
                drop(guard);
                assert!(changed != files);
                fs::write(p.config(), "{}").unwrap();
                assert!(restore_at(t, &p).is_err());
                assert_eq!(text(&p.config()).unwrap().as_deref(), Some("{}"));
                fs::write(p.config(), changed.config.as_ref().unwrap()).unwrap();
                restore_at(t, &p).unwrap();
                assert!(Files::get(t, &p).unwrap() == before);
                assert!(!p.state().exists());
            }
        }
    }
    #[test]
    fn unrelated_edits_survive_restore() {
        let config = Some(
            r#"{"provider":{"aishui-cpa":{},"other":{}},"model":"cpa","theme":"x"}"#.to_owned(),
        );
        let out = undo(&config, &None, Tool::OpenCode.fields()).unwrap();
        assert_eq!(
            parse(&out).unwrap(),
            json!({"provider":{"other":{}},"theme":"x"})
        )
    }
}
