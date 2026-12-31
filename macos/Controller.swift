import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
  case codex = "Codex"
  case claude = "Claude Code"
  case hermes = "Hermes Agent"
  case opencode = "OpenCode"
  case openclaw = "OpenClaw"
  case pi = "Pi"
  case desktop = "Claude Desktop"
  case gemini = "Gemini CLI"
  case grok = "Grok Build"
  case mcode = "MiniMax Code"
  case kimi = "Kimi Code"
  case dsh = "DeepSeek Harness"
  case agy = "Antigravity"
  case omp = "Oh My Pi"
  case copilot = "GitHub Copilot CLI"
  case workbuddy = "WorkBuddy"
  case codebuddy = "WorkBuddy Code"
  case zcode = "ZCode"
  case qoder = "Qoder CLI"
  case stepcode = "Step Code"
  var code: String {
    switch self {
    case .claude: return "claude"
    case .hermes: return "hermes"
    case .desktop: return "desktop"
    case .gemini: return "gemini"
    case .grok: return "grok"
    case .mcode: return "mcode"
    case .kimi: return "kimi"
    case .dsh: return "dsh"
    case .agy: return "agy"
    case .omp: return "omp"
    case .copilot: return "copilot"
    case .workbuddy: return "workbuddy"
    case .codebuddy: return "codebuddy"
    case .zcode: return "zcode"
    case .qoder: return "qoder"
    case .stepcode: return "stepcode"
    default: return rawValue.lowercased()
    }
  }
  var preview: Bool { extra?.preview == true }
  var requiresKeyFile: Bool { self == .hermes || preview }
  var extra: Extra? { Extra(rawValue: code) }
  var id: String { rawValue }
}
enum Gateway {
  static let presets: [(name: String, url: String, icon: String?)] = [
    (name: "CPA", url: baseURL, icon: nil),
    (name: "EtherGate", url: "https://ethergate.cn/v1", icon: "ethergate.svg"),
    (name: "88API", url: "https://api.88api.net/v1", icon: "88api.png"),
    (name: "无限星河", url: "https://infistar.cc/v1", icon: "infistar.png"),
  ]
  static func name(_ url: String) -> String {
    presets.first { $0.url == url }?.name ?? "自定义"
  }
  static func label(_ url: String) -> String {
    let name = name(url)
    return name == "自定义" ? (URL(string: url)?.host ?? url) : name
  }
}
extension Tool {
  func storage() throws -> Store {
    if let extra { return try ToolStore(extra).store }
    return try Store(claude: self == .claude)
  }
  func status() throws -> (Summary?, Bool) {
    if let extra { return try ToolStore(extra).status() }
    return try self == .codex ? Store().status() : Claude().status()
  }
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
  @Published var history: [Tool: [String]] = [:]
  var savedURL: String {
    if installed.contains(where: { url($0) == baseURL }) { return baseURL }
    return installed.first.map(url) ?? baseURL
  }
  func url(_ t: Tool) -> String { summaries[t]?.apiURL ?? baseURL }
  func saved(_ target: String) -> Bool {
    installed.contains { url($0) == target || history[$0]?.contains(target) == true }
  }
  var changedURL: Bool { !saved(address) && (configured || address != baseURL) }
  var provider: String { Gateway.name(address) }
  func changeAddress(_ text: String) throws {
    let normalized = try endpoint(text)
    if normalized != address {
      verification?.cancel()
      input = ""
      selected.removeAll()
      address = normalized
      previews.removeAll()
      issues.removeAll()
      expanded = !saved(normalized)
      failed = false
      message = expanded ? "请填写该服务商的 Key，勾选要配置的工具。" : "勾选要配置的工具，其他工具不变。"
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
  var current: Bool { saved(address) && key.isEmpty }
  var installed: [Tool] { Tool.allCases.filter { summaries[$0] != nil } }
  var chosen: [Tool] { Tool.allCases.filter { selected.contains($0) } }
  var additions: [Tool] { chosen.filter { summaries[$0] == nil || url($0) != address } }
  var syncing: Bool { current && !chosen.isEmpty && additions.isEmpty }
  var folded: Bool { current && !expanded }
  var shown: [Tool: Summary] { current ? summaries.filter { url($0.key) == address } : previews }
  var isConnected: Bool { connected.contains { url($0) == address } }
  var enabled: Bool {
    ready && !busy && !checking && !selected.isEmpty && (current || !previews.isEmpty)
  }
  var hint: String {
    if checking { return "正在验证…" }
    if !previews.isEmpty { return "已连接 " + provider }
    if !key.isEmpty { return selected.isEmpty ? "请勾选工具" : "验证未通过" }
    if chosen.contains(where: { $0.requiresKeyFile }) { return "所选工具会在本机明文保存 Key" }
    return "由 Mac 登录钥匙串保护"
  }
  func checkTools() {
    var found = Set<Tool>()
    if Engine.installed { found.insert(.codex) }
    if Claude.detected { found.insert(.claude) }
    for t in Tool.allCases where t.extra?.detected == true { found.insert(t) }
    if !ready { selected = found.filter { !$0.requiresKeyFile } }
    detected = found
  }
  func start() {
    checkTools()
    for tool in Tool.allCases {
      do {
        let state = try tool.status()
        if state.0 != nil { history[tool] = try tool.storage().priorAddresses() }
        summaries[tool] = state.0
        if state.1 { issues[tool] = conflict.message }
      } catch { issues[tool] = reason(error) }
    }
    if configured { selected.removeAll() }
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
    if issues.contains(where: { url($0.key) == address && $0.value.contains("Key") }) { expanded = true }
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
            preview = try await ToolStore.verify(token, base: url, tool: tool.extra)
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
  var targets: [Tool] { current && !additions.isEmpty ? additions : chosen }
  var needsConfirmation: Bool {
    targets.contains { $0.requiresKeyFile && (summaries[$0] == nil || !key.isEmpty) } ||
      targets.contains { summaries[$0] != nil && url($0) != address } ||
      (address != baseURL && !key.isEmpty && !saved(address))
  }
  func act() {
    guard enabled else { return }
    let batch = targets
    let token = key.isEmpty ? nil : key
    let destination = address
    Task {
      guard key == (token ?? ""), address == destination, batch == targets else { return }
      _ = await update(batch, token: token, explicit: true)
    }
  }
  func manualRefresh() {
    guard key.isEmpty && configured && !busy else { return }
    Task { _ = await update(installed, token: nil) }
  }
  private func autoRefresh() async {
    var targets = installed
    for delay in [0, 8, 30] {
      if targets.isEmpty { return }
      if delay > 0 {
        try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
      }
      guard !Task.isCancelled, key.isEmpty, !busy, !settings, !inspecting, !showVersion else { return }
      targets = await update(targets.filter { summaries[$0] != nil }, token: nil)
    }
  }
  private func update(_ targets: [Tool], token: String?, explicit: Bool = false) async -> [Tool] {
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
        let switching = !adding && url(t) != address
        let useSaved = explicit && token == nil && (adding || switching)
        let keyToUse = try useSaved ? ToolStore.sharedKey(for: address, preferred: t.storage()) : token
        if let extra = t.extra {
          result = try await ToolStore(extra).update(keyToUse, base: address, adding: adding)
        } else if t == .codex {
          result = try await Store().update(keyToUse, base: address, adding: adding)
        } else {
          result = try await Claude().update(keyToUse, base: address, adding: adding)
        }
        summaries[t] = result.info
        if explicit { history[t] = try t.storage().priorAddresses() }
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
      if explicit {
        input = ""
        selected.subtract(done)
        expanded = false
      }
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
        let state = try t.status()
        summaries[t] = state.0
        history[t] = try t.storage().priorAddresses()
        issues[t] = state.1 ? conflict.message : nil
        restored.append(t.rawValue)
      } catch { issues[t] = reason(error) }
    }
    selected.removeAll()
    if !saved(address) { address = savedURL }
    expanded = false
    report(restored.isEmpty ? [] : ["已恢复原配置，请重启 " + restored.joined(separator: "、") + "。"])
  }
}
