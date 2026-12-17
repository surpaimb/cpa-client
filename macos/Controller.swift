import SwiftUI

@MainActor final class Controller: ObservableObject {
  @Published var input = "" { didSet { if oldValue != input { validate() } } }
  @Published var selected = false
  @Published var address = baseURL
  @Published var settings = false
  @Published var updateNote = ""
  @Published var offered: String?
  @Published var checkingUpdate = false
  @Published var installing = false
  @Published var automatic = !UserDefaults.standard.bool(forKey: "disableAutomaticUpdates") {
    didSet { UserDefaults.standard.set(!automatic, forKey: "disableAutomaticUpdates") }
  }
  var changedURL: Bool { address != (summary?.apiURL ?? baseURL) }
  func changeAddress(_ text: String) throws {
    let normalized = try endpoint(text)
    if normalized != address {
      input = ""
      verification?.cancel()
      checking = false
      preview = nil
      address = normalized
      failed = false
      message = changedURL ? "请重新输入此地址的 Key，配置后生效。" : ""
    }
    settings = false
  }
  @Published var detected = false
  @Published var busy = false
  @Published var checking = false
  @Published var summary: Summary?
  @Published var preview: Summary?
  @Published var message = ""
  @Published var failed = false
  @Published var ready = false
  @Published var blocked = false
  private var verification: Task<Void, Never>?
  private var cycle: Task<Void, Never>?
  private var updateCycle: Task<Void, Never>?
  @Published var inspecting = false
  var updateIdle: Bool { ready && !busy && input.isEmpty && !changedURL && !inspecting }
  func checkUpdate(manual: Bool = false) async {
    guard !checkingUpdate, !installing else { return }
    checkingUpdate = true
    defer { checkingUpdate = false }
    do {
      guard let release = try await Updates.available() else {
        offered = nil
        updateNote = "已是最新版本 v" + Updates.current
        return
      }
      let confirmed = offered == release.version
      offered = release.version
      updateNote = "可更新至 v" + release.version
      if manual && !confirmed { return }
      guard updateIdle, manual ? settings : (automatic && !settings) else { return }
      installing = true
      busy = true
      settings = false
      failed = false
      message = "正在安装 v" + release.version + "，完成后自动重启…"
      try await Updates.install(release)
      NSApp.terminate(nil)
    } catch {
      offered = nil
      updateNote = (error as? Failure)?.message ?? "无法安装更新，请稍后重试。"
      if installing {
        installing = false
        busy = false
        failed = true
        message = updateNote
      }
    }
  }
  var key: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
  var configured: Bool { summary != nil }
  var current: Bool { configured && key.isEmpty && !changedURL }
  var shown: Summary? { key.isEmpty && !changedURL ? summary : preview }
  var enabled: Bool { ready && !busy && !blocked && selected && (current || preview != nil) }
  var hint: String {
    if checking { return "正在验证…" }
    if preview != nil { return "已连接 CPA" }
    if !key.isEmpty && failed { return "验证未通过" }
    return "由 Mac 登录钥匙串保护"
  }
  func checkCodex() {
    let found = Engine.installed
    if found && !detected { selected = true }
    detected = found
  }
  func start() {
    checkCodex()
    do {
      let store = try Store()
      let state = try store.status()
      summary = state.0
      address = state.0?.apiURL ?? baseURL
      blocked = state.1
      selected = detected || configured
      ready = true
      if blocked { report(conflict) }
    } catch { report(error) }
    if ProcessInfo.processInfo.environment["CPA_SMOKE"] != "1" {
      updateCycle = Task {
        var next = Date()
        while !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 15_000_000_000)
          if !Task.isCancelled && automatic && updateIdle && !settings && Date() >= next {
            next = Date().addingTimeInterval(6 * 3600)
            await checkUpdate()
          }
        }
      }
    }
    cycle = Task {
      try? await Task.sleep(nanoseconds: 2_000_000_000)
      while !Task.isCancelled {
        await autoRefresh()
        try? await Task.sleep(nanoseconds: 1_800_000_000_000)
      }
    }
  }
  private func report(_ error: Error) {
    failed = true
    message = (error as? Failure)?.message ?? "操作未完成，请检查 Codex 配置和目录权限。"
  }
  private func validate() {
    verification?.cancel()
    checking = false
    preview = nil
    guard ready, !blocked else { return }
    failed = false
    message = ""
    let token = key
    let url = address
    guard !token.isEmpty else { return }
    checking = true
    verification = Task {
      do {
        try await Task.sleep(nanoseconds: 450_000_000)
        let catalog = try await Network.fetch(token, base: url, checkEngine: false)
        guard !Task.isCancelled && key == token && address == url else { return }
        preview = Summary(catalog)
      } catch { if !Task.isCancelled { report(error) } }
      if !Task.isCancelled { checking = false }
    }
  }
  func act() {
    guard enabled else { return }
    let token = current ? nil : key
    Task { _ = await update(token) }
  }
  func manualRefresh() {
    guard current && !busy && !blocked else { return }
    Task { _ = await update(nil) }
  }
  private func autoRefresh() async {
    for delay in [0, 8, 30] {
      if delay > 0 {
        message += " \(delay) 秒后自动重试。"
        try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
      }
      guard !Task.isCancelled, current, !busy, !blocked else { return }
      if !(await update(nil)) { return }
    }
  }
  private func update(_ token: String?) async -> Bool {
    guard !busy else { return false }
    busy = true
    failed = false
    message = ""
    defer { busy = false }
    do {
      let result = try await Store().update(token, base: address)
      summary = result.info
      address = result.info.apiURL ?? baseURL
      input = ""
      selected = true
      if result.info.pending {
        message = "部分模型暂不可用，将在下次同步时确认。"
      } else if result.changed {
        message = "已更新。请完全退出并重启 Codex，再新建会话。"
      } else {
        message = "模型目录已是最新。"
      }
    } catch {
      report(error)
      return (error as? Failure)?.retry ?? false
    }
    return false
  }
  func restore() {
    guard configured, !busy else { return }
    do {
      try Store().restore()
      blocked = false
      summary = nil
      address = baseURL
      input = ""
      failed = false
      message = "已恢复原配置，请重新启动 Codex。"
    } catch { report(error) }
  }
}
