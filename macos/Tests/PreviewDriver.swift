import Darwin
import Foundation
#if !CPA_TESTING
  #error("Test-only driver")
#endif

@main enum PreviewDriver {
  static func main() async {
    let env = ProcessInfo.processInfo.environment
    guard let root = env["CPA_TEST_ROOT"], let base = env["CPA_LOOPBACK"],
      base.hasPrefix("http://127.0.0.1:"), let name = env["CPA_TEST_TOOL"],
      let tool = Extra(rawValue: name), tool.preview,
      fm.fileExists(atPath: root + "/.isolated") else { exit(1) }
    let home = URL(fileURLWithPath: root).appendingPathComponent("." + name)
    do {
      let store = try ToolStore(tool, home: home)
      switch CommandLine.arguments.last {
      case "configure":
        guard let input = readLine() else { exit(2) }
        _ = try await store.update(input, base: base, adding: true)
      case "sync": _ = try await store.update(nil, base: base, adding: false)
      case "restore": try store.restore()
      default: exit(3)
      }
    } catch { exit(4) }
  }
}
