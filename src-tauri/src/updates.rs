//! Updates have a fixed origin and a separate verification key. No API credentials.
use crate::storage::{check_path, hash, Paths, R};
use tauri::Manager;
use serde::{Deserialize, Serialize};
use std::{
    fs, io::{Read, Write}, os::windows::fs::OpenOptionsExt,
    process::Command, sync::atomic::{AtomicBool, Ordering}, time::Duration,
};

const ORIGIN: &str = "https://cpa.aishui.ren/downloads";
const PUBLIC: &str = "945938fddf84d0ae4f087e4c33f0a821a109cd504640e352f64a34186389836c";
const INVALID: &str = "更新签名或文件校验失败，已保留当前版本";
const NETWORK: &str = "更新服务暂时不可用，请稍后重试";
const INSTALL: &str = "无法安装更新，请从 cpa.aishui.ren 下载新版";
const CURRENT: &str = env!("CARGO_PKG_VERSION");
static INSTALLING: AtomicBool = AtomicBool::new(false);

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Release {
    version: String,
    windows: String,
    macos: String,
    signature: String,
}

fn number(value: &str) -> R<[u16; 3]> {
    let mut parts = value.split('.');
    let mut numbers = [0_u16; 3];
    for item in &mut numbers {
        let field = parts.next().ok_or(INVALID)?;
        *item = field.parse().map_err(|_| INVALID)?;
        if item.to_string() != field { return Err(INVALID.into()); }
    }
    if parts.next().is_some() { return Err(INVALID.into()); }
    Ok(numbers)
}

impl Release {
    fn authenticated(&self, installed: &str) -> R<bool> {
        for digest in [&self.windows, &self.macos] {
            if digest.len() != 64 || !digest.bytes().all(|c| c.is_ascii_hexdigit()) {
                return Err(INVALID.into());
            }
        }
        let signed = format!("CPA Client update v1\n{}\n{}\n{}\n", self.version, self.windows, self.macos);
        let signature = hex::decode(&self.signature).map_err(|_| INVALID)?;
        let public = hex::decode(PUBLIC).map_err(|_| INVALID)?;
        ring::signature::UnparsedPublicKey::new(&ring::signature::ED25519, public)
            .verify(signed.as_bytes(), &signature).map_err(|_| INVALID)?;
        Ok(number(&self.version)? > number(installed)?)
    }
    fn verify_file(&self, bytes: &[u8]) -> R<()> {
        if !bytes.starts_with(b"MZ") || hash(bytes) != self.windows {
            return Err(INVALID.into());
        }
        Ok(())
    }
}

async fn download(name: &str, limit: usize) -> R<Vec<u8>> {
    let client = reqwest::Client::builder()
        .https_only(true)
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(if limit < 65536 { 20 } else { 180 }))
        .build().map_err(|_| NETWORK)?;
    let mut response = client.get(format!("{ORIGIN}/{name}"))
        .send().await.map_err(|_| NETWORK)?;
    if response.status().as_u16() != 200 { return Err(NETWORK.into()); }
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
        if bytes.len() + chunk.len() > limit { return Err(INVALID.into()); }
        bytes.extend_from_slice(&chunk);
    }
    Ok(bytes)
}

async fn available() -> R<Option<Release>> {
    let feed = download("update.json", 4096).await?;
    let release: Release = serde_json::from_slice(&feed).map_err(|_| INVALID)?;
    Ok(release.authenticated(CURRENT)?.then_some(release))
}

#[derive(Serialize)]
pub struct UpdateInfo {
    version: &'static str,
    latest: Option<String>,
}

#[tauri::command]
pub async fn check_update() -> R<UpdateInfo> {
    Ok(UpdateInfo { version: CURRENT, latest: available().await?.map(|x| x.version) })
}

async fn install(version: String) -> R<fs::File> {
    let release = available().await?.ok_or(INVALID)?;
    if version != release.version { return Err("版本已变化，请重新检查更新".into()); }
    let root = dirs::data_local_dir().ok_or(INSTALL)?;
    let target = root.join(r"Programs\Aishui CPA\CPA.exe");
    check_path(&target)?;
    if !std::env::current_exe().map_err(|_| INSTALL)?.as_os_str()
        .eq_ignore_ascii_case(target.as_os_str()) {
        return Err("请先用官网安装包将 CPA 安装到默认目录".into());
    }
    let filename = format!("CPA-{}-windows-x64-setup.exe", release.version);
    let bytes = download(&filename, 64 * 1024 * 1024).await?;
    release.verify_file(&bytes)?;
    let dir = root.join(r"AishuiCPA\updates");
    check_path(&dir)?;
    fs::create_dir_all(&dir).map_err(|_| INSTALL)?;
    let exe = dir.join(filename);
    check_path(&exe)?;
    let mut temp = tempfile::NamedTempFile::new_in(&dir).map_err(|_| INSTALL)?;
    temp.write_all(&bytes).map_err(|_| INSTALL)?;
    temp.as_file().sync_all().map_err(|_| INSTALL)?;
    drop(temp.persist(&exe).map_err(|_| INSTALL)?);
    // Keep a read-only handle denying writes/deletion until CreateProcess succeeds.
    let mut lock = fs::OpenOptions::new().read(true).share_mode(1).open(&exe).map_err(|_| INSTALL)?;
    let mut disk = Vec::new();
    (&mut lock).take(bytes.len() as u64 + 1).read_to_end(&mut disk).map_err(|_| INSTALL)?;
    release.verify_file(&disk)?;
    // Do not interrupt the background model sync while it commits Codex files.
    let guard = Paths::current()?.lock()?;
    Command::new(&exe).args(["/S", "/CPAUPDATE"]).current_dir(&dir)
        .spawn().map_err(|_| INSTALL)?;
    Ok(guard)
}

#[tauri::command]
pub async fn install_update(app: tauri::AppHandle, version: String) -> R<()> {
    if INSTALLING.swap(true, Ordering::AcqRel) { return Err("正在安装更新".into()); }
    let guard = install(version).await.map_err(|e| {
        INSTALLING.store(false, Ordering::Release);
        e
    })?;
    // Retain the lock until the event loop has finished exiting.
    app.manage(guard);
    app.exit(0);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn signed_feed_rejects_mutation_and_downgrade() {
        let mut release: Release = serde_json::from_str(include_str!("../../scripts/release/tests/signed-v0.2.4.json")).unwrap();
        assert!(release.authenticated("0.2.3").unwrap());
        assert!(!release.authenticated("0.2.4").unwrap());
        assert!(!release.authenticated("0.2.10").unwrap());
        assert!(release.verify_file(b"MZNotAnInstaller").is_err());
        release.windows = "0".repeat(64);
        assert!(release.authenticated("0.2.3").is_err());
        for invalid in ["0.1.2-rc", "1.2", "+1.2.3", "09.1.1", "65536.2.3"] {
            assert!(number(invalid).is_err());
        }
    }
}
