import Darwin
import Foundation

let baseURL = "https://cpa.aishui.ren/v1"
let etherGateURL = "https://ethergate.cn/v1"
func endpoint(_ input: String) throws -> String {
  let invalid = Failure("请填写 HTTPS 接口地址，不含账号、参数或片段。HTTP 仅限本机。")
  var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
  while text.hasSuffix("/") { text.removeLast() }
  guard text.utf8.count <= 1024, text.hasPrefix("https://") || text.hasPrefix("http://"),
        text.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
          || (48...57).contains($0) || ":/[]-._~".utf8.contains($0) }),
        !text.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
        var url = URLComponents(string: text), let host = url.host?.lowercased(), !host.isEmpty,
        url.scheme == "https" || ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host),
        (1...65535).contains(url.port ?? 443), url.url != nil else { throw invalid }
  if !host.contains(":") { url.host = host }
  if url.path.isEmpty { url.path = "/v1" }
  guard let normalized = url.url?.absoluteString else { throw invalid }
  return normalized
}

let preferred = "gpt-6.3-astra"
typealias Object = [String: Any]
let badCatalog = Failure("模型目录无效，已保留原配置。")
let unavailable = Failure("暂时无法连接 CPA，请检查网络。", retry: true)
let incompatible = Failure("本机 Codex 无法加载模型目录，请更新 Codex。")

enum Engine {
  // PATH entries are presence hints only. Never run an arbitrary CLI to detect it.
  static func hasCLI(in path: String, name: String = "codex") -> Bool {
    path.split(separator: ":").contains { entry in
      guard entry.hasPrefix("/") else { return false }
      let file = String(entry) + "/" + name
      var directory: ObjCBool = false
      return fm.fileExists(atPath: file, isDirectory: &directory) && !directory.boolValue
        && fm.isExecutableFile(atPath: file)
    }
  }
  static var installed: Bool {
    binary != nil || hasCLI(in: ProcessInfo.processInfo.environment["PATH"] ?? "")
  }
  static var binary: URL? {
    let paths = [
      "ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
      "Codex.app/Contents/Resources/codex",
      "Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
    ]
    for dir in ["/Applications", fm.homeDirectoryForCurrentUser.path + "/Applications"] {
      for p in paths where fm.isExecutableFile(atPath: dir + "/" + p) {
        return URL(fileURLWithPath: dir + "/" + p)
      }
    }
    for p in ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
    where fm.isExecutableFile(atPath: p) { return URL(fileURLWithPath: p) }
    return nil
  }
  // No inherited credentials, projects, cache or live settings during probes.
  static func run(_ exe: URL, catalog: Data? = nil, bundled: Bool = false) throws -> (Int32, String) {
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    if let catalog {
      let url = dir.appendingPathComponent("models.json")
      try catalog.write(to: url)
      let cfg = """
        model_catalog_json = \(try quoted(url.path))
        model_provider = "cpa_aishui"
        [model_providers.cpa_aishui]
        name = "CPA"
        wire_api = "responses"
        base_url = "http://127.0.0.1:1/v1"
        """
      try Data(cfg.utf8).write(to: dir.appendingPathComponent("config.toml"))
    }
    let temp = dir.appendingPathComponent("result")
    try Data().write(to: temp)
    let output = try FileHandle(forUpdating: temp)
    defer { try? output.close() }
    let process = Process()
    process.executableURL = exe
    process.arguments = bundled ? ["debug", "models", "--bundled"]
      : catalog == nil ? ["--version"] : ["debug", "models"]
    process.currentDirectoryURL = dir
    process.environment = [
      "HOME": dir.path, "CODEX_HOME": dir.path, "TMPDIR": dir.path,
      "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
    ]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = catalog == nil ? output : FileHandle.nullDevice
    process.standardError = catalog == nil ? FileHandle.nullDevice : output
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    try process.run()
    if done.wait(timeout: .now() + 20) == .timedOut {
      if process.isRunning { process.terminate() }
      if done.wait(timeout: .now() + 1) == .timedOut && process.isRunning {
        _ = kill(process.processIdentifier, SIGKILL)
      }
      throw Failure("Codex 兼容性检查超时。", retry: true)
    }
    try output.seek(toOffset: 0)
    return (
      process.terminationStatus,
      String(decoding: try output.read(upToCount: bundled ? 16 * 1024 * 1024 : 16384) ?? Data(), as: UTF8.self)
    )
  }
  static func bundledCatalog() throws -> Object {
    guard let exe = binary else {
      throw Failure("此网关未提供专用目录，请先安装新版 Codex 再配置。")
    }
    let (status, output) = try run(exe, bundled: true)
    guard status == 0, let doc = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? Object
    else { throw incompatible }
    return doc
  }
  static func version() -> String {
    guard let exe = binary, let result = try? run(exe), result.0 == 0 else { return "" }
    let parts = result.1.split(whereSeparator: { $0.isWhitespace })
    guard parts.count == 2, parts[0] == "codex-cli", parts[1].count < 64,
      parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-+".contains($0)) })
    else { return "" }
    return String(parts[1])
  }
}

// A generic list is not a Codex manifest. Only a unique, explicit per-model
// endpoint declaration can opt into the local, bundled compatibility path.
func declaredModels(_ rows: [Object], endpoint: String) -> Set<String> {
  var seen = Set<String>()
  var result = Set<String>()
  for row in rows {
    guard let id = row["id"] as? String else { continue }
    guard seen.insert(id).inserted else { result.remove(id); continue }
    if let types = row["supported_endpoint_types"] as? [String], types.contains(endpoint) {
      result.insert(id)
    }
  }
  return result
}

struct Catalog {
  var models: [Object]
  var visible: [String]
  var best: String { visible.contains(preferred) ? preferred : visible[0] }
  var data: Data {
    get throws {
      try JSONSerialization.data(
        withJSONObject: ["models": models], options: [.sortedKeys, .withoutEscapingSlashes])
    }
  }
  init(_ response: Object, allowed: Set<String>) throws {
    guard let rows = response["models"] as? [Object], (1...4096).contains(rows.count) else {
      throw badCatalog
    }
    var ids = Set<String>()
    models = []
    visible = []
    for item in rows {
      guard let id = item["slug"] as? String, !id.isEmpty, id.count <= 200,
        id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._:/@+()".contains($0)) })
      else { throw badCatalog }
      if !allowed.contains(id) { continue }
      guard ids.insert(id).inserted, item["display_name"] is String,
        let visibility = item["visibility"] as? String,
        let supported = item["supported_in_api"] as? Bool, item["priority"] is NSNumber,
        item["base_instructions"] is String, item["supported_reasoning_levels"] is [Any]
      else { throw badCatalog }
      models.append(item)
      if supported && visibility == "list" { visible.append(id) }
    }
    if visible.isEmpty { throw Failure("当前 Key 暂无可用 Codex 模型。") }
  }
  mutating func check(_ probe: (Data) throws -> (Int32, String)) throws {
    let (status, detail) = try probe(data)
    if status == 0 { return }
    guard detail.contains("model_catalog_json"), detail.contains("unknown variant `audio`"),
      detail.contains("expected `text` or `image`")
    else { throw incompatible }
    var adjusted = self
    for i in models.indices {
      if let list = models[i]["input_modalities"] as? [String], list.contains("audio") {
        let filtered = list.filter { $0 != "audio" }
        guard !filtered.isEmpty else { throw incompatible }
        adjusted.models[i]["input_modalities"] = filtered
      }
    }
    guard try adjusted.data != data, try probe(adjusted.data).0 == 0 else { throw incompatible }
    self = adjusted
  }
}
final class Network: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
  enum ProbeError: Error { case unsupported, missingRoute }
  static func request(_ url: URL, key: String?, countFor model: String? = nil) async throws -> Object {
    if let key {
      guard (1...2048).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) })
      else { throw Failure("请检查 API Key 格式。") }
    } else if model != nil || !url.path.hasSuffix("/api/pricing") { throw badCatalog }
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 20
    config.timeoutIntervalForResource = 30
    let session = URLSession(configuration: config, delegate: Network(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var r = URLRequest(url: url)
    if let model {
      r.httpMethod = "POST"
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
      r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
      r.setValue(key, forHTTPHeaderField: "x-api-key")
      r.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": model, "messages": [["role": "user", "content": "ok"]]
      ])
    } else if let key {
      r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    }
    do {
      let (data, response) = try await session.data(for: r)
      switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
      case 200: break
      case 401: throw Failure("Key 无效或已停用。")
      case 403: throw Failure("当前 Key 无访问权限。")
      case 429: throw Failure("请求过于频繁，请稍后再试。")
      case 404, 405: throw ProbeError.missingRoute
      case 400, 422: throw ProbeError.unsupported
      default: throw unavailable
      }
      guard data.count <= 16 * 1024 * 1024,
        let object = try? JSONSerialization.jsonObject(with: data) as? Object
      else { throw badCatalog }
      return object
    } catch let e as Failure { throw e }
    catch let e as ProbeError where model != nil { throw e }
    catch { throw unavailable }
  }
  static func modelList(_ url: URL, key: String) async throws -> Object {
    let list = try await request(url, key: key)
    // New API builds endpoint metadata lazily. The public request is same-origin,
    // uncredentialed and attempted just once, only for that empty response shape.
    guard list["success"] as? Bool == true, list["object"] as? String == "list",
      list["error"] == nil, list["models"] == nil, let rows = list["data"] as? [Object],
      (1...4096).contains(rows.count), rows.allSatisfy({
        ($0["supported_endpoint_types"] as? [String])?.isEmpty == true
      }), url.path.hasSuffix("/v1/models"),
      let pricing = URL(string: String(url.absoluteString.dropLast("/v1/models".count)) + "/api/pricing")
    else { return list }
    guard (try? await request(pricing, key: nil))?["success"] as? Bool == true else { return list }
    try Task.checkCancellation()
    return try await request(url, key: key)
  }
  static func catalogQuery(base: String, version: String) -> URLQueryItem {
    // EtherGate selects its Codex schema only when client_version is nonempty.
    if !version.isEmpty || base == etherGateURL {
      return URLQueryItem(name: "client_version", value: version.isEmpty ? "0.0.0" : version)
    }
    return URLQueryItem(name: "format", value: "codex")
  }
  static func fetch(_ key: String, base: String, checkEngine: Bool) async throws -> Catalog {
    let address = try endpoint(base)
    guard var source = URLComponents(string: address + "/models"),
      let requestURL = source.url else { throw badCatalog }
    let plain = try await modelList(requestURL, key: key)
    guard let rows = plain["data"] as? [Object] else { throw badCatalog }
    let ids = Set(rows.compactMap { $0["id"] as? String })
    guard !ids.isEmpty else { throw Failure("当前 Key 暂无可用模型。") }
    source.queryItems = [catalogQuery(base: address, version: Engine.version())]
    let response = try await request(source.url!, key: key)
    var catalog: Catalog
    if response.keys.contains("models") {
      // Never replace a malformed, empty or restricted provider manifest.
      catalog = try Catalog(response, allowed: ids)
    } else {
      guard plain["error"] == nil, response["error"] == nil,
        plain["success"] as? Bool != false, response["success"] as? Bool != false,
        let repeated = response["data"] as? [Object],
        rows.count <= 4096, repeated.count <= 4096 else { throw badCatalog }
      let permitted = declaredModels(rows, endpoint: "openai-response")
        .intersection(declaredModels(repeated, endpoint: "openai-response"))
      guard !permitted.isEmpty else { throw badCatalog }
      catalog = try Catalog(Engine.bundledCatalog(), allowed: permitted)
    }
    if checkEngine, let exe = Engine.binary {
      try catalog.check { try Engine.run(exe, catalog: $0) }
    }
    return catalog
  }
}
