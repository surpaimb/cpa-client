import CryptoKit
import Darwin
import Foundation
import Security

struct Failure: LocalizedError {
  let message: String
  var retry = false
  init(_ text: String, retry: Bool = false) {
    message = text
    self.retry = retry
  }
  var errorDescription: String? { message }
}
func digest(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
let ioIssue = Failure("无法读写配置，请检查文件权限和磁盘空间。", retry: true)
let conflict = Failure("配置已被其他程序修改，已暂停覆盖。请先检查配置。")
let unsafePath = Failure("配置路径含链接或异常文件，已停止写入。")
let invalidState = Failure("无法解密本机记录，请使用原来的 Mac 账户和钥匙串。")
let fm = FileManager.default

enum Vault {
  #if CPA_KEYCHAIN_TEST
    static let service = "ren.aishui.cpa.qa." + UUID().uuidString
  #else
    static let service = "ren.aishui.cpa.macos.v1"
  #endif
  // The login keychain protects one random wrapping key, never the API key itself.
  static func key(create: Bool) throws -> SymmetricKey {
    #if CPA_TESTING
      return SymmetricKey(data: Data(repeating: 77, count: 32))
    #else
      let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: "Local configuration encryption",
        kSecAttrSynchronizable as String: false,
      ]
      var search = base
      search[kSecReturnData as String] = true
      search[kSecMatchLimit as String] = kSecMatchLimitOne
      var output: CFTypeRef?
      let rc = SecItemCopyMatching(search as CFDictionary, &output)
      if rc == errSecSuccess, let bytes = output as? Data, bytes.count == 32 {
        return SymmetricKey(data: bytes)
      }
      guard rc == errSecItemNotFound && create else { throw invalidState }
      let newKey = SymmetricKey(size: .bits256)
      var add = base
      add[kSecValueData as String] = newKey.withUnsafeBytes { Data($0) }
      add[kSecAttrLabel as String] = "CPA · 本机配置加密"
      switch SecItemAdd(add as CFDictionary, nil) {
      case errSecSuccess: return newKey
      case errSecDuplicateItem: return try key(create: false)
      default: throw Failure("无法访问登录钥匙串，未写入配置。")
      }
    #endif
  }
  static func seal<T: Encodable>(_ value: T, tag: String) throws -> Data {
    guard
      let data = try AES.GCM.seal(
        JSONEncoder().encode(value), using: key(create: true), authenticating: Data(tag.utf8)
      ).combined
    else { throw invalidState }
    return data
  }
  static func open<T: Decodable>(_ type: T.Type, _ data: Data, tag: String) throws -> T {
    do {
      let bytes = try AES.GCM.open(
        AES.GCM.SealedBox(combined: data), using: key(create: false), authenticating: Data(tag.utf8)
      )
      return try JSONDecoder().decode(type, from: bytes)
    } catch { throw invalidState }
  }
}
// Standard Foundation paths on macOS shorten /private/var and /private/tmp.
// Expand only the two known system aliases before O_NOFOLLOW_ANY.
func systemPath(_ url: URL) -> URL {
  let path = url.standardizedFileURL.path
  return (path.hasPrefix("/var/") || path.hasPrefix("/tmp/"))
    ? URL(fileURLWithPath: "/private" + path) : url.standardizedFileURL
}
func safeFile(_ fd: Int32) throws {
  var s = stat()
  guard fstat(fd, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG, s.st_nlink == 1, s.st_uid == geteuid(),
    s.st_size <= 64 * 1024 * 1024
  else { throw unsafePath }
}
func contents(_ path: URL) throws -> Data? {
  let fd = open(path.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
  if fd < 0 {
    if errno == ENOENT { return nil }
    throw errno == ELOOP ? unsafePath : ioIssue
  }
  let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
  defer { try? handle.close() }
  try safeFile(fd)
  let data = try handle.read(upToCount: 64 * 1024 * 1024 + 1) ?? Data()
  guard data.count <= 64 * 1024 * 1024 else { throw unsafePath }
  return data
}
func privateDir(_ path: URL) throws {
  try fm.createDirectory(
    at: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  let fd = open(path.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
  guard fd >= 0 else { throw unsafePath }
  defer { close(fd) }
  var s = stat()
  guard fstat(fd, &s) == 0, s.st_uid == geteuid(), (s.st_mode & 0o022) == 0 else {
    throw unsafePath
  }
}
func replace(_ path: URL, from old: Data?, to data: Data?) throws {
  guard try contents(path) == old else { throw conflict }
  guard old != data else { return }
  guard let data else {
    guard unlink(path.path) == 0 else { throw ioIssue }
    return
  }
  let tmp = path.deletingLastPathComponent().appendingPathComponent(".cpa-\(UUID().uuidString)")
  let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o600)
  guard fd >= 0 else { throw ioIssue }
  let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
  defer {
    try? h.close()
    _ = unlink(tmp.path)
  }
  try h.write(contentsOf: data)
  try h.synchronize()
  guard try contents(path) == old else { throw conflict }
  let rc =
    old == nil ? renamex_np(tmp.path, path.path, UInt32(RENAME_EXCL)) : rename(tmp.path, path.path)
  guard rc == 0, try contents(path) == data else { throw ioIssue }
}

enum Slot: String, Codable { case config, models, profile, companion, gateways }
struct Undo: Codable {
  let slot: Slot
  let original: Data?
  let newHash: String?
}
struct Store {
  let home: URL
  let folder: URL
  let id: String
  static var root: URL {
    #if CPA_TESTING
      if let dir = ProcessInfo.processInfo.environment["CPA_TEST_ROOT"] {
        return URL(fileURLWithPath: dir)
      }
    #endif
    return fm.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/AishuiCPA/profiles")
  }
  init(home: URL? = nil, base: URL = Store.root, claude: Bool = false, tool: String? = nil) throws {
    let raw = ProcessInfo.processInfo.environment[claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME"] ?? ""
    guard home != nil || raw.isEmpty || raw.hasPrefix("/") else { throw unsafePath }
    self.home = systemPath(
      home
        ?? (raw.isEmpty
          ? fm.homeDirectoryForCurrentUser.appendingPathComponent(claude ? ".claude" : ".codex")
          : URL(fileURLWithPath: raw)))
    id = (tool.map { $0 + "-" } ?? (claude ? "claude-" : "")) + digest(Data(self.home.path.utf8))
    folder = systemPath(base).appendingPathComponent(id)
  }
  func file(_ slot: Slot) -> URL {
    switch slot {
    case .config:
      let names = ["claude":"settings.json", "opencode":"opencode.json", "openclaw":"openclaw.json", "pi":"models.json", "hermes":"config.yaml",
        "desktop": "7beb9ff6-2b65-4cf1-93ed-b72a6289b133.json",
        "gemini": "settings.json",
        "grok": "config.toml",
        "mcode": "config.yaml",
        "kimi": "config.toml",
        "dsh": "profiles/desktop/cordis.patch.yml",
        "agy": "config.json",
        "omp": "models.yml",
        "copilot": "providers.json",
        "workbuddy": "models.json",
        "codebuddy": "models.json",
        "zcode": "provider_config.json",
        "qoder": "settings.json",
        "stepcode": "models.json",
      ]
      let key = String(id.prefix(while: { $0 != "-" }))
      return home.appendingPathComponent(names[key] ?? "config.toml")
    case .companion:
      if id.hasPrefix("desktop-") { return home.appendingPathComponent("_meta.json") }
      if id.hasPrefix("dsh-") { return home.appendingPathComponent(".credentials.yaml") }
      if id.hasPrefix("hermes-") || id.hasPrefix("gemini-") { return home.appendingPathComponent(".env") }
      return home.appendingPathComponent(id.hasPrefix("opencode-") ? "plugins/aishui-cpa.js" : "settings.json")
    case .models: return folder.appendingPathComponent("models.json")
    case .gateways: return folder.appendingPathComponent("gateways.aes")
    case .profile: return folder.appendingPathComponent("profile.aes")
    }
  }
  var journal: URL { folder.appendingPathComponent("rollback.aes") }
  func locked<T>(_ body: () throws -> T) throws -> T {
    try privateDir(folder)
    let fd = open(
      folder.appendingPathComponent("sync.lock").path,
      O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK, 0o600)
    guard fd >= 0 else { throw ioIssue }
    defer { close(fd) }
    try safeFile(fd)
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw Failure("正在配置，请稍后重试。", retry: true) }
    try recover()
    return try body()
  }
  func recover() throws {
    guard let data = try contents(journal) else { return }
    let rows = try Vault.open([Undo].self, data, tag: "rollback:" + id)
    for row in rows.reversed() {
      let url = file(row.slot)
      let now = try contents(url)
      if now == row.original { continue }
      guard now.map(digest) == row.newHash else { throw conflict }
      try replace(url, from: now, to: row.original)
    }
    try replace(journal, from: data, to: nil)
  }
  // A gateway switch is an additional undo level, independent of first-use backups.
  // Persist it in the same transaction as the tool files and encrypted profile.
  struct Gateway: Codable {
    let address: String
    let snapshot: [Undo]
  }
  func history(_ data: Data?) throws -> [Gateway] {
    try data.map { try Vault.open([Gateway].self, $0, tag: "gateways:" + id) } ?? []
  }
  func priorAddresses() throws -> [String] {
    try history(contents(file(.gateways))).map(\.address)
  }
  func savedGateway(_ address: String) throws -> Data? {
    try locked {
      guard try contents(file(.profile)) != nil else { return nil }
      let prior = try history(contents(file(.gateways))).last { $0.address == address }
      return prior?.snapshot.first { $0.slot == .profile }?.original
    }
  }
  typealias Change = (Slot, Data?, Data?)
  func commit(_ changes: [Change], switchingFrom source: String? = nil) throws {
    guard let profile = changes.first(where: { $0.0 == .profile }),
      changes.contains(where: { $0.0 == .config })
    else { return try writeChanges(changes) }
    let old = try contents(file(.gateways))
    guard old != nil || source != nil else { return try writeChanges(changes) }
    var stack = try history(old)
    guard profile.1 != nil else { throw conflict }
    var writes = changes
    if let source {
      guard stack.count < 12 else { throw Failure("请先恢复一次服务商配置，再切换。") }
      stack.append(Gateway(address: source, snapshot: changes.map {
        Undo(slot: $0.0, original: $0.1, newHash: $0.2.map(digest))
      }))
    } else if let top = stack.last {
      // Never overwrite even an unrelated edit made since switching providers.
      let restoring = profile.2 == nil
      var updated: [Undo] = []
      for (slot, before, after) in changes {
        guard let saved = top.snapshot.first(where: { $0.slot == slot }) else { throw conflict }
        if slot != .profile && saved.newHash != before.map(digest) {
          if restoring { throw conflict }
          updated.append(saved)
        } else {
          updated.append(Undo(slot: slot, original: saved.original, newHash: after.map(digest)))
        }
      }
      if restoring {
        stack.removeLast()
        writes = changes.map { slot, before, _ in
          (slot, before, top.snapshot.first { $0.slot == slot }?.original)
        }
      } else {
        if !changes.contains(where: { $0.0 != .profile && $0.1 != $0.2 }) {
          return try writeChanges(changes)
        }
        stack[stack.count - 1] = Gateway(address: top.address, snapshot: updated)
      }
    }
    let next = stack.isEmpty ? nil : try Vault.seal(stack, tag: "gateways:" + id)
    guard (next?.count ?? 0) <= 24 * 1024 * 1024 else { throw ioIssue }
    writes.append((.gateways, old, next))
    try writeChanges(writes)
  }
  private func writeChanges(_ changes: [Change]) throws {
    let writes = changes.filter { $0.1 != $0.2 }
    if writes.isEmpty { return }
    for (slot, old, _) in changes { guard try contents(file(slot)) == old else { throw conflict } }
    let rollback = try Vault.seal(
      writes.map { Undo(slot: $0.0, original: $0.1, newHash: $0.2.map(digest)) },
      tag: "rollback:" + id)
    guard rollback.count <= 64 * 1024 * 1024 else { throw ioIssue }
    try replace(journal, from: nil, to: rollback)
    do {
      for (slot, old, new) in writes { try replace(file(slot), from: old, to: new) }
      try replace(journal, from: rollback, to: nil)
    } catch {
      try recover()
      throw error
    }
  }
}
