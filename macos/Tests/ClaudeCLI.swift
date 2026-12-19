import Foundation

#if !CPA_TESTING
  #error("Test harness only")
#endif

@main enum ClaudeTests {
  static func main() async {
    let args = CommandLine.arguments
    let env = ProcessInfo.processInfo.environment
    guard let root = env["CPA_TEST_ROOT"], root.hasSuffix("/profiles"),
      env["CODEX_HOME"] != nil, env["CLAUDE_CONFIG_DIR"] != nil
    else { exit(1) }
    do {
      let claude = try Claude()
      switch args[1] {
      case "--codex-auth":
        try Store.provide(args[2], expected: args.count > 3 ? args[3] : nil)
      case "codex":
        let key = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        _ = try await Store().update(key, base: args[2])
      case "codex-sync": _ = try await Store().update(nil, base: baseURL)
      case "codex-restore": try Store().restore()
      case "--claude-auth":
        try Claude.provide(args[2])
      case "prepare":
        let store = try Store()
        let fixture = String(
          decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        let state = Profile(
          original: nil, installedHash: "", block: "", key: fixture,
          info: Summary(claude: preferred, total: 1, base: args[2]), missing: [])
        try store.locked {
          try Vault.seal(state, tag: "state:" + store.id).write(
            to: store.file(.profile), options: .withoutOverwriting)
        }
      case "add": _ = try await claude.update(nil, base: args[2], adding: true)
      case "sync": _ = try await claude.update(nil, base: baseURL)
      case "restore": try claude.restore()
      default: exit(1)
      }
    } catch {
      FileHandle.standardError.write(Data("Operation rejected\n".utf8))
      exit(1)
    }
  }
}
