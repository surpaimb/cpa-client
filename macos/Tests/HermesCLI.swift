import Foundation

#if !CPA_TESTING
#error("Hermes integration driver is test-only")
#endif
@main enum HermesCLI {
  static func main() async {
    do {
      let env = ProcessInfo.processInfo.environment
      guard let root = env["CPA_TEST_ROOT"], let home = env["HERMES_HOME"],
        let base = env["CPA_LOOPBACK"], base.hasPrefix("http://127.0.0.1:"),
        home == root + "/agent", env["PI_CODING_AGENT_DIR"] == root + "/pi",
        fm.fileExists(atPath: root + "/.isolated") else { exit(2) }
      let t = try ToolStore(.hermes)
      let pi = try ToolStore(.pi)
      switch CommandLine.arguments.last {
      case "apply":
        guard Extra.hermes.detected, let token = readLine() else { exit(3) }
        _ = try await pi.update(token, base: base, adding: true)
        let reused = try ToolStore.sharedKey(for: base)
        _ = try await t.update(reused, base: base, adding: true)
      case "sync": _ = try await t.update(nil, base: base, adding: false)
      case "restore": try t.restore()
      case "finish":
        guard try t.status().0 == nil, try pi.status().0 != nil else { exit(4) }
        try pi.restore()
      default: exit(2)
      }
    } catch {
      print((error as? Failure)?.message ?? "isolated test failed")
      exit(1)
    }
  }
}
