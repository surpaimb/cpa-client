import AppKit

@main enum UpdateTests {
  @MainActor static func main() async throws {
    let base = URL(fileURLWithPath: CommandLine.arguments[1])
    let version = CommandLine.arguments[2]
    let fresh = base.appendingPathComponent("fresh")
    let generic = base.appendingPathComponent("generic")
    guard FirstLaunch.claim(in: fresh, channel: "wx", existing: false, installed: false) == nil,
          FirstLaunch.claim(in: fresh, channel: "wx", existing: false, installed: true) == "wx",
          FirstLaunch.claim(in: fresh, channel: "csdn", existing: false, installed: true) == nil,
          FirstLaunch.claim(in: generic, channel: nil, existing: false, installed: true) == nil,
          FirstLaunch.claim(in: generic, channel: "wx", existing: false, installed: true) == nil,
          FirstLaunch.claim(in: base.appendingPathComponent("old"), channel: "wx",
                            existing: true, installed: true) == nil else { throw ioIssue }
    print("First launch, repeated launch, non-installed app and upgrade exclusions passed")
    let data = try Data(contentsOf: URL(fileURLWithPath: "scripts/release/tests/signed-v0.2.4.json"))
    let release = try JSONDecoder().decode(Release.self, from: data)
    guard try release.authenticated(after: "0.2.3"),
          try !release.authenticated(after: "0.2.4"),
          try !release.authenticated(after: "0.2.10") else { throw ioIssue }
    let modified = Release(version: "9.9.9", windows: release.windows, macos: release.macos,
                           signature: release.signature)
    guard (try? modified.authenticated(after: "0.2.4")) == nil,
          (try? release.verify(Data("unexpected".utf8))) == nil else { throw ioIssue }
    print("Signed update, tampering and downgrade checks passed")
    let target = base.appendingPathComponent("Applications/CPA.app")
    let marker = target.appendingPathComponent("previous")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try Data().write(to: marker)
    let dmg = URL(fileURLWithPath: "build/CPA-\(version)-macos-universal.dmg")
    let temp = try Updates.replacementDirectory(for: target)
    defer { try? fm.removeItem(at: temp) }
    let stage = try Updates.stage(dmg, in: temp, version: version)
    try Updates.swap(stage, target)
    try Updates.swap(stage, target)
    guard fm.fileExists(atPath: marker.path) else { throw ioIssue }
    try Updates.swap(stage, target)
    try await Updates.relaunch(target)
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "ren.aishui.cpa.macos")
    guard let app = apps.first(where: {
      $0.bundleURL?.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path
    }), app.isFinishedLaunching, !app.isTerminated, app.terminate() else { throw ioIssue }
    for _ in 0..<50 {
      try await Task.sleep(nanoseconds: 200_000_000)
      if app.isTerminated { break }
    }
    guard app.isTerminated else { throw ioIssue }
    print("Bundle exchange, rollback and relaunch passed")
  }
}
