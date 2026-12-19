import Darwin
import Foundation

func quoted(_ s: String) throws -> String {
  String(decoding: try JSONEncoder().encode(s), as: UTF8.self).replacingOccurrences(
    of: "\\/", with: "/")
}
// Commands written before API editing was supported are scoped to the default.
func audience(_ base: String) -> String? {
  base == baseURL ? nil : digest(Data(base.utf8))
}
struct Summary: Codable {
  var model: String
  var visible: [String]
  var total: Int
  var updated: Date
  var pending: Bool
  var apiURL: String? // older encrypted records implicitly use the default gateway
  init(claude model: String, total: Int, base: String) {
    self.model = model
    self.total = total
    visible = [model]
    updated = Date()
    pending = false
    apiURL = base
  }
  init(_ catalog: Catalog) {
    model = catalog.best
    visible = catalog.visible
    total = catalog.models.count
    updated = Date()
    pending = false
  }
}
struct Profile: Codable {
  var original: Data?
  var installedHash: String
  var block: String
  var key: String
  var info: Summary
  var missing: [String]
}
struct ResultInfo {
  let info: Summary
  let changed: Bool
}
private func configText(_ d: Data?) throws -> String {
  guard let d else { return "" }
  guard !d.contains(0), let s = String(data: d, encoding: .utf8) else {
    throw Failure("请检查 config.toml 的 UTF-8 编码。")
  }
  return s.hasPrefix("\u{feff}") ? String(s.dropFirst()) : s
}
extension Store {
  func decode(_ data: Data) throws -> Profile {
    try Vault.open(Profile.self, data, tag: "state:" + id)
  }
  func codexKey(for base: String) throws -> String {
    try locked {
      guard let data = try contents(file(.profile)) else { throw invalidState }
      let pr = try decode(data)
      guard (pr.info.apiURL ?? baseURL) == base else { throw Failure("请重新输入此地址的 Key。") }
      return pr.key
    }
  }
  func block(_ exe: URL, base: String) throws -> String {
    let command = exe.path
    let suffix = audience(base).map { ", \"\($0)\"" } ?? ""
    guard !command.hasPrefix("/Volumes/"), !command.contains("/AppTranslocation/") else {
      throw Failure("请先将 CPA 拖到「应用程序」文件夹，从那里打开后再配置。")
    }
    return """

      # CPA · Aishui
      [model_providers.cpa_aishui]
      name = "CPA"
      base_url = \(try quoted(base))
      wire_api = "responses"
      requires_openai_auth = false
      supports_websockets = false

      [model_providers.cpa_aishui.auth]
      command = \(try quoted(command))
      args = ["--codex-auth", "\(id)"\(suffix)]

      """
  }
  func edited(_ current: Data?, _ previous: Profile?, next: String, model: String) throws -> Data {
    var status: Int32 = 0
    guard
      let p = try cpa_edit(
        configText(current), previous?.block ?? "", next, configText(previous?.original), model,
        file(.models).path, &status)
    else {
      if status == 1 { throw Failure("无法解析现有 config.toml，未修改配置。") }
      throw conflict
    }
    defer { free(p) }
    let prefix =
      current?.starts(with: [0xef, 0xbb, 0xbf]) == true ? Data([0xef, 0xbb, 0xbf]) : Data()
    return prefix + Data(bytes: p, count: strlen(p))
  }
  func status() throws -> (Summary?, Bool) {
    if try contents(file(.profile)) == nil && contents(journal) == nil { return (nil, false) }
    return try locked {
      guard let data = try contents(file(.profile)) else { return (nil, false) }
      let pr = try decode(data)
      do {
        _ = try edited(contents(file(.config)), pr, next: pr.block, model: pr.info.model)
        return (pr.info, false)
      } catch { return (pr.info, true) }
    }
  }
  func update(_ newKey: String?, base: String, adding: Bool = false) async throws -> ResultInfo {
    let snapshot = try locked { try contents(file(.profile)) }
    if adding && snapshot != nil { throw conflict }
    let key: String
    let address: String
    if let newKey {
      key = newKey
      address = try endpoint(base)
    } else if let snapshot {
      let profile = try decode(snapshot)
      key = profile.key
      address = profile.info.apiURL ?? baseURL
    } else {
      throw Failure("请先完成一键配置。")
    }
    let catalog = try await Network.fetch(key, base: address, checkEngine: true)
    try Task.checkCancellation()
    guard let exe = Bundle.main.executableURL else { throw ioIssue }
    return try locked {
      guard try contents(file(.profile)) == snapshot else { throw conflict }
      return try apply(catalog, key: newKey, exe: exe, base: address)
    }
  }
  func apply(_ catalog: Catalog, key: String?, exe: URL, base: String = baseURL) throws -> ResultInfo {
    let old = try contents(file(.profile))
    let oldModels = try contents(file(.models))
    let config = try contents(file(.config))
    let previous = try old.map(decode)
    if previous == nil && (key == nil || oldModels != nil) { throw conflict }
    let address = try endpoint(key == nil ? (previous?.info.apiURL ?? baseURL) : base)
    // Catalog refresh must keep the helper path chosen during explicit setup.
    let section: String
    if key == nil, let previous { section = previous.block }
    else { section = try block(exe, base: address) }
    var state =
      previous
      ?? Profile(
        original: config, installedHash: "", block: section, key: "", info: Summary(catalog),
        missing: [])
    var summary = Summary(catalog)
    summary.apiURL = address
    if let key {
      state.key = key
    } else {
      guard let p = try cpa_current_model(configText(config)) else { throw conflict }
      defer { free(p) }
      let current = String(cString: p)
      guard !current.isEmpty else { throw conflict }
      let missing = state.info.visible.filter { !catalog.visible.contains($0) }
      if !missing.isEmpty && missing != state.missing {
        _ = try edited(config, previous, next: state.block, model: current)
        state.missing = missing
        state.info.pending = true
        try commit([(.profile, old, try Vault.seal(state, tag: "state:" + id))])
        return ResultInfo(info: state.info, changed: false)
      }
      if catalog.visible.contains(current) {
        summary.model = current
      } else if current != state.info.model {
        throw Failure("所选模型暂不可用，已保留现有配置。")
      }
    }
    let newConfig = try edited(config, previous, next: section, model: summary.model)
    if previous == nil || config.map(digest) == state.installedHash {
      state.installedHash = digest(newConfig)
    }
    state.info = summary
    state.block = section
    state.missing = []
    let data = try Vault.seal(state, tag: "state:" + id)
    let models = try catalog.data
    try privateDir(home)
    try commit([(.models, oldModels, models), (.profile, old, data), (.config, config, newConfig)],
      switchingFrom: previous.map { $0.info.apiURL ?? baseURL }.flatMap { $0 != address ? $0 : nil })
    return ResultInfo(
      info: summary, changed: newConfig != config || models != oldModels || key != nil)
  }
  func restore() throws {
    try locked {
      guard let data = try contents(file(.profile)), let cfg = try contents(file(.config)) else {
        throw conflict
      }
      let state = try decode(data)
      let restored: Data?
      if digest(cfg) == state.installedHash {
        restored = state.original
      } else {
        restored = try edited(cfg, state, next: "", model: "")
      }
      try commit([
        (.config, cfg, restored), (.models, try contents(file(.models)), nil),
        (.profile, data, nil),
      ])
    }
  }
  static func provide(_ id: String, expected: String?) throws {
    var st = stat()
    guard fstat(STDOUT_FILENO, &st) == 0, [S_IFIFO, S_IFSOCK].contains(st.st_mode & S_IFMT),
      id.utf8.count == 64, id.allSatisfy({ $0.isASCII && $0.isHexDigit }),
      let data = try contents(root.appendingPathComponent(id).appendingPathComponent("profile.aes"))
    else { throw invalidState }
    let state = try Vault.open(Profile.self, data, tag: "state:" + id)
    guard audience(state.info.apiURL ?? baseURL) == expected else { throw invalidState }
    try FileHandle.standardOutput.write(contentsOf: Data(state.key.utf8))
  }
}
