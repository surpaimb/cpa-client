//! One profile per CODEX_HOME. Every backup, key and undo record uses current-user DPAPI.
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    os::windows::{
        ffi::OsStrExt,
        fs::{MetadataExt, OpenOptionsExt},
        io::AsRawHandle,
    },
    path::{Path, PathBuf},
    ptr::{null, null_mut},
};
use windows_sys::Win32::{
    Foundation::LocalFree,
    Security::Cryptography::{
        CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN, CRYPT_INTEGER_BLOB,
    },
    Storage::FileSystem::{
        GetFileInformationByHandle, ReplaceFileW, BY_HANDLE_FILE_INFORMATION,
        FILE_ATTRIBUTE_REPARSE_POINT, FILE_FLAG_OPEN_REPARSE_POINT,
    },
};
use zeroize::{Zeroize, Zeroizing};
pub type R<T> = Result<T, String>;
pub fn hash(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}
pub const BUSY: &str = "正在配置，请稍后重试";
pub const IO: &str = "无法读写配置，请检查目录权限或文件占用";
const UNSAFE: &str = "配置路径包含链接或异常文件，已停止写入";
pub fn protect(bytes: &[u8], encrypt: bool) -> R<Zeroizing<Vec<u8>>> {
    let input = CRYPT_INTEGER_BLOB {
        cbData: bytes.len().try_into().map_err(|_| IO)?,
        pbData: bytes.as_ptr().cast_mut(),
    };
    let mut out = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: null_mut(),
    };
    // Windows owns the returned allocation. Copy it once, wipe it, then release it.
    unsafe {
        let ok = if encrypt {
            CryptProtectData(
                &input,
                null(),
                null(),
                null(),
                null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        } else {
            CryptUnprotectData(
                &input,
                null_mut(),
                null(),
                null(),
                null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        };
        if ok == 0 || out.pbData.is_null() {
            return Err("Windows 无法保护或解密本机数据，请使用原 Windows 账户".into());
        }
        let data = std::slice::from_raw_parts_mut(out.pbData, out.cbData as usize);
        let copy = Zeroizing::new(data.to_vec());
        data.zeroize();
        LocalFree(out.pbData.cast());
        Ok(copy)
    }
}
pub fn check_path(path: &Path) -> R<()> {
    if !path.is_absolute()
        || path
            .components()
            .any(|p| matches!(p, std::path::Component::ParentDir))
    {
        return Err(UNSAFE.into());
    }
    for parent in path.ancestors() {
        match fs::symlink_metadata(parent) {
            Ok(meta) if meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 => {
                return Err(UNSAFE.into())
            }
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(IO.into()),
            _ => (),
        }
    }
    Ok(())
}
fn checked(file: File) -> R<File> {
    let mut meta: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut meta) } == 0
        || meta.nNumberOfLinks != 1
        || meta.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0
    {
        return Err(UNSAFE.into());
    }
    Ok(file)
}
pub fn read(p: &Path) -> R<Option<Vec<u8>>> {
    check_path(p)?;
    let f = match OpenOptions::new()
        .read(true)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(p)
    {
        Ok(f) => checked(f)?,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        _ => return Err(IO.into()),
    };
    let mut data = Vec::new();
    f.take(64 * 1024 * 1024 + 1)
        .read_to_end(&mut data)
        .map_err(|_| IO)?;
    if data.len() > 64 * 1024 * 1024 {
        return Err("配置文件过大".into());
    }
    Ok(Some(data))
}
fn wide(p: &Path) -> Vec<u16> {
    p.as_os_str().encode_wide().chain(Some(0)).collect()
}
fn put(p: &Path, before: Option<&[u8]>, after: Option<&[u8]>) -> R<()> {
    if read(p)?.as_deref() != before {
        return Err("配置已被其他程序修改，请刷新后重试".into());
    }
    if before == after {
        return Ok(());
    }
    if let Some(data) = after {
        let mut tmp = tempfile::NamedTempFile::new_in(p.parent().ok_or(IO)?).map_err(|_| IO)?;
        tmp.write_all(data)
            .and_then(|_| tmp.as_file().sync_all())
            .map_err(|_| IO)?;
        let tmp = tmp.into_temp_path();
        if read(p)?.as_deref() != before {
            return Err("配置同时被修改，本次操作已取消".into());
        }
        if before.is_some() {
            // Keep the original ACL and ensure the new contents appear together.
            if unsafe {
                ReplaceFileW(
                    wide(p).as_ptr(),
                    wide(&tmp).as_ptr(),
                    null(),
                    0,
                    null_mut(),
                    null_mut(),
                )
            } == 0
            {
                return Err(IO.into());
            }
        } else {
            tmp.persist_noclobber(p).map_err(|_| IO)?;
        }
    } else {
        fs::remove_file(p).map_err(|_| IO)?
    }
    if read(p)?.as_deref() != after {
        return Err("配置回读检查失败".into());
    }
    Ok(())
}
#[derive(Clone)]
pub struct Paths {
    pub home: PathBuf,
    pub dir: PathBuf,
    pub id: String,
}
#[derive(Serialize, Deserialize)]
struct Gateway {
    id: String,
    url: String,
    files: Vec<Undo>,
}
type Change<'a> = (Target, Option<&'a [u8]>, Option<&'a [u8]>);
impl Paths {
    pub fn current() -> R<Self> {
        let root = std::env::var_os("CODEX_HOME")
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .or_else(|| dirs::home_dir().map(|h| h.join(".codex")))
            .ok_or(IO)?;
        let base = dirs::data_local_dir()
            .ok_or(IO)?
            .join("AishuiCPA")
            .join("profiles");
        Self::new(root, base)
    }
    pub fn claude() -> R<Self> {
        let home = std::env::var_os("CLAUDE_CONFIG_DIR")
            .filter(|s| !s.is_empty()).map(PathBuf::from)
            .or_else(|| dirs::home_dir().map(|h| h.join(".claude"))).ok_or(IO)?;
        let base = dirs::data_local_dir().ok_or(IO)?.join("AishuiCPA/profiles");
        Self::new_claude(home, base)
    }
    pub fn new_claude(home: PathBuf, base: PathBuf) -> R<Self> {
        let mut p = Self::new(home, base.clone())?;
        p.id = format!("claude-{}", p.id);
        p.dir = base.join(&p.id);
        check_path(&p.dir)?;
        Ok(p)
    }
    pub fn new(home: PathBuf, base: PathBuf) -> R<Self> {
        check_path(&home)?;
        let id = hash(home.to_str().ok_or(IO)?.to_lowercase().as_bytes());
        let dir = base.join(&id);
        check_path(&dir)?;
        Ok(Self { home, dir, id })
    }
    pub fn config(&self) -> PathBuf {
        self.home.join(match self.id.split('-').next() {
            Some("claude") => "settings.json",
            Some("opencode") => "opencode.json",
            Some("openclaw") => "openclaw.json",
            Some("pi") => "models.json",
            Some("hermes") => "config.yaml",
            Some("desktop") => "7beb9ff6-2b65-4cf1-93ed-b72a6289b133.json",
            Some("gemini") => "settings.json",
            Some("grok") => "config.toml",
            Some("mcode") => "config.yaml",
            Some("kimi") => "config.toml",
            Some("dsh") => "profiles/desktop/cordis.patch.yml",
            Some("agy") => "config.json",
            Some("omp") => "models.yml",
            Some("copilot") => "providers.json",
            Some("workbuddy") => "models.json",
            Some("codebuddy") => "models.json",
            Some("zcode") => "provider_config.json",
            Some("qoder") => "settings.json",
            Some("stepcode") => "models.json",
            _ => "config.toml",
        })
    }
    pub fn companion(&self) -> PathBuf {
        if self.id.starts_with("desktop-") {
            self.home.join("_meta.json")
        } else if self.id.starts_with("dsh-") {
            self.home.join(".credentials.yaml")
        } else if self.id.starts_with("hermes-") || self.id.starts_with("gemini-") {
            self.home.join(".env")
        } else if self.id.starts_with("opencode-") {
            self.home.join("plugins/aishui-cpa.js")
        } else {
            self.home.join("settings.json")
        }
    }
    pub fn catalog(&self) -> PathBuf {
        self.dir.join("models.json")
    }
    pub fn state(&self) -> PathBuf {
        self.dir.join("profile.dpapi")
    }
    fn journal(&self) -> PathBuf {
        self.dir.join("rollback.dpapi")
    }
    pub fn lock(&self) -> R<File> {
        check_path(&self.dir)?;
        fs::create_dir_all(&self.dir).map_err(|_| IO)?;
        let path = self.dir.join("sync.lock");
        check_path(&path)?;
        let f = checked(
            OpenOptions::new()
                .read(true)
                .write(true)
                .create(true)
                .truncate(false)
                .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
                .open(path)
                .map_err(|_| IO)?,
        )?;
        f.try_lock().map_err(|_| BUSY)?;
        self.recover()?;
        Ok(f)
    }
    fn recover(&self) -> R<()> {
        if let Some(blob) = read(&self.journal())? {
            let undo: Vec<Undo> =
                serde_json::from_slice(&protect(&blob, false)?).map_err(|_| "恢复记录无效")?;
            for u in undo.iter().rev() {
                let p = u.target.path(self);
                let now = read(&p)?;
                let old = u.before.as_ref().map(|s| s.as_bytes());
                let bytes = if matches!(u.target, Target::State | Target::Gateways) {
                    u.before
                        .as_ref()
                        .map(hex::decode)
                        .transpose()
                        .map_err(|_| IO)?
                } else {
                    None
                };
                let original = bytes.as_deref().or(old);
                if now.as_deref() == original {
                    continue;
                }
                if now.as_deref().map(hash) != u.after_hash {
                    return Err("恢复时发现外部改动，已保留现场和加密备份".into());
                }
                put(&p, now.as_deref(), original)?;
            }
            put(&self.journal(), Some(&blob), None)?;
        }
        Ok(())
    }
    fn history(&self, bytes: Option<&[u8]>) -> R<Vec<Gateway>> {
        let Some(bytes) = bytes else { return Ok(Vec::new()) };
        let stack: Vec<Gateway> = serde_json::from_slice(&protect(bytes, false)?).map_err(|_| IO)?;
        if stack.iter().any(|entry| entry.id != self.id) { return Err(IO.into()); }
        Ok(stack)
    }
    pub fn prior_addresses(&self) -> R<Vec<String>> {
        let bytes = read(&Target::Gateways.path(self))?;
        Ok(self.history(bytes.as_deref())?.into_iter().map(|g| g.url).collect())
    }
    // Helpers only see the active profile. Explicit setup can also reuse a
    // matching archived key, after verifying the address inside its own DPAPI record.
    pub fn archived_key(&self, base: &str) -> R<Option<employee_config_core::SecretString>> {
        let _guard = self.lock()?;
        if read(&self.state())?.is_none() { return Ok(None); }
        let bytes = read(&Target::Gateways.path(self))?;
        let stack = self.history(bytes.as_deref())?;
        let Some(g) = stack.iter().rev().find(|g| g.url == base) else { return Ok(None) };
        let state = g.files.iter().find(|u| u.target == Target::State)
            .and_then(|u| u.before.as_ref()).ok_or(IO)?;
        let blob = hex::decode(state).map_err(|_| IO)?;
        #[derive(Deserialize)]
        struct Saved {
            id: String, key: String, api_url: Option<String>, summary: Option<crate::profile::Summary>
        }
        let mut saved: Saved = serde_json::from_slice(&protect(&blob, false)?).map_err(|_| IO)?;
        let url = saved.api_url.or_else(|| saved.summary.map(|s| s.api_url))
            .unwrap_or_else(|| crate::catalog::BASE.to_owned());
        let key = employee_config_core::SecretString::new(std::mem::take(&mut saved.key));
        if saved.id != self.id || url != base { return Err(IO.into()); }
        Ok(Some(key))
    }
    pub fn commit(&self, items: &[Change<'_>]) -> R<()> {
        self.commit_gateway(items, None)
    }
    // Profile changes, tool files and the encrypted provider stack share one journal.
    pub fn commit_gateway(&self, items: &[Change<'_>], from: Option<&str>) -> R<()> {
        let Some(&(_, before, after)) = items.iter().find(|item| item.0 == Target::State)
            else { return self.write_changes(items) };
        if !items.iter().any(|i| i.0 == Target::Config) { return self.write_changes(items); }
        let old = read(&Target::Gateways.path(self))?;
        if old.is_none() && from.is_none() { return self.write_changes(items); }
        let mut stack = self.history(old.as_deref())?;
        if before.is_none() { return Err(IO.into()); }
        let mut restore = Vec::new();
        if let Some(url) = from {
            if stack.len() >= 12 { return Err("请先恢复一次服务商配置，再切换。".into()); }
            let files = items.iter().map(|&(target, before, after)| {
                let before = before.map(|v| if target == Target::State { Ok(hex::encode(v)) }
                    else { String::from_utf8(v.to_vec()).map_err(|_| IO.to_owned()) }).transpose()?;
                Ok(Undo { target, before, after_hash: after.map(hash) })
            }).collect::<R<Vec<_>>>()?;
            stack.push(Gateway { id: self.id.clone(), url: url.to_owned(), files });
        } else if let Some(top) = stack.last_mut() {
            if after.is_some() && items.iter().all(|&(t, b, a)| t == Target::State || b == a) {
                return self.write_changes(items);
            }
            for &(target, b, a) in items {
                let saved = top.files.iter_mut().find(|v| v.target == target).ok_or(IO)?;
                if target != Target::State && saved.after_hash != b.map(hash) {
                    if after.is_none() { return Err("配置已由其他程序修改，已保留现有文件和备份".into()); }
                    continue;
                }
                if after.is_none() {
                    let data = saved.before.as_ref().map(|s| if target == Target::State {
                        hex::decode(s).map_err(|_| IO.to_owned())
                    } else { Ok(s.as_bytes().to_vec()) }).transpose()?;
                    restore.push(data);
                } else {
                    saved.after_hash = a.map(hash);
                }
            }
            if after.is_none() { stack.pop(); }
        }
        let next = if stack.is_empty() { None } else {
            let blob = protect(&Zeroizing::new(serde_json::to_vec(&stack).map_err(|_| IO)?), true)?;
            if blob.len() > 24 * 1024 * 1024 { return Err(IO.into()); }
            Some(blob)
        };
        let mut writes = items.to_vec();
        for (item, data) in writes.iter_mut().zip(&restore) { item.2 = data.as_deref(); }
        writes.push((Target::Gateways, old.as_deref(), next.as_ref().map(|v| v.as_slice())));
        self.write_changes(&writes)
    }
    // Journal only fixed destinations, never paths supplied by a caller or by the server.
    fn write_changes(&self, items: &[Change<'_>]) -> R<()> {
        let mut undo = Vec::new();
        for &(target, before, after) in items {
            if read(&target.path(self))?.as_deref() != before {
                return Err("配置已变更，请重试".into());
            }
            if before != after {
                let before = before
                    .map(|b| {
                        if matches!(target, Target::State | Target::Gateways) {
                            Ok(hex::encode(b))
                        } else {
                            String::from_utf8(b.to_vec()).map_err(|_| IO)
                        }
                    })
                    .transpose()?;
                undo.push(Undo {
                    target,
                    before,
                    after_hash: after.map(hash),
                })
            }
        }
        if undo.is_empty() {
            return Ok(());
        }
        let log = protect(
            &Zeroizing::new(serde_json::to_vec(&undo).map_err(|_| IO)?),
            true,
        )?;
        if log.len() > 64 * 1024 * 1024 { return Err(IO.into()); }
        put(&self.journal(), None, Some(&log))?;
        let result = (|| {
            for &(t, b, a) in items {
                put(&t.path(self), b, a)?;
            }
            put(&self.journal(), Some(&log), None)
        })();
        if result.is_err() {
            self.recover()?
        }
        result
    }
}
#[derive(Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum Target {
    State,
    Catalog,
    Config,
    Companion,
    Gateways,
}
impl Target {
    fn path(self, p: &Paths) -> PathBuf {
        match self {
            Self::State => p.state(),
            Self::Gateways => p.dir.join("gateways.dpapi"),
            Self::Catalog => p.catalog(),
            Self::Config => p.config(),
            Self::Companion => p.companion(),
        }
    }
}
#[derive(Serialize, Deserialize)]
struct Undo {
    target: Target,
    before: Option<String>,
    after_hash: Option<String>,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn interrupted_update_uses_encrypted_undo_log() {
        let t = tempfile::tempdir().unwrap();
        let p = Paths::new(t.path().join("home"), t.path().join("private")).unwrap();
        fs::create_dir_all(&p.home).unwrap();
        let lock = p.lock().unwrap();
        let undo = vec![Undo {
            target: Target::Config,
            before: Some("original".into()),
            after_hash: Some(hash(b"new")),
        }];
        fs::write(
            p.journal(),
            &*protect(&serde_json::to_vec(&undo).unwrap(), true).unwrap(),
        )
        .unwrap();
        fs::write(p.config(), "new").unwrap();
        assert!(p.lock().is_err());
        drop(lock);
        let _locked = p.lock().unwrap();
        assert_eq!(fs::read(p.config()).unwrap(), b"original");
        assert!(!p.journal().exists())
    }
    #[test]
    fn external_write_and_hardlink_are_rejected() {
        let t = tempfile::tempdir().unwrap();
        let f = t.path().join("file");
        fs::write(&f, b"unrelated").unwrap();
        assert!(put(&f, Some(b"old"), Some(b"replacement")).is_err());
        fs::hard_link(&f, t.path().join("link")).unwrap();
        assert!(read(&f).is_err());
        assert_eq!(fs::read(&f).unwrap(), b"unrelated")
    }
}
