import Darwin
import Foundation

enum Extra: String, CaseIterable {
  case opencode, openclaw, pi, hermes
  case desktop, gemini, grok, mcode, kimi, dsh, agy, omp, copilot, workbuddy, codebuddy, zcode, qoder, stepcode
  var preview: Bool { ![.opencode, .openclaw, .pi, .hermes].contains(self) }
  var paired: Bool { [.opencode, .pi, .hermes, .desktop, .gemini, .dsh].contains(self) }
  var detected: Bool {
    let search = [
      fm.homeDirectoryForCurrentUser.path + "/.local/bin", "/opt/homebrew/bin",
      "/usr/local/bin", ProcessInfo.processInfo.environment["PATH"] ?? "",
    ]
    if self == .hermes, let home = try? self.home(),
      fm.isExecutableFile(atPath: home.appendingPathComponent("hermes-agent/venv/bin/hermes").path)
    { return true }
    let apps: [Extra: String] = [.desktop: "Claude", .workbuddy: "WorkBuddy", .zcode: "ZCode", .agy: "Antigravity", .dsh: "DeepSeek Harness"]
    if let app = apps[self], ["/Applications", fm.homeDirectoryForCurrentUser.path + "/Applications"]
      .contains(where: { fm.fileExists(atPath: $0 + "/" + app + ".app") }) { return true }
    if self == .desktop || self == .workbuddy { return false }
    let aliases: [Extra: [String]] = [
      .codebuddy: ["codebuddy", "cbc"],
      .qoder: ["qoder", "qodercn"],
      .mcode: ["mcode", "minimax"],
      .agy: ["agy", "antigravity"],
      .kimi: ["kimi", "kimi-code"],
      .stepcode: ["step", "stepcode"],
    ]
    return (aliases[self] ?? [rawValue]).contains { Engine.hasCLI(in: search.joined(separator: ":"), name: $0) }
  }
  func home() throws -> URL {
    let env = ProcessInfo.processInfo.environment
    let key: String
    let folder: String
    switch self {
    case .desktop: key = ""; folder = "Library/Application Support/Claude-3p/configLibrary"
    case .gemini: key = ""; folder = ".gemini"
    case .grok: key = "GROK_HOME"; folder = ".grok"
    case .mcode: key = "MINIMAX_DATA_DIR"; folder = ".minimax"
    case .kimi: key = "KIMI_CODE_HOME"; folder = ".kimi-code"
    case .dsh: key = "DSH_HOME"; folder = ".dsh"
    case .agy: key = ""; folder = ".gemini/config"
    case .omp: key = ""; folder = ".omp/agent"
    case .copilot: key = "COPILOT_HOME"; folder = ".copilot"
    case .workbuddy: key = "WORKBUDDY_CONFIG_DIR"; folder = ".workbuddy"
    case .codebuddy: key = "CODEBUDDY_CONFIG_DIR"; folder = ".codebuddy"
    case .zcode: key = ""; folder = ".zcode/v2"
    case .qoder: key = ""; folder = ".qoder"
    case .stepcode: key = ""; folder = ".stepcode"
    case .hermes:
      key = "HERMES_HOME"
      folder = ".hermes"
      if !(env["HERMES_DATA_DIR_SUFFIX"] ?? "").isEmpty { throw unsupportedHermes }
    case .opencode:
      key = "XDG_CONFIG_HOME"
      folder = ".config"
    case .openclaw:
      key = "OPENCLAW_STATE_DIR"
      folder = ".openclaw"
    case .pi:
      key = "PI_CODING_AGENT_DIR"
      folder = ".pi/agent"
    }
    var dir = fm.homeDirectoryForCurrentUser.appendingPathComponent(folder)
    if self == .qoder {
      let cn = fm.homeDirectoryForCurrentUser.appendingPathComponent(".qoder-cn")
      let global = fm.fileExists(atPath: dir.path), local = fm.fileExists(atPath: cn.path)
      if local && global { throw Failure("检测到两个 Qoder 版本，已保留两份配置。") }
      if local || (!global && Engine.hasCLI(in: env["PATH"] ?? "", name: "qodercn")) { return cn }
    }
    if !key.isEmpty, let value = env[key], !value.isEmpty {
      guard value.hasPrefix("/") else { throw unsafePath }
      dir = URL(fileURLWithPath: value)
    }
    return self == .opencode ? dir.appendingPathComponent("opencode") : dir
  }
}

private let unsupportedHermes = Failure("请检查 Hermes 的配置目录、当前档案和 YAML 格式，已保留原设置。")
private let provider = "aishui-cpa"
private let incompatibleFile = Failure("配置格式不兼容，已保留原文件。请检查 JSON 和配置目录。")
private struct ToolFiles: Codable, Equatable {
  var config: Data?
  var companion: Data?
}
private struct ToolProfile: Codable {
  let key: String
  let info: Summary
  let original: ToolFiles
  let installed: ToolFiles
}

private func decodeJSON(_ data: Data?) throws -> Object {
  guard let data else { return [:] }
  guard let object = try? JSONSerialization.jsonObject(with: data) as? Object else {
    throw incompatibleFile
  }
  return object
}
private func encodeJSON(_ object: Object) throws -> Data {
  try JSONSerialization.data(
    withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    + Data([10])
}
private func get(_ doc: Object, _ path: String) throws -> Any? {
  var current: Any = doc
  for key in path.split(separator: "/") {
    guard let obj = current as? Object else { throw incompatibleFile }
    guard let v = obj[String(key)] else { return nil }
    current = v
  }
  return current
}
private func set(_ doc: inout Object, _ path: String, _ newValue: Any?, original: Object = [:])
  throws
{
  let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
  let key = parts[0]
  if parts.count == 1 {
    doc[key] = newValue
    return
  }
  if doc[key] != nil && !(doc[key] is Object) { throw incompatibleFile }
  var child = doc[key] as? Object ?? [:]
  try set(&child, parts[1], newValue, original: original[key] as? Object ?? [:])
  doc[key] = child.isEmpty && original[key] == nil ? nil : child
}

struct ToolStore {
  let tool: Extra
  let store: Store
  private var tag: String { "tool:" + store.id }
  private func scope(_ base: String) -> String { digest(Data((store.id + "\n" + base).utf8)) }
  init(_ tool: Extra, home: URL? = nil, base: URL = Store.root) throws {
    self.tool = tool
    store = try Store(home: home ?? tool.home(), base: base, tool: tool.rawValue)
  }
  private var fields: [String] {
    switch tool {
    case .opencode: return ["provider/" + provider, "model"]
    case .openclaw:
      return [
        "models/providers/" + provider, "secrets/providers/" + provider, "agents/defaults/model",
      ]
    case .pi: return ["providers/" + provider]
    default: return [] // Whole-file snapshots for credential-bearing tools.
    }
  }
  private func readFiles() throws -> ToolFiles {
    let env = ProcessInfo.processInfo.environment
    if tool.preview {
      let overrides: [Extra: [String]] = [
        .copilot: ["COPILOT_PROVIDERS_CONFIG", "COPILOT_PROVIDER_BASE_URL"],
        .omp: ["OMP_PROFILE", "PI_PROFILE", "PI_CONFIG_DIR", "OMP_AGENT_DIR", "PI_CODING_AGENT_DIR"],
        .stepcode: ["STEPCODE_CONFIG_DIR", "STEP_CODING_AGENT_DIR"], .dsh: ["CPA_DSH_API_KEY"],
        .mcode: ["MAVIS_DATA_DIR"]
      ]
      guard !(overrides[tool] ?? []).contains(where: { !(env[$0] ?? "").isEmpty }),
        !fm.fileExists(atPath: store.file(.config).path + ".lock")
      else { throw Failure("检测到自定义目录、凭据覆盖或文件锁，已保留原配置。") }
    }
    if tool == .hermes {
      if let active = try contents(store.home.appendingPathComponent("active_profile")),
        !["", "default"].contains(String(decoding: active, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
      { throw unsupportedHermes }
    }
    if tool == .opencode
      && (fm.fileExists(atPath: store.home.appendingPathComponent("opencode.jsonc").path)
        || env["OPENCODE_CONFIG"] != nil || env["OPENCODE_CONFIG_DIR"] != nil)
    {
      throw incompatibleFile
    }
    if tool == .openclaw, let path = env["OPENCLAW_CONFIG_PATH"], path != store.file(.config).path {
      throw incompatibleFile
    }
    return try ToolFiles(
      config: contents(store.file(.config)),
      companion: tool.paired ? contents(store.file(.companion)) : nil)
  }
  private func decode(_ data: Data) throws -> ToolProfile {
    try Vault.open(ToolProfile.self, data, tag: tag)
  }
  private func check(_ now: ToolFiles, _ prior: ToolProfile?) throws {
    if tool == .hermes || tool.preview {
      if let prior, now != prior.installed { throw conflict }
      return
    }
    let doc = try decodeJSON(now.config)
    if tool == .opencode && doc["providers"] != nil { throw incompatibleFile }
    if tool == .openclaw, let allow = try get(doc, "agents/defaults/models"),
      (allow as? Object)?.isEmpty != true
    {
      throw conflict
    }
    guard let prior else {
      if try get(doc, fields[0]) != nil { throw conflict }
      if tool == .openclaw, try get(doc, fields[1]) != nil { throw conflict }
      if tool == .opencode && now.companion != nil { throw conflict }
      return
    }
    func compare(_ a: Data?, _ b: Data?, _ paths: [String]) throws {
      let lhs = try decodeJSON(a)
      let rhs = try decodeJSON(b)
      for path in paths {
        guard let value = try get(lhs, path) as? NSObject, let old = try get(rhs, path),
          value.isEqual(old)
        else { throw conflict }
      }
    }
    try compare(now.config, prior.installed.config, fields)
    if tool == .pi {
      try compare(now.companion, prior.installed.companion, ["defaultProvider", "defaultModel"])
    } else if now.companion != prior.installed.companion {
      throw conflict
    }
  }
  func status() throws -> (Summary?, Bool) {
    if try contents(store.file(.profile)) == nil && contents(store.journal) == nil {
      return (nil, false)
    }
    return try store.locked {
      guard let data = try contents(store.file(.profile)) else { return (nil, false) }
      let pr = try decode(data)
      do {
        try check(readFiles(), pr)
        return (pr.info, false)
      } catch { return (pr.info, true) }
    }
  }
  private func saved() throws -> ToolProfile {
    try store.locked {
      guard let data = try contents(store.file(.profile)) else { throw invalidState }
      let pr = try decode(data)
      try check(readFiles(), pr)
      return pr
    }
  }
  // Archived credentials are available only to explicit setup, never to a running tool helper.
  private struct Saved: Decodable { let info: Summary; let key: String }
  private static func archived(_ store: Store, base: String) throws -> String? {
    guard let blob = try store.savedGateway(base) else { return nil }
    let prefix = store.id.hasPrefix("claude-") ? "claude:" : store.id.contains("-") ? "tool:" : "state:"
    let record = try Vault.open(Saved.self, blob, tag: prefix + store.id)
    guard (record.info.apiURL ?? baseURL) == base else { throw invalidState }
    return record.key
  }
  static func sharedKey(for address: String, preferred: Store? = nil) throws -> String {
    let base = try endpoint(address)
    if let preferred, let key = try archived(preferred, base: base) { return key }
    if let key = try? Store().codexKey(for: base) { return key }
    if let key = try? Claude().key(for: base) { return key }
    for tool in Extra.allCases {
      if let pr = try? ToolStore(tool).saved(), pr.info.apiURL == base { return pr.key }
    }
    var stores = [try Store(), try Store(claude: true)]
    stores += Extra.allCases.compactMap { try? ToolStore($0).store }
    for store in stores {
      if let key = try? archived(store, base: base) { return key }
    }
    throw Failure("当前地址没有可复用的 Key，请重新输入。")
  }
  func provide(_ tag: String) throws {
    guard tool != .hermes, !tool.preview else { throw invalidState }
    var st = stat()
    guard fstat(STDOUT_FILENO, &st) == 0, [S_IFIFO, S_IFSOCK].contains(st.st_mode & S_IFMT) else {
      throw invalidState
    }
    if tool == .openclaw {
      guard fstat(STDIN_FILENO, &st) == 0, [S_IFIFO, S_IFSOCK].contains(st.st_mode & S_IFMT) else {
        throw invalidState
      }
      let data = try FileHandle.standardInput.read(upToCount: 4096)
      let req = try decodeJSON(data)
      guard req["protocolVersion"] as? Int == 1, req["provider"] as? String == provider,
        req["ids"] as? [String] == ["client"]
      else { throw invalidState }
    }
    let pr = try saved()
    guard let base = pr.info.apiURL, scope(base) == tag else { throw invalidState }
    let output =
      try tool == .openclaw
      ? encodeJSON(["protocolVersion": 1, "values": ["client": pr.key]]) : Data(pr.key.utf8)
    try FileHandle.standardOutput.write(contentsOf: output)
  }
  static func verify(_ token: String, base: String, tool: Extra? = nil) async throws -> Summary {
    let base = try endpoint(base)
    guard let url = URL(string: base + "/models") else { throw badCatalog }
    let data = try await Network.request(url, key: token)
    guard let rows = data["data"] as? [Object], rows.count <= 4096 else { throw badCatalog }
    let exclude = [
      "embedding", "rerank", "whisper", "tts-", "audio", "realtime", "image", "moderation",
      "transcribe", "dall-e", "sora-",
    ]
    let ids = Claude.candidates(rows).filter { name in
      !["__proto__", "prototype", "constructor"].contains(name)
        && !exclude.contains(where: name.lowercased().contains)
    }.sorted()
    guard let first = ids.first else { throw badCatalog }
    var summary = Summary(
      claude: ids.contains(preferred) ? preferred : first, total: rows.count, base: base)
    summary.visible = ids
    if let tool, tool.preview {
      var endpoints = Object()
      for row in rows {
        if let name = row["id"] as? String, let types = row["supported_endpoint_types"] {
          endpoints[name] = types
        }
      }
      _ = try projection(tool, &summary, endpoints: endpoints)
    }
    return summary
  }
  private func project(_ before: ToolFiles, _ info: Summary, exe: URL) throws -> ToolFiles {
    guard let base = info.apiURL, exe.path.hasPrefix("/"),
      !exe.path.contains(where: { "\"$\\\u{60}\n\r".contains($0) })
    else { throw unsafePath }
    let tag = scope(base)
    let model = provider + "/" + info.model
    let rows = info.visible.map { ["id": $0, "name": $0] }
    var doc = try decodeJSON(before.config)
    var companion: Data?
    switch tool {
    case .opencode:
      let models = Dictionary(uniqueKeysWithValues: info.visible.map { ($0, ["name": $0]) })
      try set(
        &doc, fields[0],
        [
          "npm": "@ai-sdk/openai-compatible", "name": "CPA", "models": models,
          "api": base, "options": ["baseURL": base],
        ] as Object)
      doc["model"] = model
      guard let url = Bundle.main.url(forResource: "opencode", withExtension: "js") else {
        throw ioIssue
      }
      let args = try JSONEncoder().encode([exe.path, tag, base])
      companion =
        try Data("const [exe, tag, endpoint] = ".utf8) + args + Data(";\n".utf8)
        + Data(contentsOf: url)
    case .openclaw:
      if doc["models"] == nil { doc["models"] = ["mode": "merge"] }
      let auth = ["source": "exec", "provider": provider, "id": "client"]
      try set(
        &doc, fields[0],
        ["baseUrl": base, "api": "openai-completions", "apiKey": auth, "models": rows] as Object)
      try set(
        &doc, fields[1],
        [
          "source": "exec", "command": exe.path, "args": ["--tool-auth", "openclaw", tag],
          "jsonOnly": true, "passEnv": ["HOME", "OPENCLAW_STATE_DIR", "OPENCLAW_CONFIG_PATH"],
        ] as Object)
      var choice = try get(doc, fields[2]) as? Object ?? [:]
      choice["primary"] = model
      try set(&doc, fields[2], choice)
    case .pi:
      let cmd = "!\"\(exe.path)\" --tool-auth pi \(tag)"
      try set(
        &doc, fields[0],
        ["baseUrl": base, "api": "openai-completions", "apiKey": cmd, "models": rows] as Object)
      var prefs = try decodeJSON(before.companion)
      prefs["defaultModel"] = info.model
      prefs["defaultProvider"] = provider
      companion = try encodeJSON(prefs)
    default: throw invalidState
    }
    return try ToolFiles(config: encodeJSON(doc), companion: companion)
  }
  private func commit(_ before: ToolFiles, _ after: ToolFiles, old: Data?, new: Data?, switchingFrom: String? = nil) throws {
    var changes: [(Slot, Data?, Data?)] = [(.config, before.config, after.config)]
    if tool.paired { changes.append((.companion, before.companion, after.companion)) }
    changes.append((.profile, old, new))
    try store.commit(changes, switchingFrom: switchingFrom)
  }
  func update(_ newKey: String?, base: String, adding: Bool) async throws -> ResultInfo {
    let (old, files) = try store.locked { (try contents(store.file(.profile)), try readFiles()) }
    let prior = try old.map(decode)
    if adding && prior != nil { throw conflict }
    try check(files, prior)
    guard let key = newKey ?? prior?.key, let url = newKey == nil ? prior?.info.apiURL : base else {
      throw invalidState
    }
    let info = try await Self.verify(key, base: url, tool: tool)
    try Task.checkCancellation()
    guard let exe = Bundle.main.executableURL else { throw ioIssue }
    return try store.locked {
      guard try contents(store.file(.profile)) == old, try readFiles() == files else {
        throw conflict
      }
      return try apply(info, key: key, exe: exe)
    }
  }
  func apply(_ info: Summary, key: String, exe: URL) throws -> ResultInfo {
    let old = try contents(store.file(.profile))
    let prior = try old.map(decode)
    let before = try readFiles()
    try check(before, prior)
    var info = info
    let installed = try tool.preview
      ? projection(tool, &info, original: prior?.original ?? before, key: key)
      : tool == .hermes
      ? hermesFiles(prior?.original ?? before, info, key)
      : project(before, info, exe: exe)
    let pr = ToolProfile(
      key: key, info: info, original: prior?.original ?? before, installed: installed)
    try privateDir(store.home)
    if tool == .dsh { try privateDir(store.file(.config).deletingLastPathComponent()) }
    if tool == .opencode { try privateDir(store.file(.companion).deletingLastPathComponent()) }
    try commit(before, installed, old: old, new: Vault.seal(pr, tag: tag),
      switchingFrom: prior?.info.apiURL.flatMap { $0 != info.apiURL ? $0 : nil })
    return ResultInfo(info: info, changed: before != installed || prior?.key != key)
  }
  func restore() throws {
    try store.locked {
      guard let old = try contents(store.file(.profile)) else { throw invalidState }
      let prior = try decode(old)
      let files = try readFiles()
      try check(files, prior)
      if tool == .hermes || tool.preview {
        try commit(files, prior.original, old: old, new: nil)
        return
      }
      func undo(_ now: Data?, _ raw: Data?, _ paths: [String]) throws -> Data? {
        var doc = try decodeJSON(now)
        let original = try decodeJSON(raw)
        for path in paths { try set(&doc, path, get(original, path), original: original) }
        if tool == .openclaw, original["models"] == nil,
          doc["models"] as? [String: String] == ["mode": "merge"]
        {
          doc.removeValue(forKey: "models")
        }
        if NSDictionary(dictionary: doc).isEqual(to: original) { return raw }
        return try encodeJSON(doc)
      }
      let config = try undo(files.config, prior.original.config, fields)
      let companion =
        try tool == .pi
        ? undo(files.companion, prior.original.companion, ["defaultProvider", "defaultModel"])
        : prior.original.companion
      try commit(files, ToolFiles(config: config, companion: companion), old: old, new: nil)
    }
  }
}

// Regenerate from the original snapshot after verifying the installed files.
// The agent reads its own .env. Never put the credential in YAML or argv.
private func hermesFiles(_ original: ToolFiles, _ info: Summary, _ key: String) throws -> ToolFiles {
  let variable = "AISHUI_CPA_HERMES_API_KEY"
  guard let base = info.apiURL, !key.isEmpty,
    key.utf8.allSatisfy({ (33...126).contains($0) && ![34, 36, 39, 92, 96].contains($0) }),
    let yaml = String(data: original.config ?? Data(), encoding: .utf8), !yaml.utf8.contains(0),
    var env = String(data: original.companion ?? Data(), encoding: .utf8), !env.utf8.contains(0)
  else { throw unsupportedHermes }
  guard ProcessInfo.processInfo.environment[variable] == nil, !env.contains(variable),
    !yaml.contains(variable) else { throw conflict }
  let entry: Object = [
    "name": "CPA", "api": base, "key_env": variable, "transport": "chat_completions",
    "default_model": info.model, "discover_models": false, "models": info.visible,
  ]
  let doc = try JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys, .withoutEscapingSlashes])
  let model = try JSONEncoder().encode(info.model)
  guard let result = cpa_hermes_edit(yaml, String(decoding: model, as: UTF8.self),
                                      String(decoding: doc, as: UTF8.self)) else { throw unsupportedHermes }
  defer { cpa_hermes_free(result) }
  let nl = env.contains("\r\n") ? "\r\n" : "\n"
  if !env.isEmpty && env.utf8.last != 10 { env += nl }
  env += variable + "='" + key + "'" + nl
  return ToolFiles(config: Data(bytes: result, count: strlen(result)), companion: Data(env.utf8))
}

private func projection(_ tool: Extra, _ info: inout Summary, original: ToolFiles? = nil,
                        key: String? = nil, endpoints: Object = [:]) throws -> ToolFiles {
  var request: Object = ["tool": tool.rawValue, "ids": info.visible, "preferred": info.model,
                         "endpoints": endpoints]
  if let key, let original, let base = info.apiURL {
    request["api"] = base
    request["key"] = key
    for (name, bytes) in [("config", original.config), ("companion", original.companion)] {
      if let bytes {
        guard bytes.count <= 4 * 1024 * 1024, let text = String(data: bytes, encoding: .utf8)
        else { throw incompatibleFile }
        request[name] = text
      }
    }
  } else if key != nil { throw invalidState }
  let raw = try JSONSerialization.data(withJSONObject: request)
  var code: Int32 = 0
  guard let result = cpa_project(String(decoding: raw, as: UTF8.self), &code) else {
    if code == 2 { throw conflict }
    if code == 3 { throw Failure("没有匹配此工具协议的模型。") }
    throw Failure("工具配置格式不兼容，已保留原文件。")
  }
  defer { cpa_project_free(result) }
  let doc = try decodeJSON(Data(bytes: result, count: strlen(result)))
  guard let ids = doc["ids"] as? [String], let first = ids.first else { throw badCatalog }
  info.visible = ids
  info.model = first
  let files = ToolFiles(config: (doc["config"] as? String).map { Data($0.utf8) },
                        companion: (doc["companion"] as? String).map { Data($0.utf8) })
  if key != nil && (files.config == nil || (files.companion != nil) != tool.paired) { throw invalidState }
  return files
}
