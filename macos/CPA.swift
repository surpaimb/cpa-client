import AppKit
import SwiftUI

@main enum CPA {
  @MainActor static func main() {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--tool-auth" {
      guard args.count == 3, let t = Extra(rawValue: args[1]) else { exit(1) }
      do {
        try ToolStore(t).provide(args[2])
        exit(0)
      } catch { exit(1) }
    }
    if args.first == "--claude-auth" {
      guard args.count == 2 else { exit(1) }
      do {
        try Claude.provide(args[1])
        exit(0)
      } catch { exit(1) }
    }
    if args.first == "--codex-auth" {
      guard args.count == 2 || args.count == 3 else { exit(1) }
      do {
        try Store.provide(args[1], expected: args.count == 3 ? args[2] : nil)
        exit(0)
      } catch {
        FileHandle.standardError.write(Data("CPA 无法提供本机凭据。\n".utf8))
        exit(1)
      }
    }
    guard args.allSatisfy({ $0.hasPrefix("-psn_") }) else { exit(2) }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  private let firstChannel = FirstLaunch.prepare()
  let controller = Controller()
  var window: NSWindow!
  var item: NSStatusItem?
  private var queuedAddress: String?
  private var presentingAddress = false

  func application(_ application: NSApplication, open urls: [URL]) {
    guard urls.count == 1, let address = setupAddress(urls[0].absoluteString),
      queuedAddress == nil, !presentingAddress else { return }
    queuedAddress = address
    if window != nil { presentAddress() }
  }

  private func presentAddress() {
    guard let address = queuedAddress else { return }
    queuedAddress = nil
    showPanel()
    guard controller.ready, !controller.busy, !controller.installing,
      !controller.inspecting, !controller.settings, !controller.checkingUpdate,
      controller.input.isEmpty, !controller.changedURL, window.attachedSheet == nil else {
      controller.message = "请先完成当前操作，再从服务商网站打开链接。"
      return
    }
    presentingAddress = true
    controller.inspecting = true
    let prompt = NSAlert()
    prompt.messageText = "确认使用这个网关？"
    prompt.informativeText = address + "\n\n请核对服务商公布的地址。配置后，所选工具会将请求和相关项目内容发往这里。"
    prompt.addButton(withTitle: "取消")
    prompt.addButton(withTitle: "确认地址")
    prompt.beginSheetModal(for: window) { [weak self] response in
      guard let self else { return }
      self.presentingAddress = false
      self.controller.inspecting = false
      guard response == .alertSecondButtonReturn, !self.controller.busy, self.controller.input.isEmpty else { return }
      do {
        try self.controller.changeAddress(address)
        self.controller.expanded = true
        self.controller.selected.removeAll()
        self.controller.message = "请填写该服务商的 Key，勾选要配置的工具。"
      } catch { self.controller.message = "服务地址无效，已保留原配置。" }
    }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    setupMenus()
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 478, height: 630),
      styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "CPA"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.contentView = NSHostingView(rootView: Panel(c: controller))
    window.delegate = self
    window.center()
    controller.start()
    showPanel()
    if let channel = firstChannel, window.isVisible {
      Task.detached(priority: .utility) { await FirstLaunch.report(channel) }
    }
    presentAddress()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    showPanel()
    return true
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if controller.configured || controller.busy || controller.installing {
      sender.orderOut(nil)
      return false
    }
    NSApp.terminate(nil)
    return false
  }
  @objc func showPanel() {
    window?.deminiaturize(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func sync() {
    showPanel()
    controller.manualRefresh()
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.item(withTag: 1)?.isEnabled = controller.current && !controller.busy && !presentingAddress
  }
  func setupMenus() {
    let bar = NSMenu()
    let app = NSMenu(title: "CPA")
    bar.addItem(withTitle: "CPA", action: nil, keyEquivalent: "").submenu = app
    app.addItem(
      withTitle: "关于 CPA", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
      keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "隐藏 CPA", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "退出 CPA", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenu(title: "编辑")
    bar.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
    for (label, selector, key) in [
      ("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("拷贝", "copy:", "c"),
      ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: label, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    let win = NSMenu(title: "窗口")
    bar.addItem(withTitle: "窗口", action: nil, keyEquivalent: "").submenu = win
    win.addItem(
      withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    win.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = bar
    let tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    tray.button?.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: "CPA 菜单")
    tray.button?.toolTip = "CPA · 模型同步"
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.delegate = self
    menu.addItem(withTitle: "打开 CPA", action: #selector(showPanel), keyEquivalent: "").target = self
    let refresh = menu.addItem(withTitle: "同步模型", action: #selector(sync), keyEquivalent: "")
    refresh.target = self
    refresh.tag = 1
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "退出 CPA", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""
    ).target = NSApp
    tray.menu = menu
    item = tray
  }
}
