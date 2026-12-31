import Darwin
import Foundation

private let claudeConflict = Failure("Claude Code 已有其他认证或配置被修改，已保留原设置。")
private let invalidSettings = Failure("无法解析 Claude Code 的 settings.json，未修改配置。")
private let fields = ["model", "apiKeyHelper"]
private let variables = [
  "ANTHROPIC_BASE_URL", "ANTHROPIC_MODEL", "ANTHROPIC_DEFAULT_HAIKU_MODEL",
  "ANTHROPIC_DEFAULT_SONNET_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL",
]
private let credentials = [
  "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN",
  "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
  "ANTHROPIC_CUSTOM_HEADERS", "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR",
]

private struct ClaudeProfile: Codable {
  let original: Data?
  let installed: Data
  let key: String
  let info: Summary
}

struct Claude {
  let store: Store
  private var tag: String { "claude:" + store.id }
  init(home: URL? = nil, base: URL = Store.root) throws {
    store = try Store(home: home, base: base, claude: true)
  }
  static var detected: Bool {
    let paths = [
      fm.homeDirectoryForCurrentUser.path + "/.local/bin", "/opt/homebrew/bin",
      "/usr/local/bin", ProcessInfo.processInfo.environment["PATH"] ?? "",
    ].joined(separator: ":")
    return Engine.hasCLI(in: paths, name: "claude")
  }
  private func scope(_ base: String) -> String { digest(Data((store.id + "\n" + base).utf8)) }
  private func decode(_ data: Data) throws -> ClaudeProfile {
    try Vault.open(ClaudeProfile.self, data, tag: tag)
  }
  private func parse(_ data: Data?) throws -> Object {
    guard let data else { return [:] }
    guard let doc = try? JSONSerialization.jsonObject(with: data) as? Object,
      doc["env"] == nil || doc["env"] is Object
    else { throw invalidSettings }
    return doc
  }
  private func encode(_ obj: Object) throws -> Data {
    try JSONSerialization.data(
      withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
      + Data([10])
  }
  // Check just the fields that CPA manages. Keep unrelated settings, even after an external edit.
  private func checked(_ raw: Data?, _ profile: ClaudeProfile?) throws -> Object {
    let doc = try parse(raw)
    let env = doc["env"] as? Object ?? [:]
    guard credentials.allSatisfy({ env[$0] == nil }) else { throw claudeConflict }
    if let profile {
      let prior = try parse(profile.installed)
      let old = prior["env"] as? Object ?? [:]
      guard doc["model"] == nil, doc["apiKeyHelper"] is String,
        doc["apiKeyHelper"] as? String == prior["apiKeyHelper"] as? String,
        variables.allSatisfy({ env[$0] is String && env[$0] as? String == old[$0] as? String })
      else { throw claudeConflict }
    } else if doc["apiKeyHelper"] != nil || env["ANTHROPIC_BASE_URL"] != nil {
      throw claudeConflict
    }
    return doc
  }
  func status() throws -> (Summary?, Bool) {
    if try contents(store.file(.profile)) == nil && contents(store.journal) == nil {
      return (nil, false)
    }
    return try store.locked {
      guard let data = try contents(store.file(.profile)) else { return (nil, false) }
      let pr = try decode(data)
      do {
        _ = try checked(contents(store.file(.config)), pr)
        return (pr.info, false)
      } catch { return (pr.info, true) }
    }
  }
  private func saved() throws -> ClaudeProfile {
    guard let data = try contents(store.file(.profile)) else { throw invalidState }
    let pr = try decode(data)
    _ = try checked(contents(store.file(.config)), pr)
    return pr
  }
  func key(for base: String) throws -> String {
    let pr = try saved()
    guard pr.info.apiURL == base else { throw Failure("请重新输入此地址的 Key。") }
    return pr.key
  }
  static func provide(_ tag: String) throws {
    var st = stat()
    guard fstat(STDOUT_FILENO, &st) == 0, [S_IFIFO, S_IFSOCK].contains(st.st_mode & S_IFMT)
    else { throw invalidState }
    let tool = try Claude()
    let pr = try tool.saved()
    guard let base = pr.info.apiURL, tool.scope(base) == tag else { throw invalidState }
    if let actual = ProcessInfo.processInfo.environment["ANTHROPIC_BASE_URL"] {
      let gateway = try messagesBase(base)
      guard actual == gateway || actual == gateway + "/"
      else { throw claudeConflict }
    }
    try FileHandle.standardOutput.write(contentsOf: Data(pr.key.utf8))
  }
  // Keep the key bound to the account URL. Only Messages uses the extra prefix.
  static func messagesBase(_ address: String) throws -> String {
    guard address.hasSuffix("/v1") else { throw badCatalog }
    return address == etherGateURL ? "https://ethergate.cn/anthropic" : String(address.dropLast(3))
  }
  static func etherGateModel(_ data: Object) throws -> String {
    // No count_tokens route on EtherGate. Require a unique grant for the
    // verified Messages model in the authenticated catalog.
    let flash = "deepseek-official/deepseek-flash"
    let success = data["success"] as? NSNumber
    guard data["error"] == nil,
      data["success"] == nil || (success.map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } == true),
      let rows = data["data"] as? [Object], rows.count <= 4096,
      rows.filter({ $0["id"] as? String == flash }).count == 1
    else { throw Failure("当前 Key 暂无可用于 Claude Code 的 EtherGate 模型，已保留原配置。") }
    return flash
  }
  static func candidates(_ rows: [Object]) -> [String] {
    let names = Set(
      rows.compactMap { $0["id"] as? String }.filter {
        !$0.isEmpty && $0.utf8.count <= 200
          && $0.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || "-._:/@+()".contains($0))
          }
      })
    func priority(_ id: String) -> Int {
      if id.hasPrefix("claude-sonnet") { return 0 }
      if id.hasPrefix("claude-") { return 1 }
      return id == preferred ? 2 : 3
    }
    return names.sorted { priority($0) == priority($1) ? $0 > $1 : priority($0) < priority($1) }
  }
  static func verify(_ key: String, base: String) async throws -> Summary {
    let address = try endpoint(base)
    guard address.hasSuffix("/v1"), let list = URL(string: address + "/models"),
      let count = URL(string: address + "/messages/count_tokens")
    else {
      throw Failure("Claude Code 接口地址需以 /v1 结尾。")
    }
    let data = try await Network.modelList(list, key: key)
    guard let rows = data["data"] as? [Object] else { throw badCatalog }
    let models = candidates(rows)
    guard !models.isEmpty else { throw Failure("当前 Key 暂无可用模型。") }
    if address == etherGateURL {
      return Summary(claude: try etherGateModel(data), total: models.count, base: address)
    }
    let declared = declaredModels(rows, endpoint: "anthropic")
    var fallback: String?
    for model in models.prefix(4) {
      try Task.checkCancellation()
      do {
        let probe = try await Network.request(count, key: key, countFor: model)
        if let tokens = probe["input_tokens"] as? NSNumber,
          CFGetTypeID(tokens) != CFBooleanGetTypeID(), tokens.intValue >= 0,
          tokens.doubleValue == Double(tokens.intValue)
        {
          return Summary(claude: model, total: models.count, base: address)
        }
      } catch Network.ProbeError.missingRoute {
        // Some gateways expose Messages but omit its optional counting route.
        // Do not generate a billable reply to probe them.
        if fallback == nil, data["error"] == nil, data["success"] as? Bool != false,
          declared.contains(model) { fallback = model }
      } catch Network.ProbeError.unsupported { continue }
    }
    if let model = fallback { return Summary(claude: model, total: models.count, base: address) }
    throw Failure("未找到支持 Messages 计数接口的模型，未修改配置。")
  }
  func update(_ newKey: String?, base: String, adding: Bool = false) async throws -> ResultInfo {
    let (old, raw) = try store.locked {
      (try contents(store.file(.profile)), try contents(store.file(.config)))
    }
    let prior = try old.map(decode)
    _ = try checked(raw, prior)
    let address: String
    let token: String
    if let newKey {
      token = newKey
      address = try endpoint(base)
    } else if adding {
      guard prior == nil else { throw claudeConflict }
      address = try endpoint(base)
      token = try Store().codexKey(for: address)
    } else {
      guard let prior, let url = prior.info.apiURL else { throw invalidState }
      token = prior.key
      address = url
    }
    let result = try await Self.verify(token, base: address)
    try Task.checkCancellation()
    guard let exe = Bundle.main.executableURL else { throw ioIssue }
    return try store.locked {
      guard try contents(store.file(.profile)) == old, try contents(store.file(.config)) == raw
      else { throw claudeConflict }
      return try apply(result, key: token, exe: exe, syncing: newKey == nil && !adding)
    }
  }
  func apply(_ info: Summary, key: String, exe: URL, syncing: Bool = false) throws -> ResultInfo {
    guard let address = info.apiURL, address.hasSuffix("/v1") else { throw badCatalog }
    let old = try contents(store.file(.profile))
    let prior = try old.map(decode)
    let raw = try contents(store.file(.config))
    var doc = try checked(raw, prior)
    let installed: Data
    if syncing {
      guard let prior, let raw, prior.info.apiURL == info.apiURL else { throw claudeConflict }
      let gateway = try Self.messagesBase(address)
      if prior.info.model == info.model,
         (doc["env"] as? Object)?[variables[0]] as? String == gateway {
        installed = raw
      } else {
        var env = doc["env"] as? Object ?? [:]
        env[variables[0]] = gateway
        for field in variables.dropFirst() { env[field] = info.model }
        doc["env"] = env
        installed = try encode(doc)
      }
    } else {
      guard !exe.path.hasPrefix("/Volumes/"), !exe.path.contains("/AppTranslocation/"),
        !exe.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
      else { throw Failure("请将 CPA 拖到「应用程序」文件夹再配置。") }
      let escaped = exe.path.replacingOccurrences(of: "'", with: "'\\''")
      doc["apiKeyHelper"] = "'\(escaped)' --claude-auth \(scope(address))"
      // Claude Code removes redundant model overrides on launch. Use a single source.
      doc.removeValue(forKey: "model")
      var env = doc["env"] as? Object ?? [:]
      env[variables[0]] = try Self.messagesBase(address)
      for field in variables.dropFirst() { env[field] = info.model }
      doc["env"] = env
      installed = try encode(doc)
    }
    let profile = ClaudeProfile(
      original: prior == nil ? raw : prior?.original,
      installed: installed, key: key, info: info)
    try privateDir(store.home)
    try store.commit([
      (.profile, old, try Vault.seal(profile, tag: tag)), (.config, raw, installed),
    ], switchingFrom: prior?.info.apiURL.flatMap { $0 != address ? $0 : nil })
    return ResultInfo(info: info, changed: installed != raw || prior?.key != key)
  }
  func restore() throws {
    try store.locked {
      guard let data = try contents(store.file(.profile)) else { throw invalidState }
      let pr = try decode(data)
      let raw = try contents(store.file(.config))
      var doc = try checked(raw, pr)
      let original = try parse(pr.original)
      for field in fields { doc[field] = original[field] }
      var env = doc["env"] as? Object ?? [:]
      let before = original["env"] as? Object
      for field in variables { env[field] = before?[field] }
      if before == nil && env.isEmpty { doc.removeValue(forKey: "env") } else { doc["env"] = env }
      let restored = try encode(doc) == encode(original) ? pr.original : encode(doc)
      try store.commit([(.config, raw, restored), (.profile, data, nil)])
    }
  }
}
