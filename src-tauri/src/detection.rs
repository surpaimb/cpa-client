//! Detect existing installations without running a command from PATH or opening user data.
use std::{env, path::PathBuf, ptr};

#[link(name = "kernel32")]
extern "system" {
    fn GetPackagesByPackageFamily(
        family: *const u16,
        count: *mut u32,
        names: *mut *mut u16,
        length: *mut u32,
        buffer: *mut u16,
    ) -> i32;
}

fn store_app() -> bool {
    // Query only the current user's registration. The CLI may not exist until first launch.
    let family: Vec<_> = "OpenAI.Codex_2p2nqsd0c76g0\0".encode_utf16().collect();
    let (mut count, mut size) = (0, 0);
    // SAFETY: NUL-terminated family; zero capacities and null buffers request sizes only.
    let result = unsafe {
        GetPackagesByPackageFamily(
            family.as_ptr(), &mut count, ptr::null_mut(), &mut size, ptr::null_mut(),
        )
    };
    const ERROR_INSUFFICIENT_BUFFER: i32 = 122;
    result == ERROR_INSUFFICIENT_BUFFER && count > 0
}

fn has_cli(paths: impl Iterator<Item = PathBuf>) -> bool {
    paths.filter(|dir| dir.is_absolute() && !dir.as_os_str().to_string_lossy().starts_with(r"\\"))
        .any(|dir| ["codex.exe", "codex.cmd", "codex.bat"].iter().any(|name| dir.join(name).is_file()))
}

pub fn installed() -> bool {
    crate::catalog::codex_exe().is_some()
        || store_app()
        || has_cli(env::split_paths(&env::var_os("PATH").unwrap_or_default()))
}

pub fn claude() -> bool {
    env::split_paths(&env::var_os("PATH").unwrap_or_default())
        .chain(dirs::home_dir().map(|h| h.join(".local/bin")))
        .chain(dirs::data_dir().map(|h| h.join("npm")))
        .filter(|d| d.is_absolute() && !d.to_string_lossy().starts_with(r"\\"))
        .any(|d| ["claude.exe", "claude.cmd", "claude.bat"].iter().any(|n| d.join(n).is_file()))
}

#[cfg(test)]
#[test]
fn only_executable_locations_count() {
    let d = tempfile::tempdir().unwrap();
    let check = || has_cli(std::iter::once(d.path().to_path_buf()));
    std::fs::create_dir(d.path().join(".codex")).unwrap();
    std::fs::write(d.path().join("config.toml"), b"").unwrap();
    std::fs::create_dir(d.path().join("codex.exe")).unwrap();
    assert!(!check());
    std::fs::write(d.path().join("codex.cmd"), b"").unwrap();
    assert!(check());
}
