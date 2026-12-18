import SwiftUI

struct VersionButton: View {
  @ObservedObject var c: Controller
  let tint: Color
  @State private var hovering = false

  var body: some View {
    Button {
      guard !c.checkingUpdate else { return }
      c.showVersion = true
      Task { await c.checkUpdate(.home) }
    } label: {
      HStack(spacing: 5) {
        Text("v" + Updates.current).monospacedDigit()
        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 12))
      }
      .font(.system(size: 13, weight: .semibold)).foregroundColor(tint)
      .padding(.horizontal, 6).frame(height: 30).contentShape(Rectangle())
      .background(RoundedRectangle(cornerRadius: 7).fill(tint.opacity(hovering || c.showVersion ? 0.1 : 0)))
    }
    .buttonStyle(.plain).padding(.vertical, -5).padding(.leading, -4)
    .onHover { hovering = $0 }.help("检查更新")
    .accessibilityLabel("当前版本 v" + Updates.current + "，检查更新")
    .disabled(!c.ready || c.busy || (c.checkingUpdate && !c.showVersion))
    .popover(isPresented: $c.showVersion, arrowEdge: .bottom) {
      VersionResult(c: c, tint: tint)
    }
  }
}

private struct VersionResult: View {
  @ObservedObject var c: Controller
  let tint: Color
  private var title: String {
    if c.checkingUpdate { return "正在检查更新…" }
    if c.updateCheckFailed { return "无法检查更新" }
    if let latest = c.offered { return "发现新版本 v" + latest }
    return "已是最新版本"
  }
  private var symbol: String {
    c.updateCheckFailed ? "exclamationmark.circle" : c.offered == nil ? "checkmark.circle" : "arrow.up.circle"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        if c.checkingUpdate {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: symbol).font(.system(size: 17))
            .foregroundColor(c.updateCheckFailed ? .orange : tint)
        }
        Text(title).font(.headline).fixedSize()
        Spacer(minLength: 8)
        Button { c.showVersion = false } label: {
          Image(systemName: "xmark").frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).help("关闭").accessibilityLabel("关闭")
      }
      if !c.checkingUpdate && (c.updateCheckFailed || c.offered != nil) {
        Text(c.updateCheckFailed ? c.updateNote :
          (c.updateIdle ? "安装后 CPA 将自动重启。" : "请先完成或取消当前编辑。"))
          .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
          Spacer()
          if let latest = c.offered {
            Button("稍后") { c.showVersion = false }
            Button("安装并重启") {
              Task { await c.checkUpdate(.home, confirmed: latest) }
            }.buttonStyle(.borderedProminent).disabled(!c.updateIdle)
          } else {
            Button("重试") { Task { await c.checkUpdate(.home) } }.buttonStyle(.borderedProminent)
          }
        }.padding(.top, 6)
      }
    }
    .padding(14).frame(width: c.checkingUpdate || (!c.updateCheckFailed && c.offered == nil) ? 215 : 288)
    .accentColor(tint)
  }
}
