import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
  case codex = "Codex"
  case claude = "Claude Code"
  case opencode = "OpenCode"
  case openclaw = "OpenClaw"
  case pi = "Pi"
  var code: String { self == .claude ? "claude" : rawValue.lowercased() }
  var extra: Extra? { Extra(rawValue: code) }
  var id: String { rawValue }
}
@MainActor final class Controller: ObservableObject {
  @Published var input = "" { didSet { if oldValue != input { validate() } } }
  @Published var selected = Set<Tool>() { didSet { if ready && !key.isEmpty { validate() } } }
  @Published var detected = Set<Tool>()
  @Published var summaries: [Tool: Summary] = [:]
  @Published var previews: [Tool: Summary] = [:]
  @Published var issues: [Tool: String] = [:]
  @Published var expanded = false
  @Published var connected = Set<Tool>()
  @Published var address = baseURL
  @Published var settings = false
  @Published var updateNote = ""
  @Published var showVersion = false
  @Published var updateCheckFailed = false
  @Published var offered: String?
  @Published var checkingUpdate = false
  @Published var installing = false
  @Published var automatic = !UserDefaults.standard.bool(forKey: "disableAutomaticUpdates") {
    didSet { UserDefaults.standard.set(!automatic, forKey: "disableAutomaticUpdates") }
  }
  var savedURL: String { installed.first.flatMap { summaries[$0]?.apiURL } ?? baseURL }
  var changedURL: Bool { address != savedURL }
  func changeAddress(_ text: String) throws {
    let normalized = try endpoint(text)
    if normalized != address {
      input = ""
      address = normalized
      expanded = true
      failed = false
      message = changedURL ? "请重新输入此地址的 Key，配置后生效。" : ""
    }
    settings = false
  }
  @Published var busy = false
  @Published var checking = false
  @Published var message = ""
  @Published var failed = false
  @Published var ready = false
  private var verification: Task<Void, Never>?
  private var cycle: Task<Void, Never>?
  private var updateCycle: Task<Void, Never>?
  @Published var inspecting = false
  var updateIdle: Bool { ready && !busy && input.isEmpty && !changedURL && !inspecting }
  private var nextUpdate = Date()
  enum UpdateSource { case automatic, home, settings }
  func checkUpdate(_ source: UpdateSource = .automatic, confirmed: String? = nil) async {
    guard !checkingUpdate, !installing, !busy else { return }
    // A manual check also counts for this cycle. Respect “Later” at startup.
    nextUpdate = Date().addingTimeInterval(6 * 3600)
    checkingUpdate = true
    updateCheckFailed = false
    defer { checkingUpdate = false }
    do {
      guard let release = try await Updates.available() else {
        offered = nil
        updateNote = "已是最新版本 v" + Updates.current
        return
      }
      offered = release.version
      updateNote = "可更新至 v" + release.version
      guard updateIdle else { return }
      switch source {
      case .automatic: guard automatic && !settings && !showVersion else { return }
      case .home: guard showVersion && confirmed == release.version else { return }
      case .settings: guard settings && confirmed == release.version else { return }
      }
      installing = true
      busy = true
      showVersion = false
      settings = false
      failed = false
      message = "正在安装 v" + release.version + "，完成后自动重启…"
      try await Updates.install(release)
      NSApp.terminate(nil)
    } catch {
      offered = nil
      updateCheckFailed = !installing
      updateNote = (error as? Failure)?.message
        ?? (installing ? "无法安装更新，请稍后重试。" : "请检查网络连接后重试。")
      if installing {
        installing = false
        busy = false
        failed = true
        message = updateNote
      }
    }
  }
  var key: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
  var configured: Bool { !summaries.isEmpty }
  var current: Bool { configured && key.isEmpty && !changedURL }
  var installed: [Tool] { Tool.allCases.filter { summaries[$0] != nil } }
  var chosen: [Tool] { Tool.allCases.filter { selected.contains($0) } }
  var additions: [Tool] { chosen.filter { summaries[$0] == nil } }
  var syncing: Bool { current && additions.isEmpty }
  var folded: Bool { current && !expanded }
  var shown: [Tool: Summary] { current ? summaries : previews }
  var isConnected: Bool { connected.contains { summaries[$0]?.apiURL == address } }
  var enabled: Bool {
    ready && !busy && !checking && !selected.isEmpty && (current || !previews.isEmpty)
  }
  var hint: String {
    if checking { return "正在验证…" }
    if !previews.isEmpty { return "已连接 CPA" }
    if !key.isEmpty { return selected.isEmpty ? "请勾选工具" : "验证未通过" }
    return "由 Mac 登录钥匙串保护"
  }
  func checkTools() {
    var found = Set<Tool>()
    if Engine.installed { found.insert(.codex) }
    if Claude.detected { found.insert(.claude) }
    for t in Tool.allCases where t.extra?.detected == true { found.insert(t) }
    selected.formUnion(found.subtracting(detected))
    detected = found
  }
  func start() {
    checkTools()
    for tool in Tool.allCases {
      do {
        let state: (Summary?, Bool)
        if let extra = tool.extra {
          state = try ToolStore(extra).status()
        } else {
          state = try tool == .codex ? Store().status() : Claude().status()
        }
        summaries[tool] = state.0
        if state.1 { issues[tool] = conflict.message }
      } catch { issues[tool] = reason(error) }
    }
    selected.formUnion(installed)
    address = savedURL
    ready = true
    report([])
    if ProcessInfo.processInfo.environment["CPA_SMOKE"] != "1" {
      updateCycle = Task {
        while !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 15_000_000_000)
          if !Task.isCancelled && automatic && updateIdle && !settings && !showVersion && Date() >= nextUpdate {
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
  private func reason(_ error: Error) -> String {
    (error as? Failure)?.message ?? "操作未完成，请检查配置和目录权限。"
  }
  private func report(_ notes: [String]) {
    failed = !issues.isEmpty
    message =
      (notes
      + Tool.allCases.compactMap { t in
        issues[t].map { t.rawValue + " · " + $0 }
      }).joined(separator: "\n")
    if issues.values.contains(where: { $0.contains("Key") }) { expanded = true }
  }
  private func validate() {
    verification?.cancel()
    checking = false
    previews.removeAll()
    guard ready, !busy else { return }
    issues.removeAll()
    report([])
    let token = key
    let url = address
    let targets = chosen
    guard !token.isEmpty, !targets.isEmpty else { return }
    checking = true
    verification = Task {
      for tool in targets {
        do {
          if tool == targets.first { try await Task.sleep(nanoseconds: 450_000_000) }
          let preview: Summary
          if tool.extra != nil {
            preview = try await ToolStore.verify(token, base: url)
          } else if tool == .codex {
            preview = Summary(try await Network.fetch(token, base: url, checkEngine: false))
          } else {
            preview = try await Claude.verify(token, base: url)
          }
          guard !Task.isCancelled && key == token && address == url else { return }
          previews[tool] = preview
        } catch {
          if Task.isCancelled { return }
          issues[tool] = reason(error)
        }
      }
      if !Task.isCancelled {
        checking = false
        report([])
      }
    }
  }
  func act() {
    guard enabled else { return }
    let targets = current && !additions.isEmpty ? additions : chosen
    let token = key.isEmpty ? nil : key
    Task { _ = await update(targets, token: token) }
  }
  func manualRefresh() {
    guard current && !busy else { return }
    Task { _ = await update(installed, token: nil) }
  }
  private func autoRefresh() async {
    var targets = installed
    for delay in [0, 8, 30] {
      if targets.isEmpty { return }
      if delay > 0 {
        try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
      }
      guard !Task.isCancelled, current, !busy, !settings, !inspecting, !showVersion else { return }
      targets = await update(targets.filter { summaries[$0] != nil }, token: nil)
    }
  }
  private func update(_ targets: [Tool], token: String?) async -> [Tool] {
    guard !busy, !targets.isEmpty else { return [] }
    busy = true
    defer { busy = false }
    var retry: [Tool] = []
    var done: [Tool] = []
    var restart: [Tool] = []
    for t in targets {
      if token != nil && previews[t] == nil { continue }
      do {
        let result: ResultInfo
        let adding = summaries[t] == nil
        let keyToUse = try adding && token == nil ? ToolStore.sharedKey(for: address) : token
        if let extra = t.extra {
          result = try await ToolStore(extra).update(keyToUse, base: address, adding: adding)
        } else if t == .codex {
          result = try await Store().update(keyToUse, base: address, adding: adding)
        } else {
          result = try await Claude().update(keyToUse, base: address, adding: adding)
        }
        summaries[t] = result.info
        connected.insert(t)
        issues[t] = nil
        done.append(t)
        if result.changed { restart.append(t) }
      } catch {
        issues[t] = reason(error)
        connected.remove(t)
        if (error as? Failure)?.retry == true { retry.append(t) }
      }
    }
    var notes: [String] = []
    if !done.isEmpty {
      input = ""
      expanded = false
      address = savedURL
      if !restart.isEmpty {
        notes.append("已更新，请重启 " + restart.map(\.rawValue).joined(separator: "、") + "。")
      } else if summaries[.codex]?.pending == true {
        notes.append("部分模型暂不可用，将在下次同步时确认。")
      } else {
        notes.append("模型目录已是最新。")
      }
    }
    report(notes)
    return retry
  }
  func restore(_ tools: Set<Tool>) {
    guard configured, !busy, !tools.isEmpty else { return }
    busy = true
    defer { busy = false }
    input = ""
    var restored: [String] = []
    for t in installed where tools.contains(t) {
      do {
        if let extra = t.extra {
          try ToolStore(extra).restore()
        } else if t == .codex {
          try Store().restore()
        } else {
          try Claude().restore()
        }
        selected.remove(t)
        connected.remove(t)
        summaries[t] = nil
        issues[t] = nil
        restored.append(t.rawValue)
      } catch { issues[t] = reason(error) }
    }
    address = savedURL
    expanded = false
    report(restored.isEmpty ? [] : ["已恢复原配置，请重启 " + restored.joined(separator: "、") + "。"])
  }
}
