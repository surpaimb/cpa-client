import SwiftUI

struct Panel: View {
  @ObservedObject var c: Controller
  @FocusState private var inputFocused: Bool
  @State private var models = false
  @State private var confirm = false
  @Environment(\.colorScheme) private var scheme
  private var teal: Color {
    scheme == .dark
      ? Color(red: 0.24, green: 0.83, blue: 0.73) : Color(red: 0, green: 0.42, blue: 0.37)
  }
  private var green: Color { Color(red: 0.01, green: 0.46, blue: 0.40) }
  private var badge: Color { c.failed ? .orange : c.configured ? teal : .secondary }
  private var action: String { c.current ? "同步模型" : c.configured ? "更换 Key 并配置" : "一键配置" }
  private var note: String {
    c.message.isEmpty ? (c.configured ? "关闭窗口后留在菜单栏，每 30 分钟同步一次。" : "配置前自动备份，可随时恢复。") : c.message
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
          width: 52, height: 52
        ).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text("CPA").font(.system(size: 24, weight: .bold, design: .rounded))
          Text("macOS 客户端").font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        HStack(spacing: 6) {
          Circle().fill(badge).frame(width: 7, height: 7)
          Text(c.failed ? "需检查" : c.configured ? "已配置" : "未应用")
        }.font(.callout.weight(.medium)).foregroundColor(badge).padding(.horizontal, 10).padding(
          .vertical, 6
        ).background(Capsule().fill(badge.opacity(0.1)))
      }.padding(.bottom, 18)
      HStack {
        Text("API Key").font(.headline)
        Spacer()
        Button { c.settings = true } label: {
          HStack(spacing: 6) {
            Text(c.address.replacingOccurrences(of: "https://", with: ""))
              .lineLimit(1).truncationMode(.tail)
            Image(systemName: "slider.horizontal.3")
          }.foregroundColor(teal).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(c.address + " · 设置").accessibilityLabel("设置 API URL 和自动更新")
          .disabled(c.busy || !c.ready)
      }
      HStack(spacing: 10) {
        Image(systemName: "key").foregroundColor(.secondary)
        SecureField(c.configured && !c.changedURL ? "已加密保存，粘贴新 Key 可更换" : "粘贴您的 CPA Key", text: $c.input)
          .focused($inputFocused).textFieldStyle(.plain).font(.system(size: 14)).accessibilityLabel(
            "API Key"
          )
          .disabled(c.busy || c.blocked || !c.ready)
        if !c.input.isEmpty {
          Button {
            c.input = ""
          } label: {
            Image(systemName: "xmark.circle.fill").frame(width: 26, height: 26).contentShape(
              Rectangle())
          }
          .buttonStyle(.plain).foregroundColor(.secondary).help("清空输入").accessibilityLabel("清空输入")
          .disabled(c.busy)
        } else {
          Image(systemName: "lock").foregroundColor(.secondary)
        }
      }.padding(.horizontal, 14).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.28))).padding(
          .top, 9)
      HStack(spacing: 6) {
        if c.checking {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: c.preview == nil ? "lock.shield" : "checkmark.circle.fill")
        }
        Text(c.hint)
      }.foregroundColor(c.preview != nil ? teal : .secondary).font(.callout).frame(height: 28)
      HStack(spacing: 8) {
        Text("选择工具").font(.headline)
        Spacer()
        if !c.detected {
          Link(destination: URL(string: "https://developers.openai.com/codex/quickstart/")!) {
            Label("安装 Codex", systemImage: "arrow.up.right.square").frame(height: 32)
          }.help("打开 OpenAI 官方安装指南")
          Button { c.checkCodex() } label: {
            Image(systemName: "arrow.clockwise").frame(width: 32, height: 32)
          }.buttonStyle(.plain).help("重新检测 Codex").accessibilityLabel("重新检测 Codex")
            .disabled(c.busy)
        }
      }.frame(height: 34).padding(.top, 6).padding(.bottom, 3)
      Button {
        c.selected.toggle()
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "terminal").font(.system(size: 20, weight: .semibold)).foregroundColor(
            teal
          )
          .frame(width: 38, height: 38).background(
            RoundedRectangle(cornerRadius: 9).fill(teal.opacity(0.09)))
          VStack(alignment: .leading, spacing: 3) {
            Text("Codex").font(.system(size: 15, weight: .semibold))
            Text("桌面端 / CLI").font(.caption).foregroundColor(.secondary)
          }
          Spacer()
          Text(c.detected ? "已检测到" : "未检测到，可预配置").foregroundColor(.secondary).font(.callout)
          Image(systemName: c.selected ? "checkmark.square.fill" : "square").font(.system(size: 18))
            .foregroundColor(c.selected ? teal : .secondary)
        }.padding(.horizontal, 14).frame(height: 68)
          .background(RoundedRectangle(cornerRadius: 12).fill(teal.opacity(c.selected ? 0.06 : 0)))
          .overlay(
            RoundedRectangle(cornerRadius: 12).stroke(
              c.selected ? teal : Color.secondary.opacity(0.35))
          )
          .contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(c.busy).help("选择 Codex").accessibilityLabel("Codex")
        .accessibilityValue((c.detected ? "已检测到，" : "未检测到，") + (c.selected ? "已选中" : "未选中"))
      Button {
        models = true
      } label: {
        HStack(spacing: 6) {
          Text(c.shown?.model ?? "默认模型").lineLimit(1).truncationMode(.middle)
          Spacer()
          Text(c.shown.map { "\($0.visible.count) 个可选模型" } ?? "自动匹配")
          Image(systemName: "chevron.right").font(.caption)
        }.foregroundColor(c.shown == nil ? .secondary : teal).padding(.horizontal, 3).frame(
          height: 44
        ).contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(c.shown == nil).help("查看模型目录")
      Spacer(minLength: 8)
      Button {
        c.act()
      } label: {
        HStack(spacing: 9) {
          if c.busy {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: c.current ? "arrow.triangle.2.circlepath" : "checkmark")
          }
          Text(c.busy ? (c.current ? "正在同步…" : "正在配置…") : action)
        }.font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 46)
          .foregroundColor(c.enabled ? .white : .primary.opacity(0.65)).background(
            RoundedRectangle(cornerRadius: 11).fill(
              c.enabled ? green : Color.secondary.opacity(0.20))
          )
          .contentShape(Rectangle())
      }.buttonStyle(CPAActionStyle()).disabled(!c.enabled).keyboardShortcut(.defaultAction)
      Text(note).font(.callout).foregroundColor(c.failed ? .orange : .secondary)
        .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 54)
      Divider()
      HStack {
        Image(systemName: "shield.lefthalf.filled")
        Text(
          c.summary.map { "上次同步 " + $0.updated.formatted(date: .omitted, time: .shortened) }
            ?? "CPA")
        Spacer()
        Button {
          confirm = true
        } label: {
          Label("恢复原配置", systemImage: "arrow.counterclockwise").frame(height: 32)
        }
        .buttonStyle(.plain).disabled(!c.configured || c.busy)
      }.font(.callout).foregroundColor(.secondary).padding(.top, 7)
    }.padding(.horizontal, 30).padding(.top, 18).padding(.bottom, 14)
      .frame(width: 448, height: 524).onAppear { inputFocused = !c.configured }.background(
        Color(nsColor: .windowBackgroundColor)
      )
      .accentColor(teal)
      .alert("恢复原配置？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("确认恢复", role: .destructive) { c.restore() }
      } message: {
        Text("恢复接入 CPA 前的 Codex 配置，并移除本机保存的 CPA Key 和模型目录。")
      }
      .sheet(isPresented: $c.settings) { Preferences(c: c) }
      .onChange(of: models) { _ in c.inspecting = models || confirm }
      .onChange(of: confirm) { _ in c.inspecting = models || confirm }
      .sheet(isPresented: $models) {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("Codex 模型").font(.title2.bold())
            Spacer()
            Button {
              models = false
            } label: {
              Image(systemName: "xmark.circle.fill").font(.title3).frame(width: 28, height: 28)
            }
            .buttonStyle(.plain).help("关闭").accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
          }
          Text("共同步 \(c.shown?.total ?? 0) 条记录，以下模型可以选择。").foregroundStyle(.secondary)
          ScrollView {
            VStack(spacing: 0) {
              ForEach(c.shown?.visible ?? [], id: \.self) { name in
                Divider()
                HStack {
                  Text(name).font(.system(.body, design: .monospaced))
                  Spacer()
                  if name == c.shown?.model { Text("默认").foregroundColor(teal) }
                }.padding(.vertical, 9)
              }
            }
          }
        }.frame(width: 340, height: 360).padding(22)
      }
  }
}

private struct Preferences: View {
  @ObservedObject var c: Controller
  @State private var draft = ""
  @State private var error = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("设置").font(.title2.bold())
        Spacer()
        Button { c.settings = false } label: {
          Image(systemName: "xmark").frame(width: 32, height: 32)
        }.buttonStyle(.plain).help("关闭").accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
      }
      HStack {
        Text("API URL").font(.headline)
        Spacer()
        Button("恢复默认") { draft = baseURL }.buttonStyle(.link).disabled(c.checkingUpdate)
      }
      TextField(baseURL, text: $draft).textFieldStyle(.roundedBorder)
        .accessibilityLabel("API URL").disabled(c.checkingUpdate)
        .onChange(of: draft) { _ in error = "" }
      Text(error.isEmpty ? "更换地址需重新输入 Key，一键配置后生效。" : error)
        .foregroundColor(error.isEmpty ? .secondary : .orange).font(.callout).fixedSize(horizontal: false, vertical: true)
      Divider()
      HStack {
        Toggle("自动安装更新", isOn: $c.automatic)
        Spacer()
        Button { Task { await c.checkUpdate(manual: true) } } label: {
          Label(c.checkingUpdate ? "检查中…" : (c.offered == nil ? "检查更新" : "安装并重启"), systemImage: "arrow.clockwise")
        }.disabled(c.checkingUpdate || c.busy || draft != c.address || (c.offered != nil && !c.updateIdle))
      }
      Text(c.updateNote.isEmpty ? "启动后及每 6 小时检查，空闲时更新并重启。" : c.updateNote)
        .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Text("CPA v" + Updates.current).foregroundColor(.secondary)
        Spacer()
        Button("确定") {
          do { try c.changeAddress(draft) }
          catch { self.error = (error as? Failure)?.message ?? "地址无效" }
        }.keyboardShortcut(.defaultAction).disabled(draft.isEmpty || c.checkingUpdate || c.busy)
      }
    }.frame(width: 350).padding(22).onAppear { draft = c.address }
  }
}

private struct CPAActionStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.76 : 1)
  }
}
