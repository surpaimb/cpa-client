import Darwin
import Foundation

#if !CPA_TESTING
  #error("Use the test build only.")
#endif
@main enum Tests {
  static func expectFailure(_ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw Failure("Expected operation to be rejected")
  }
  static func require(_ ok: Bool, _ reason: String) throws {
    if !ok { throw Failure(reason) }
  }
  static func main() async {
    do {
      try run()
      print("All checks passed")
    } catch {
      print("FAIL:", error.localizedDescription)
      exit(1)
    }
  }
  static func checkEtherGateSettings(_ scratch: URL, _ exe: URL) throws {
    let tool = try Claude(home: scratch.appendingPathComponent("claude"),
                          base: scratch.appendingPathComponent("claude-profiles"))
    try privateDir(tool.store.home)
    let file = tool.store.file(.config)
    let original = Data(#"{"env":{"OTHER":"keep"},"theme":"dark"}"#.utf8)
    try original.write(to: file)
    let fake = UUID().uuidString
    let info = Summary(claude: "deepseek-official/deepseek-flash", total: 1, base: etherGateURL)
    func update(_ sync: Bool) throws -> ResultInfo {
      try tool.store.locked { try tool.apply(info, key: fake, exe: exe, syncing: sync) }
    }
    try require(try update(false).changed, "initial EtherGate settings")
    let saved = try Data(contentsOf: file)
    let doc = try JSONSerialization.jsonObject(with: saved) as? Object
    let env = doc?["env"] as? Object
    try require(env?["ANTHROPIC_BASE_URL"] as? String == "https://ethergate.cn/anthropic", "Messages URL")
    try require(env?["OTHER"] as? String == "keep", "unmanaged settings")
    try require(try tool.key(for: etherGateURL) == fake, "account URL binding")
    try expectFailure { _ = try tool.key(for: "https://ethergate.cn/anthropic") }
    let text = String(decoding: saved, as: UTF8.self)
    try require(!text.contains(fake), "no plaintext key")
    try require(try !update(true).changed, "stable EtherGate sync")
    let edited = Data(text.replacingOccurrences(of: "ethergate.cn/anthropic", with: "example.org/other").utf8)
    try edited.write(to: file)
    try expectFailure { _ = try update(true) }
    try require(try Data(contentsOf: file) == edited, "keep externally modified address")
    try saved.write(to: file)
    try tool.restore()
    try require(try Data(contentsOf: file) == original, "restore original Claude settings")
    print("EtherGate configuration, sync, conflict and restore passed")
  }
  static func run() throws {
    try require(Network.catalogQuery(base: etherGateURL, version: "") ==
      URLQueryItem(name: "client_version", value: "0.0.0"), "EtherGate without Codex")
    try require(Network.catalogQuery(base: etherGateURL, version: "0.178.0-alpha.5") ==
      URLQueryItem(name: "client_version", value: "0.178.0-alpha.5"), "Codex CLI version")
    for other in [baseURL, "https://ethergate.cn.example/v1", "https://ethergate.cn/custom/v1"] {
      try require(Network.catalogQuery(base: other, version: "") ==
        URLQueryItem(name: "format", value: "codex"), "unrelated catalog")
      try require(try Claude.messagesBase(other) == String(other.dropLast(3)), "unrelated Messages")
    }
    try require(try Claude.messagesBase(etherGateURL) == "https://ethergate.cn/anthropic", "Messages")
    let flash = "deepseek-official/deepseek-flash"
    let row = ["id": flash]
    try require(try Claude.etherGateModel(["data": [row]]) == flash, "Messages grant")
    for invalid: Object in [["data": [["id": "deepseek/deepseek-flash"]]], ["data": [row, row]],
                             ["data": [row], "error": [:]], ["data": [row], "success": false],
                             ["data": [row], "success": "false"], ["data": [row, NSNull()]]] {
      try expectFailure { _ = try Claude.etherGateModel(invalid) }
    }
    print("EtherGate catalog, Messages address and grant checks passed")
    let cases = try JSONDecoder().decode([[String?]].self,
      from: Data(contentsOf: URL(fileURLWithPath: "script/setup-cases.json")))
    for row in cases {
      try require(setupAddress(row[0]!) == row[1], "setup link " + row[0]!)
    }
    print("Setup link checks:", cases.count)
    let sample = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let source = try JSONSerialization.jsonObject(with: sample) as! Object
    let ids = (source["models"] as! [Object]).compactMap { $0["slug"] as? String }
    var catalog = try Catalog(source, allowed: Set(ids))
    try require(catalog.best == preferred && catalog.visible.count > 1, "preferred")
    guard let codex = Engine.binary else { throw Failure("Missing Codex") }
    try catalog.check { try Engine.run(codex, catalog: $0) }
    print(
      "Codex", Engine.version(), catalog.visible.count, "visible", catalog.models.count,
      "total; catalog probe OK")
    let scratch = systemPath(fm.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    try privateDir(scratch)
    defer { try? fm.removeItem(at: scratch) }
    let cli = scratch.appendingPathComponent("codex")
    try require(!Engine.hasCLI(in: scratch.path), "empty path")
    try Data().write(to: cli)
    try require(!Engine.hasCLI(in: scratch.path), "non-executable")
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    try require(Engine.hasCLI(in: scratch.path), "installed CLI")
    let store = try Store(
      home: scratch.appendingPathComponent("临时 测试"), base: scratch.appendingPathComponent("Support")
    )
    let fake = UUID().uuidString
    let exe = URL(fileURLWithPath: "/Applications/CPA.app/Contents/MacOS/CPA")
    try checkEtherGateSettings(scratch, exe)
    let config = store.file(.config)
    func save(_ cat: Catalog, _ initial: Bool = false) throws -> ResultInfo {
      try store.locked { try store.apply(cat, key: initial ? fake : nil, exe: exe) }
    }
    try privateDir(store.home)
    let auth = store.home.appendingPathComponent("auth.json")
    try Data("untouched".utf8).write(to: auth)
    let original = Data(
      "# 中文注释\r\nmodel = 'old' # keep\r\nmodel_provider = 'old_provider'\r\n[projects.demo]\r\ntrust_level='trusted'\r\n[model_providers.old_provider]\r\nname='old'\r\nbase_url='http://127.0.0.1:1/v1'\r\nwire_api='responses'\r\n"
        .utf8)
    try original.write(to: config)
    try require(try endpoint(" https://CPA.aishui.ren/ ") == baseURL, "default API")
    for bad in ["https://ex.com/../v1", "https://api.example/?x=y", "https://user@ex.com",
                "http://remote.local", "https://ex.com:99999", "https://host/#key", ""] {
      try expectFailure { _ = try endpoint(bad) }
    }
    let custom = "http://127.0.0.1:8317/alt/v1"
    _ = try store.locked { try store.apply(catalog, key: fake, exe: exe, base: custom + "/") }
    try require(try store.status().0?.apiURL == custom, "saved address")
    try require(try save(catalog).info.apiURL == custom, "sync keeps address")
    let customConfig = try String(contentsOf: config, encoding: .utf8)
    try require(customConfig.contains(custom) && customConfig.contains(audience(custom)!), "provider base")
    try require(audience(baseURL) == nil && audience(custom) != audience(baseURL), "legacy scope")
    _ = try save(catalog, true)
    try require(try store.status().0?.apiURL == baseURL, "switch back")
    try store.restore()
    try require(try store.status().0?.apiURL == custom, "restore the previous gateway first")
    try require(try String(contentsOf: config, encoding: .utf8) == customConfig, "exact gateway restore")
    try store.restore()
    try require(try Data(contentsOf: config) == original, "custom exact restore")
    let applied = try save(catalog, true)
    try require(applied.info.model == preferred && applied.changed, "initial")
    let newConfig = try String(contentsOf: config, encoding: .utf8)
    try require(
      newConfig.contains(baseURL) && newConfig.contains("--codex-auth")
        && !newConfig.contains(fake), "command authentication")
    let binary = try Data(contentsOf: store.file(.profile))
    try require(binary.range(of: Data(fake.utf8)) == nil, "encrypted")
    try require(try store.decode(binary).key == fake, "decryption")
    try expectFailure { _ = try store.decode(binary + Data([1])) }
    try require(try store.status().1 == false, "status")
    let task = Process()
    task.executableURL = codex
    task.arguments = ["debug", "models"]
    task.environment = [
      "HOME": scratch.path, "CODEX_HOME": store.home.path, "PATH": "/usr/bin:/bin",
    ]
    task.currentDirectoryURL = scratch
    task.standardOutput = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    try require(task.terminationStatus == 0, "Codex reads actual CPA config")
    try require(try !save(catalog).changed, "idempotent")
    let limited = try Catalog(source, allowed: [catalog.visible[1]])
    try require(try save(limited).info.pending, "first removal pending")
    try require(try save(limited).info.model == limited.best, "confirmed fallback")
    try store.restore()
    try require(try Data(contentsOf: config) == original, "byte exact undo")
    try require(
      try contents(store.file(.models)) == nil && contents(store.file(.profile)) == nil,
      "no residual profile")
    print("Apply / parse / encryption / tamper / sync / failover / exact restoration OK")
    _ = try save(catalog, true)
    let active = try String(contentsOf: config, encoding: .utf8)
    try active.replacingOccurrences(of: baseURL, with: "https://invalid.example").write(
      to: config, atomically: true, encoding: .utf8)
    try expectFailure { _ = try save(catalog) }
    try expectFailure { try store.restore() }
    try (active + "\n[projects.added]\ntrust_level='trusted'\n").write(
      to: config, atomically: true, encoding: .utf8)
    try store.restore()
    let merged = try String(contentsOf: config, encoding: .utf8)
    try require(
      merged.contains("projects.added") && merged.contains("# keep")
        && !merged.contains("cpa_aishui"), "merge")
    try fm.removeItem(at: config)
    _ = try save(catalog, true)
    try store.restore()
    try require(!fm.fileExists(atPath: config.path), "restore absent")
    try Data("[broken".utf8).write(to: config)
    try expectFailure { _ = try save(catalog, true) }
    try fm.removeItem(at: config)
    try fm.createSymbolicLink(at: config, withDestinationURL: auth)
    try expectFailure { _ = try save(catalog, true) }
    try fm.removeItem(at: config)
    try fm.linkItem(at: auth, to: config)
    try expectFailure { _ = try save(catalog, true) }
    try fm.removeItem(at: config)
    try require(try Data(contentsOf: auth) == Data("untouched".utf8), "auth was modified")
    try store.locked { try expectFailure { try store.locked {} } }
    let undo = [Undo(slot: .config, original: original, newHash: digest(Data("pending".utf8)))]
    try Vault.seal(undo, tag: "rollback:" + store.id).write(to: store.journal)
    try Data("pending".utf8).write(to: config)
    try store.locked {}
    try require(
      try Data(contentsOf: config) == original && !fm.fileExists(atPath: store.journal.path),
      "rollback")
    print(
      "Provider conflict / unrelated edits / absent config / bad TOML / links / auth.json / lock / recovery OK"
    )
  }
}
