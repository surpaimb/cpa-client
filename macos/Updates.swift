import AppKit
import CryptoKit
import Darwin
import Foundation

private let badUpdate = Failure("更新签名或安装包校验失败，已保留当前版本。")
private let updateUnavailable = Failure("更新服务暂时不可用，请稍后重试。")
private let installFailure = Failure("无法替换应用，请从 cpa.aishui.ren 下载新版。")

struct Release: Decodable {
  let version, windows, macos, signature: String
  static let publicKey = "945938fddf84d0ae4f087e4c33f0a821a109cd504640e352f64a34186389836c"
  static func number(_ text: String) throws -> [UInt16] {
    let fields = text.components(separatedBy: ".")
    guard fields.count == 3 else { throw badUpdate }
    return try fields.map {
      guard let n = UInt16($0), String(n) == $0 else { throw badUpdate }
      return n
    }
  }
  static func bytes(_ s: String, count: Int) throws -> Data {
    guard s.utf8.count == count * 2 else { throw badUpdate }
    var out = Data()
    var input = s[...]
    while !input.isEmpty {
      guard let byte = UInt8(input.prefix(2), radix: 16) else { throw badUpdate }
      out.append(byte)
      input = input.dropFirst(2)
    }
    guard out.count == count else { throw badUpdate }
    return out
  }
  func authenticated(after current: String) throws -> Bool {
    let pub = try Curve25519.Signing.PublicKey(rawRepresentation: Self.bytes(Self.publicKey, count: 32))
    let body = Data("CPA Client update v1\n\(version)\n\(windows)\n\(macos)\n".utf8)
    guard try pub.isValidSignature(Self.bytes(signature, count: 64), for: body),
          windows.utf8.count == 64, macos.utf8.count == 64 else { throw badUpdate }
    return try Self.number(current).lexicographicallyPrecedes(Self.number(version))
  }
  func verify(_ data: Data) throws {
    guard digest(data) == macos else { throw badUpdate }
  }
}

enum Updates {
  static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  // Keep both requests separate from the configurable API. Never follow a redirect.
  private static func fetch(_ file: String, limit: Int) async throws -> Data {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForRequest = 20
    config.timeoutIntervalForResource = 180
    let session = URLSession(configuration: config, delegate: Network(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    guard let url = URL(string: "https://cpa.aishui.ren/downloads/" + file) else { throw badUpdate }
    do {
      let (stream, response) = try await session.bytes(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200,
            response.expectedContentLength <= limit else { throw updateUnavailable }
      var data = Data()
      for try await byte in stream {
        guard data.count < limit else { throw badUpdate }
        data.append(byte)
      }
      return data
    } catch let failure as Failure { throw failure } catch { throw updateUnavailable }
  }
  static func available() async throws -> Release? {
    let data = try await fetch("update.json", limit: 4096)
    guard let release = try? JSONDecoder().decode(Release.self, from: data) else { throw badUpdate }
    return try release.authenticated(after: current) ? release : nil
  }
  private static func run(_ tool: String, _ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = arguments
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw installFailure }
  }
  static func stage(_ image: URL, in folder: URL, version: String) throws -> URL {
    let mount = folder.appendingPathComponent("image")
    try privateDir(mount)
    try run("/usr/bin/hdiutil", [
      "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path,
    ])
    defer { try? run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path]) }
    let app = folder.appendingPathComponent("CPA.app")
    try run("/usr/bin/ditto", [mount.appendingPathComponent("CPA.app").path, app.path])
    let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any],
          info["CFBundleIdentifier"] as? String == "ren.aishui.cpa.macos",
          info["CFBundleShortVersionString"] as? String == version,
          info["CFBundleExecutable"] as? String == "CPA" else { throw badUpdate }
    try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "--all-architectures", app.path])
    return app
  }
  static func swap(_ src: URL, _ dst: URL) throws {
    guard renamex_np(src.path, dst.path, UInt32(RENAME_SWAP)) == 0 else { throw installFailure }
  }

  static func replacementDirectory(for target: URL) throws -> URL {
    // Foundation can return /var/folders/... via Apple's /var symlink. Keep
    // O_NOFOLLOW_ANY for the staging tree and expand only known system aliases.
    let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                            appropriateFor: target, create: true)
    return systemPath(folder)
  }
  static func install(_ release: Release) async throws {
    guard try release.authenticated(after: current) else { throw badUpdate }
    let target = Bundle.main.bundleURL
    guard target.pathExtension == "app", !target.path.hasPrefix("/Volumes/"),
          !target.path.contains("/AppTranslocation/"),
          fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
      throw Failure("请把 CPA 放到可写的「应用程序」文件夹后再更新。")
    }
    let data = try await fetch("CPA-\(release.version)-macos-universal.dmg", limit: 64 * 1024 * 1024)
    try release.verify(data)
    let temp = try replacementDirectory(for: target)
    var removeTemp = true
    defer { if removeTemp { try? fm.removeItem(at: temp) } }
    let image = temp.appendingPathComponent("update.dmg")
    try data.write(to: image, options: .withoutOverwriting)
    let candidate = try stage(image, in: temp, version: release.version)
    try swap(candidate, target)
    // The old bundle stays at candidate until its replacement starts.
    removeTemp = false
    do {
      try await relaunch(target)
      removeTemp = true
    } catch {
      try swap(candidate, target)
      removeTemp = true
      throw installFailure
    }
  }
  @MainActor static func relaunch(_ target: URL) async throws {
    let options = NSWorkspace.OpenConfiguration()
    options.createsNewApplicationInstance = true
    let env = ProcessInfo.processInfo.environment
    options.environment = env.filter { ["CODEX_HOME", "CLAUDE_CONFIG_DIR", "CPA_SMOKE"].contains($0.key) }
    let app = try await NSWorkspace.shared.openApplication(at: target, configuration: options)
    guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { throw installFailure }
    for _ in 0..<120 {
      try await Task.sleep(nanoseconds: 250_000_000)
      if app.isTerminated { throw installFailure }
      if app.isFinishedLaunching { return }
    }
    _ = app.terminate()
    throw installFailure
  }
}
