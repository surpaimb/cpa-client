//! An empty, one-shot POST. No API client, per-user token or model configuration.
use std::{fs, path::Path, time::Duration};
const CHANNELS: [&str; 8] = ["csdn", "wx", "xhs", "jj", "zh", "bili", "dy", "check"];
const VERSION: &str = env!("CARGO_PKG_VERSION");

fn claim(root: &Path, source: &Path) -> Option<String> {
    crate::storage::check_path(root).ok()?;
    fs::create_dir_all(root).ok()?;
    // Shared by all releases. Claim BEFORE any network operation, even for generic installs.
    fs::create_dir(root.join("first-open")).ok()?;
    crate::storage::check_path(source).ok()?;
    let info = fs::metadata(source).ok()?;
    if !info.is_file() || info.len() > 48 { return None; }
    let text = fs::read_to_string(source).ok()?;
    let (version, code) = text.trim().split_once(':')?;
    if version != VERSION || !CHANNELS.contains(&code) { return None; }
    Some(code.to_owned())
}

pub async fn once() {
    let (Some(local), Ok(exe)) = (dirs::data_local_dir(), std::env::current_exe()) else { return };
    let installed = local.join("Programs").join("Aishui CPA");
    if exe != installed.join("CPA.exe") { return; }
    let root = local.join("AishuiCPA");
    let Some(code) = claim(&root, &installed.join("campaign.txt")) else { return };
    let Ok(client) = reqwest::Client::builder()
        .https_only(true)
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(6))
        .user_agent("CPA-First/1")
        .build() else { return };
    let url = format!("https://cpa.aishui.ren/metrics/first/v1/windows/{VERSION}/{code}");
    let _ = client.post(url).header("content-length", "0").send().await;
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fresh_repeat_upgrade_and_generic() {
        let tmp = tempfile::tempdir().unwrap();
        let src = tmp.path().join("campaign.txt");
        let root = tmp.path().join("state");
        fs::write(&src, format!("{VERSION}:csdn")).unwrap();
        assert_eq!(claim(&root, &src).as_deref(), Some("csdn"));
        assert_eq!(claim(&root, &src), None);
        fs::remove_file(&src).unwrap();
        let generic = tmp.path().join("generic");
        assert_eq!(claim(&generic, &src), None);
        fs::write(&src, format!("{VERSION}:wx")).unwrap();
        assert_eq!(claim(&generic, &src), None);
        fs::write(&src, "0.2.9:wx").unwrap();
        assert_eq!(claim(&tmp.path().join("stale"), &src), None);
        fs::write(&src, format!("{VERSION}:unknown")).unwrap();
        assert_eq!(claim(&tmp.path().join("unknown"), &src), None);
    }
}
