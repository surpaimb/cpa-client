import Foundation
import Darwin

// One local claim shared by all versions and channels. Never create a client identifier.
enum FirstLaunch {
  static let channels = ["csdn", "wx", "xhs", "jj", "zh", "bili", "dy", "check"]

  static func claim(in folder: URL, channel: String?, existing: Bool, installed: Bool) -> String? {
    guard installed else { return nil }
    // Creating a directory is exclusive even for two simultaneously starting copies.
    do { try privateDir(folder.deletingLastPathComponent()) } catch { return nil }
    guard mkdir(folder.path, 0o700) == 0, !existing, let channel,
          channels.contains(channel) else { return nil }
    return channel
  }

  static func prepare() -> String? {
    let fm = FileManager.default
    let app = Bundle.main.bundleURL.standardizedFileURL
    let home = fm.homeDirectoryForCurrentUser
    let testing = ProcessInfo.processInfo.environment["CPA_SMOKE"] == "1"
    let installed = [URL(fileURLWithPath: "/Applications/CPA.app"), home.appendingPathComponent("Applications/CPA.app")]
      .contains { $0.standardizedFileURL.path == app.path }
    guard installed, !testing else { return nil }
    let data = home.appendingPathComponent("Library/Application Support/AishuiCPA")
    // Pre-0.2.10 users may not yet have a claim.
    let existing = fm.fileExists(atPath: data.path) ||
      fm.fileExists(atPath: home.appendingPathComponent("Library/Preferences/ren.aishui.cpa.macos.plist").path)
    return claim(in: data.appendingPathComponent("first-open"), channel:
      Bundle.main.object(forInfoDictionaryKey: "CPACampaign") as? String,
      existing: existing, installed: true)
  }

  static func report(_ code: String) async {
    let version = Updates.current
    guard channels.contains(code), (try? Release.number(version)) != nil,
          let url = URL(string: "https://cpa.aishui.ren/metrics/first/v1/macos/\(version)/\(code)")
    else { return }
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 6
    let session = URLSession(configuration: config, delegate: Network(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("CPA-First/1", forHTTPHeaderField: "User-Agent")
    request.setValue("0", forHTTPHeaderField: "Content-Length")
    _ = try? await session.bytes(for: request)
  }
}
