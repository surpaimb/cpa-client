use crate::{
    profile::{self, Status, Summary},
    storage::{Paths, R},
};
use employee_config_core::SecretString;
use std::{
    io::{self, Read, Write},
    time::Duration,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    Emitter, Manager,
};
use windows_sys::Win32::{
    Storage::FileSystem::{GetFileType, FILE_TYPE_PIPE},
    System::Console::{GetStdHandle, STD_INPUT_HANDLE, STD_OUTPUT_HANDLE},
};
use zeroize::Zeroizing;
// A hosted runner may not expose the app's HWND through Process.MainWindowTitle.
// The installed app reports only fixed milestones on the test process's stdout.
fn launch_test() -> bool {
    std::env::args().nth(1).as_deref() == Some("--test-launch") && pipe(STD_OUTPUT_HANDLE)
}

struct SetupAddress(Option<String>);

#[tauri::command]
fn window_ready(window: tauri::WebviewWindow, setup: tauri::State<'_, SetupAddress>) -> Option<String> {
    if launch_test() {
        println!("CPA_REACT_READY");
        tauri::async_runtime::spawn(async move {
            tokio::time::sleep(Duration::from_secs(3)).await;
            if window.is_visible().unwrap_or(false) {
                println!("CPA_WINDOW_VISIBLE");
            }
            let _ = window.close();
        });
    } else if window.is_visible().unwrap_or(false) {
        tauri::async_runtime::spawn(crate::first_launch::once());
    }
    setup.inner().0.clone()
}

#[tauri::command]
fn detect_codex() -> bool {
    crate::detection::installed()
}

#[tauri::command]
fn open_codex_guide() -> R<()> {
    // No URL, program or arguments are accepted from the WebView.
    #[link(name = "shell32")]
    extern "system" {
        fn ShellExecuteW(
            hwnd: isize, operation: *const u16, file: *const u16,
            args: *const u16, dir: *const u16, show: i32,
        ) -> isize;
    }
    let guide: Vec<_> = "https://developers.openai.com/codex/quickstart/\0".encode_utf16().collect();
    let null = std::ptr::null();
    // SAFETY: fixed NUL-terminated HTTPS URL with the system default handler.
    if unsafe { ShellExecuteW(0, null, guide.as_ptr(), null, null, 1) } <= 32 {
        return Err("无法打开浏览器，请访问 developers.openai.com/codex/quickstart/".into());
    }
    Ok(())
}

#[tauri::command]
fn status() -> R<Status> {
    let state = profile::info();
    if launch_test() && state.is_ok() {
        println!("CPA_STATUS_READY");
    }
    state
}
#[tauri::command]
fn normalize_api_url(api_url: String) -> R<String> {
    crate::catalog::endpoint(&api_url)
}
#[tauri::command]
async fn verify(key: SecretString, api_url: String) -> R<Summary> {
    profile::verify(key, &api_url).await
}
#[tauri::command]
async fn apply(key: Option<SecretString>, api_url: String) -> R<Summary> {
    let key = match key {
        Some(k) => k,
        None => {
            crate::tools::switch_key(&Paths::current()?, &api_url, profile::info()?.summary.as_ref())?
        }
    };
    profile::update(Some((key, api_url))).await
}
#[tauri::command]
fn claude_status() -> R<Status> { crate::claude::info() }
#[tauri::command]
async fn claude_verify(key: SecretString, api_url: String) -> R<Summary> {
    crate::claude::verify(&key, &api_url).await
}
#[tauri::command]
async fn claude_apply(key: Option<SecretString>, api_url: String) -> R<Summary> {
    crate::claude::update(Some((key, api_url))).await
}
#[tauri::command]
async fn claude_sync() -> R<Summary> { crate::claude::update(None).await }
#[tauri::command]
fn claude_restore() -> R<()> { crate::claude::restore(&Paths::claude()?) }
#[tauri::command]
fn tool_status(tool:crate::tools::Tool)->R<Status> {crate::tools::info(tool)}
#[tauri::command]
async fn tool_verify(tool:crate::tools::Tool,key:SecretString,api_url:String)->R<Summary>{
    crate::tools::verify(tool,&key,&api_url).await
}
#[tauri::command]
async fn tool_apply(tool:crate::tools::Tool,key:Option<SecretString>,api_url:String)->R<Summary>{
    crate::tools::update(tool,Some((key,api_url))).await
}
#[tauri::command]
async fn tool_sync(tool:crate::tools::Tool)->R<Summary>{crate::tools::update(tool,None).await}
#[tauri::command]
fn tool_restore(tool:crate::tools::Tool)->R<()>{crate::tools::restore(tool)}

#[tauri::command]
async fn sync_models() -> R<Summary> {
    profile::update(None).await
}
#[tauri::command]
fn restore() -> R<()> {
    profile::restore_at(&Paths::current()?)
}

fn pipe(std_handle: u32) -> bool {
    unsafe { GetFileType(GetStdHandle(std_handle)) == FILE_TYPE_PIPE }
}
fn stdout_json<T: serde::Serialize>(x: &T) -> R<()> {
    serde_json::to_writer(io::stdout().lock(), x).map_err(|_| "无法写入状态".into())
}
fn cli(args: &[String]) -> R<()> {
    match args {
        [flag, id, tag @ ..] if flag == "--codex-auth" && tag.len() <= 1 && pipe(STD_OUTPUT_HANDLE) => {
            let key = profile::auth(id, tag.first().map(String::as_str))?;
            // This is the Codex command-auth protocol, never a CLI display option.
            io::stdout()
                .lock()
                .write_all(key.expose_secret().as_bytes())
                .map_err(|_| "凭据传递失败".into())
        }
        [flag, tag] if flag == "--claude-auth" && pipe(STD_OUTPUT_HANDLE) => {
            let key = crate::claude::auth(tag)?;
            io::stdout().lock().write_all(key.expose_secret().as_bytes())
                .map_err(|_| "凭据传递失败".into())
        }
        [flag,name,tag] if flag=="--tool-auth" && pipe(STD_OUTPUT_HANDLE)
            && (name!="openclaw" || pipe(STD_INPUT_HANDLE)) => crate::tools::auth(name,tag),
        [flag] if flag == "--status" => stdout_json(&status()?),
        [flag] if flag == "--restore" => {
            restore()?;
            stdout_json(&status()?)
        }
        [flag] if flag == "--sync" || flag == "--apply-stdin" && pipe(STD_INPUT_HANDLE) => {
            let rt = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .map_err(|_| "运行时未就绪")?;
            let key = if flag == "--apply-stdin" {
                let mut data = Zeroizing::new(String::new());
                io::stdin()
                    .take(2050)
                    .read_to_string(&mut data)
                    .map_err(|_| "读取失败")?;
                if data.len() > 2048 {
                    return Err("Key 过长".into());
                }
                Some(SecretString::new(data.trim()))
            } else {
                None
            };
            stdout_json(&rt.block_on(profile::update(key.map(|k| (k, crate::catalog::BASE.to_owned()))))?)
        }
        _ => Err("参数无效".into()),
    }
}
fn show(handle: &tauri::AppHandle) {
    if let Some(window) = handle.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}
const RETRIES: [u64; 2] = [8, 30];

fn retry_in(reason: &str, attempt: usize) -> Option<u64> {
    use crate::{
        catalog::{NET, TEMPORARY},
        storage::{BUSY, IO},
    };
    match reason {
        BUSY | IO | NET | TEMPORARY => RETRIES.get(attempt).copied(),
        _ => None,
    }
}

async fn refresh_once() -> R<Option<Summary>> {
    let state = status()?;
    if let Some(warning) = state.warning {
        return Err(warning);
    }
    if !state.configured {
        return Ok(None);
    }
    sync_models().await.map(Some)
}

async fn background(handle: &tauri::AppHandle) {
    // Avoid overlapping refreshes when the user clicks the tray during a retry.
    static ACTIVE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
    use std::sync::atomic::Ordering;
    if ACTIVE.swap(true, Ordering::AcqRel) {
        return;
    }
    let app = handle.clone();
    let claude = tauri::async_runtime::spawn(async move {
        match claude_status() {
            Ok(state) if !state.configured => (),
            Ok(state) if state.warning.is_some() => {
                let _ = app.emit("claude-paused", state.warning.unwrap());
            }
            Err(e) => { let _ = app.emit("claude-paused", e); }
            Ok(_) => match claude_sync().await {
                Ok(s) => { let _ = app.emit("claude-synced", s); }
                Err(e) => { let _ = app.emit("claude-paused", e); }
            },
        }
    });
    for attempt in 0..=RETRIES.len() {
        match refresh_once().await {
            Ok(Some(data)) => {
                let _ = handle.emit("cpa-synced", data);
                break;
            }
            Ok(None) => {
                let _ = handle.emit("cpa-idle", ());
                break;
            }
            Err(reason) => {
                if let Some(delay) = retry_in(&reason, attempt) {
                    let _ = handle.emit("cpa-paused", format!("{reason}。{delay} 秒后自动重试。"));
                    tokio::time::sleep(Duration::from_secs(delay)).await;
                } else {
                    let _ = handle.emit("cpa-paused", reason);
                    break;
                }
            }
        }
    }
    let _ = claude.await;
    for tool in crate::tools::TOOLS {
        let event = match tool_status(tool) {
            Ok(state) if !state.configured => continue,
            Ok(state) => match state.warning {
                Some(e) => Err(e),
                None => tool_sync(tool).await,
            },
            Err(e) => Err(e),
        };
        match event {
            Ok(s) => { let _ = handle.emit("tool-synced", (tool, s)); }
            Err(e) => { let _ = handle.emit("tool-paused", (tool, e)); }
        }
    }
    ACTIVE.store(false, Ordering::Release);
}

#[cfg(test)]
#[test]
fn retry_only_transient_failures() {
    assert_eq!(retry_in(crate::storage::BUSY, 0), Some(8));
    assert_eq!(retry_in(crate::catalog::NET, 1), Some(30));
    assert_eq!(retry_in(crate::catalog::TEMPORARY, 2), None);
    assert_eq!(retry_in("Key 无效或已停用", 0), None);
    assert_eq!(retry_in("外部修改", 0), None);
}

pub fn run() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let setup = match args.as_slice() {
        [flag, value] if flag == "--setup" => match crate::setup::address(value) {
            Some(base) => Some(base),
            None => return,
        },
        _ => None,
    };
    if setup.is_none() && !args.is_empty() && !(args.len() == 1 && launch_test()) {
        if let Err(e) = cli(&args) {
            eprintln!("{e}");
            std::process::exit(1)
        }
        return;
    }
    let from_link = setup.is_some();
    tauri::Builder::default()
        .manage(SetupAddress(setup))
        .setup(move |app| {
            if launch_test() {
                println!("CPA_NATIVE_READY");
            }
            let open = MenuItem::with_id(app, "open", "打开 CPA", true, None::<&str>)?;
            let sync = MenuItem::with_id(app, "sync", "同步模型", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "退出 CPA", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open, &sync, &quit])?;
            let _tray = TrayIconBuilder::new()
                .icon(app.default_window_icon().unwrap().clone())
                .tooltip("CPA · 模型同步")
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "open" => show(app),
                    "quit" => app.exit(0),
                    "sync" => {
                        show(app);
                        let app = app.clone();
                        tauri::async_runtime::spawn(async move {
                            background(&app).await;
                        });
                    }
                    _ => (),
                })
                .on_tray_icon_event(|tray, event| {
                    if matches!(
                        event,
                        TrayIconEvent::Click {
                            button: MouseButton::Left,
                            button_state: MouseButtonState::Up,
                            ..
                        }
                    ) {
                        show(tray.app_handle())
                    }
                })
                .build(app)?;
            let handle = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                // Do not immediately refresh unrelated saved gateways on link launch.
                tokio::time::sleep(Duration::from_secs(if from_link { 1800 } else { 2 })).await;
                loop {
                    background(&handle).await;
                    tokio::time::sleep(Duration::from_secs(1800)).await;
                }
            });
            Ok(())
        })
        .on_window_event(|window, event| {
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                if status().is_ok_and(|s| s.configured) || claude_status().is_ok_and(|s| s.configured)
                    || crate::tools::TOOLS.into_iter().any(|t|tool_status(t).is_ok_and(|s|s.configured)) {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            status,
            window_ready,
            normalize_api_url,
            crate::updates::check_update,
            crate::updates::install_update,
            detect_codex,
            open_codex_guide,
            verify,
            apply,
            sync_models,
            claude_status, claude_verify, claude_apply, claude_sync, claude_restore,
            tool_status, tool_verify, tool_apply, tool_sync, tool_restore,
            restore
        ])
        .run(tauri::generate_context!())
        .expect("CPA 启动失败");
}
