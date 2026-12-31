use std::path::Path;

fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        println!("cargo:rerun-if-changed=../native");
        println!("cargo:rerun-if-changed=../third_party/libyaml");
        println!("cargo:rerun-if-changed=../third_party/nlohmann");
        println!("cargo:rerun-if-changed=../macos/vendor");
        let mut cpp = cc::Build::new();
        cpp.cpp(true)
            .include("../third_party/libyaml")
            .define("YAML_DECLARE_STATIC", None)
            .file("../native/hermes.cpp")
            .file("../native/providers.cpp");
        let compiler = cpp.get_compiler();
        if compiler.is_like_msvc() {
            cpp.flag("/std:c++17").flag("/EHsc");
        } else {
            cpp.flag("-std=c++17").cpp_link_stdlib(None);
        }
        cpp.compile("hermes");
        cc::Build::new().include("../third_party/libyaml")
            .include("../native").define("YAML_DECLARE_STATIC", None)
            .define("HAVE_CONFIG_H", "1").warnings(false)
            .files(["api", "reader", "scanner", "parser"].map(|s| format!("../third_party/libyaml/{s}.c")))
            .compile("cpa_yaml");
        if !compiler.is_like_msvc() {
            // The installer must work without MinGW on the user's PATH.
            for lib in ["stdc++", "gcc_eh", "winpthread"] {
                let info = compiler.to_command().arg(format!("-print-file-name=lib{lib}.a"))
                    .output().expect("Missing Windows compiler");
                let name = String::from_utf8(info.stdout).unwrap();
                let path = Path::new(name.trim());
                if path.is_file() {
                    println!("cargo:rustc-link-search=native={}", path.parent().unwrap().canonicalize().unwrap().display());
                    println!("cargo:rustc-link-lib=static={lib}");
                } else if lib == "stdc++" {
                    panic!("Static C++ runtime not found");
                }
            }
        }
    }
    // Common Controls v6 exports TaskDialogIndirect, used by the Windows shell.
    let windows = tauri_build::WindowsAttributes::new()
        .app_manifest(include_str!("windows-app-manifest.xml"));
    tauri_build::try_build(tauri_build::Attributes::new().windows_attributes(windows))
        .expect("Windows resource build failed");
}
