import AppKit
import Foundation

#if !CPA_TESTING
  #error("Only run in an isolated CPA_TESTING build.")
#endif

@main enum ExtraToolTests {
  static func check(_ value: Bool, _ description: String) throws {
    if !value { throw Failure(description) }
  }
  static func main() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--tool-auth" {
      guard args.count == 3, let tool = Extra(rawValue: args[1]) else { exit(1) }
      do {
        try ToolStore(tool).provide(args[2])
        exit(0)
      } catch { exit(1) }
    }
    guard let exe = Bundle.main.executableURL,
      let path = ProcessInfo.processInfo.environment["CPA_TEST_ROOT"]
    else { throw unsafePath }
    let root = URL(fileURLWithPath: path).deletingLastPathComponent()
    for name in ["codex.png", "claude.png", "opencode.svg", "openclaw.svg", "pi.svg", "hermes.png"] {
      guard let image = NSImage(contentsOfFile: "build/CPA.app/Contents/Resources/tools/" + name),
        image.isValid
      else { throw Failure("Missing icon " + name) }
    }
    let fixture = "example-for-automated-testing"
    let piHome = ProcessInfo.processInfo.environment["PI_CODING_AGENT_DIR"]!
    unsetenv("PI_CODING_AGENT_DIR")
    for tool in Extra.allCases where tool.preview {
      print("testing", tool.rawValue)
      fflush(stdout)
      let icon = tool.rawValue + ([Extra.workbuddy, .zcode].contains(tool) ? ".png" : ".svg")
      guard let image = NSImage(contentsOfFile: "build/CPA.app/Contents/Resources/tools/" + icon),
        image.isValid else { throw Failure("Missing icon " + icon) }
      for existing in [false, true] {
        let home = root.appendingPathComponent("test-\(tool.rawValue)-\(existing)")
        let t = try ToolStore(tool, home: home)
        let config = t.store.file(.config), companion = t.store.file(.companion)
        if existing {
          try privateDir(config.deletingLastPathComponent())
          let seed: String
          switch tool {
          case .workbuddy: seed = #"[{"id":"other"}]"#
          case .codebuddy: seed = #"{"models":[{"id":"other"}],"availableModels":["other"]}"#
          case .kimi,.grok: seed = "# keep\nother = true\n"
          case .omp,.mcode: seed = "# keep\nother: true\n"
          case .dsh: seed = "- id: other\n  config: {}\n"
          default: seed = #"{"other":true}"#
          }
          if tool != .desktop { try Data(seed.utf8).write(to: config) }
          if tool.paired {
            let c = tool == .dsh ? "version: 1\nrefs: {OLD: test}\n" : tool == .gemini ? "OTHER=keep\n" :
              #"{"entries":[{"id":"other","name":"Other"}],"appliedId":"other"}"#
            try Data(c.utf8).write(to: companion)
          }
        }
        let initial = try contents(config), second = try contents(companion)
        var info = Summary(claude: "gpt-test", total: 3, base: "https://example.test/v1")
        info.visible = ["gpt-test", "claude-sonnet", "gemini-flash"]
        let first = try t.store.locked { try t.apply(info, key: fixture, exe: exe) }
        try check(first.changed && !first.info.visible.isEmpty, "setup")
        let generated = try String(contentsOf: config, encoding: .utf8)
        try check(generated.contains(fixture) == ![Extra.dsh,.gemini].contains(tool), "key placement")
        if existing && tool != .desktop { try check(generated.contains("other"), "preserve existing fields") }
        let again = try t.store.locked { try t.apply(info, key: fixture, exe: exe) }
        try check(!again.changed, "idempotent configuration")
        info.visible = ["gemini-pro","claude-opus"]
        info.apiURL = "https://new.example.test/v1"
        _ = try t.store.locked { try t.apply(info, key: "rotated-test-fixture", exe: exe) }
        let next = try Data(contentsOf: config)
        let other = try contents(companion)
        let merged = String(decoding: next + (other ?? Data()), as: UTF8.self)
        try check(!merged.contains("gpt-test") && !merged.contains(fixture) &&
          merged.contains("rotated-test-fixture") && merged.contains("new.example.test"), "sync and switch")
        try check(try !t.status().1, "status")
        let affected = tool.paired ? companion : config
        try Data("external".utf8).write(to: affected)
        try check(try t.status().1, "external edit recognized")
        var rejected = false
        do { try t.restore() } catch { rejected = true }
        try check(rejected, "external change prevented restore")
        try check(try Data(contentsOf: affected) == Data("external".utf8), "outside edit preserved")
        try (tool.paired ? other! : next).write(to: affected)
        try t.restore()
        try check(try contents(config) == Data(generated.utf8), "previous gateway")
        try t.restore()
        try check(try contents(config) == initial, "original bytes")
        try check(try contents(companion) == second, "original companion")
      }
      print("passed",tool.rawValue)
    }
    for data in [#"{"models":[{"id":"gpt-test"}]}"#, #"{"models":[],"models":[]}"#, "not json"] {
      let root2 = root.appendingPathComponent("bad-buddy")
      try privateDir(root2)
      let t = try ToolStore(.workbuddy, home: root2)
      let path = t.store.file(.config)
      try Data(data.utf8).write(to: path)
      let info = Summary(claude: "gpt-test", total: 1, base: baseURL)
      var refused = false
      do { _ = try t.store.locked { try t.apply(info, key: fixture, exe: exe) } } catch { refused = true }
      try check(refused, "collision or invalid document")
      try check(try contents(path) == Data(data.utf8), "bad input unmodified")
    }
    setenv("PI_CODING_AGENT_DIR", piHome, 1)
    for tool in Extra.allCases where !tool.preview {
      let t = try ToolStore(tool)
      let store = t.store
      try check(store.home.path.hasPrefix(root.path + "/"), "unexpected profile root")
      let config = store.file(.config)
      let companion = store.file(.companion)
      for existing in [false, true] {
        var info = Summary(claude: preferred, total: 2, base: baseURL)
        info.visible.append("other")
        try privateDir(store.home)
        let sample = tool == .hermes
          ? "# 已有配置🌿\r\nmodel:\r\n  default: old\r\n  context_length: 2048\r\nproviders:\r\n  other: {api: local}\r\n"
          : "{\"other\":true}\n"
        let before = existing ? Data(sample.utf8) : nil
        let prefs = existing && tool == .hermes ? Data("# 保留\nFOO=test".utf8) :
          existing && tool == .pi
          ? Data("{\"theme\":\"light\",\"defaultModel\":\"custom\"}".utf8) : nil
        if let before { try before.write(to: config) }
        if let prefs { try prefs.write(to: companion) }
        _ = try store.locked { try t.apply(info, key: fixture, exe: exe) }
        let first = try Data(contentsOf: config)
        try check(!String(decoding: first, as: UTF8.self).contains(fixture), "credential in config")
        if tool == .hermes {
          try check(String(decoding: try Data(contentsOf: companion), as: UTF8.self).contains(fixture), "key binding")
          let yaml = String(decoding: first, as: UTF8.self)
          try check(yaml.contains("custom:aishui-cpa") && yaml.contains("key_env"), "Hermes provider")
          if existing {
            try check(yaml.contains("context_length: 2048") && yaml.contains("other: {api: local}") && yaml.hasPrefix("# 已有配置"), "preserve unrelated YAML")
          }
        } else if tool != .openclaw {
          try check(
            !String(decoding: try Data(contentsOf: companion), as: UTF8.self).contains(fixture),
            "credential in companion")
        }
        let summary = try t.status()
        try check(!summary.1 && summary.0?.visible.count == 2, "initial status")
        let tag = digest(Data((store.id + "\n" + baseURL).utf8))
        func helper(_ scope: String) throws -> Bool {
          let process = Process()
          let out = Pipe()
          let input = Pipe()
          process.executableURL = exe
          process.arguments = ["--tool-auth", tool.rawValue, scope]
          process.standardOutput = out
          process.standardInput = input
          process.standardError = FileHandle.nullDevice
          try process.run()
          if tool == .openclaw {
            try input.fileHandleForWriting.write(
              contentsOf: Data(
                #"{"protocolVersion":1,"provider":"aishui-cpa","ids":["client"]}"#.utf8))
          }
          try input.fileHandleForWriting.close()
          let data = out.fileHandleForReading.readDataToEndOfFile()
          process.waitUntilExit()
          if process.terminationStatus != 0 {
            try check(data.isEmpty, "failure must not write bytes")
            return false
          }
          if tool == .openclaw {
            let result = try JSONSerialization.jsonObject(with: data) as? Object
            return (result?["values"] as? [String: String])?["client"] == fixture
          }
          return data == Data(fixture.utf8)
        }
        try check(try helper(tag) == (tool != .hermes), "credential helper")
        try check(!(try helper("wrong")), "wrong audience")
        let originalProfile = try Data(contentsOf: store.file(.profile))
        let originalCompanion = try contents(companion)
        var alternate = info
        alternate.apiURL = "https://api.88api.net/v1"
        _ = try store.locked { try t.apply(alternate, key: "other-fixture", exe: exe) }
        try check(!(try helper(tag)), "old helper must not read a different provider's key")
        try check(try store.priorAddresses() == [baseURL], "saved gateway")
        try check(try ToolStore.sharedKey(for: baseURL, preferred: store) == fixture, "original key")
        try t.restore()
        try check(try Data(contentsOf: store.file(.profile)) == originalProfile, "restore profile")
        try check(try Data(contentsOf: config) == first, "restore previous config")
        try check(try contents(companion) == originalCompanion, "restore companion")
        try check(try helper(tag) == (tool != .hermes), "previous helper after restore")
        info.visible = ["other"]
        info.model = "other"
        _ = try store.locked { try t.apply(info, key: fixture, exe: exe) }
        let changed = try Data(contentsOf: config)
        try check(changed != first, "catalog synchronization")
        try Data("{}".utf8).write(to: config)
        try check(try t.status().1, "conflict warning")
        try check(!(try helper(tag)), "changed settings rejected")
        var refused = false
        do { try t.restore() } catch { refused = true }
        try check(refused, "conflicting restore")
        try changed.write(to: config)
        try t.restore()
        try check(try contents(config) == before, "exact restore")
        try check(try contents(companion) == prefs, "companion restore")
        try check(try contents(store.file(.profile)) == nil, "backup cleanup")
      }
      print("\(tool.rawValue) passed creation, merge, helper, sync, conflict and restore")
    }
  }
}
