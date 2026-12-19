import SwiftUI

struct Panel: View {
  @ObservedObject var c: Controller
  @FocusState private var inputFocused: Bool
  @State private var models = false
  @State private var confirm = false
  @State private var switchPrompt = false
  @Environment(\.colorScheme) private var scheme
  private var teal: Color {
    scheme == .dark
      ? Color(red: 0.24, green: 0.83, blue: 0.73) : Color(red: 0, green: 0.42, blue: 0.37)
  }
  private var green: Color { Color(red: 0.01, green: 0.46, blue: 0.40) }
  private var badge: Color { c.failed ? .orange : c.configured ? teal : .secondary }
  @State private var more = false
  @State private var restoreSet = Set<Tool>()
  private var action: String {
    c.syncing ? "同步模型" : c.saved(c.address) && !c.key.isEmpty ? "更换 Key 并配置" : "一键配置"
  }
  private var note: String {
    if c.current && !c.additions.isEmpty && !c.failed {
      return "仅配置 " + c.additions.map(\.rawValue).joined(separator: "、") + "，其他工具不变。"
    }
    if !c.message.isEmpty { return c.message }
    return c.configured ? "关闭窗口后留在菜单栏，每 30 分钟同步一次。" : "配置前自动备份，可随时恢复。"
  }
  private var visible: [Tool] {
    let found = Tool.allCases.filter {
      c.detected.contains($0) || c.selected.contains($0) || c.summaries[$0] != nil
    }
    return found.isEmpty ? [.codex] : found
  }
  private var selector: some View {
    HStack(spacing: 8) {
      Menu {
        ForEach(Gateway.presets, id: \.url) { item in
          Button {
            try? c.changeAddress(item.url)
          } label: {
            Label(item.name + "  ·  " + (URL(string: item.url)?.host ?? ""),
              systemImage: c.address == item.url ? "checkmark" : "network")
          }
        }
        Divider()
        Button("自定义…") { c.settings = true }
      } label: {
        HStack(spacing: 10) {
          Group {
            if c.provider == "CPA" {
              Image(nsImage: NSApplication.shared.applicationIconImage).resizable()
            } else if c.provider == "EtherGate" {
              Text("EG").bold().foregroundColor(.blue)
            } else if c.provider == "88API" {
              Text("88").bold().foregroundColor(.orange)
            } else {
              Image(systemName: c.provider == "无限星河" ? "sparkles" : "network")
                .foregroundColor(c.provider == "无限星河" ? .blue : teal)
            }
          }.frame(width: 32, height: 32).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 1) {
            Text(c.provider).font(.headline)
            Text(c.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
              .truncationMode(.middle)
          }
          Spacer()
          Image(systemName: "chevron.down").foregroundColor(teal)
        }.padding(.horizontal, 12).frame(height: 52).contentShape(Rectangle())
      }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .accessibilityLabel("选择服务商，当前为 " + c.provider).help(c.address)
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.secondary.opacity(0.3)))
      Button { c.settings = true } label: {
        Image(systemName: "slider.horizontal.3").frame(width: 36, height: 36)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundColor(teal).accessibilityLabel("设置 API URL 和自动更新")
        .help("设置 API URL 和自动更新")
    }.disabled(c.busy || !c.ready).padding(.bottom, 8)
  }
  @ViewBuilder private var connection: some View {
    if c.folded {
      HStack(spacing: 6) {
        Button {
          c.expanded = true
          inputFocused = true
        } label: {
          Label(
            c.isConnected ? "已连接 " + c.provider : "Key 已保存",
            systemImage: c.isConnected ? "checkmark.circle.fill" : "lock.fill"
          )
          .foregroundColor(teal).font(.callout.weight(.semibold)).frame(height: 36).contentShape(
            Rectangle())
        }.buttonStyle(.plain).disabled(c.busy).help("展开 Key 设置").layoutPriority(1)
        Spacer(minLength: 2)
        Button {
          c.expanded = true
          inputFocused = true
        } label: {
          Image(systemName: "chevron.down").frame(width: 32, height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(c.busy).help("更换 Key").accessibilityLabel("更换 Key")
      }.padding(.leading, 12).padding(.trailing, 4).frame(height: 42)
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.secondary.opacity(0.3))).padding(
          .bottom, 10)
    } else {
      HStack {
        Text("API Key").font(.headline).layoutPriority(1)
        Spacer()
        if c.configured {
          Button {
            c.input = ""
            if !c.saved(c.address) { try? c.changeAddress(c.savedURL) }
            c.expanded = false
          } label: {
            Image(systemName: "xmark").frame(width: 32, height: 32).contentShape(Rectangle())
          }.buttonStyle(.plain).disabled(c.busy).accessibilityLabel("收起并取消更改").help("收起并取消更改")
        }
      }
      HStack(spacing: 10) {
        Image(systemName: "key").foregroundColor(.secondary)
        SecureField(
          c.saved(c.address) ? "已加密保存，粘贴新 Key 可更换"
            : (c.address == baseURL ? "粘贴您的 CPA Key" : "粘贴此网关的 Key"), text: $c.input
        )
        .focused($inputFocused).textFieldStyle(.plain).font(.system(size: 14)).accessibilityLabel(
          "API Key"
        )
        .disabled(c.busy || !c.ready)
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
          Image(systemName: c.previews.isEmpty ? "lock.shield" : "checkmark.circle.fill")
        }
        Text(c.hint)
      }.foregroundColor(!c.previews.isEmpty ? teal : .secondary).font(.callout).frame(height: 28)
    }
  }
  private func row(_ t: Tool) -> some View {
    let chosen = c.selected.contains(t)
    let state =
      c.issues[t] != nil
      ? "需检查" : c.summaries[t] != nil ? "已配置 · " + Gateway.label(c.url(t)) : c.detected.contains(t) ? "已检测到" : "可预配置"
    return Button {
      if chosen { c.selected.remove(t) } else { c.selected.insert(t) }
    } label: {
      HStack(spacing: 12) {
        if let file = Bundle.main.url(
          forResource: t.code, withExtension: t.extra == nil ? "png" : "svg", subdirectory: "tools"),
          let image = NSImage(contentsOf: file)
        {
          Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
            .background(
              RoundedRectangle(cornerRadius: 5).fill(
                scheme == .dark && (t == .opencode || t == .pi) ? Color.white : Color.clear)
            )
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 1) {
          Text(t.rawValue).font(.system(size: 14, weight: .semibold))
          Text(state).font(.caption).foregroundColor(c.issues[t] == nil ? teal : .orange).lineLimit(1)
        }
        Spacer()
        Image(systemName: chosen ? "checkmark.square.fill" : "square")
          .font(.system(size: 18)).foregroundColor(chosen ? teal : .secondary)
      }.padding(.horizontal, 14).frame(height: 47).background(teal.opacity(chosen ? 0.08 : 0))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(c.busy).help("选择 " + t.rawValue).accessibilityLabel(t.rawValue)
      .accessibilityValue(state + (chosen ? "，已选中" : "，未选中"))
  }
  private var toolList: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Text("选择工具").font(.headline)
        Spacer()
        if !c.detected.contains(.codex) && c.summaries[.codex] == nil {
          Link(destination: URL(string: "https://developers.openai.com/codex/quickstart/")!) {
            Label("安装 Codex", systemImage: "arrow.up.right.square").frame(height: 32)
          }.help("打开 OpenAI 官方安装指南")
        }
        if visible.count < Tool.allCases.count {
          Button {
            more.toggle()
          } label: {
            Label(more ? "收起" : "更多工具", systemImage: "plus.circle").frame(height: 32)
          }.buttonStyle(.plain).foregroundColor(teal)
        }
        Button {
          c.checkTools()
        } label: {
          Image(systemName: "arrow.clockwise").frame(width: 32, height: 32).contentShape(
            Rectangle())
        }.buttonStyle(.plain).help("重新检测工具").accessibilityLabel("重新检测工具").disabled(c.busy)
      }.frame(height: 38)
      let rows = more ? Tool.allCases : visible
      ScrollView {
        VStack(spacing: 0) {
          ForEach(rows) { t in
            if t != rows.first { Divider() }
            HStack(spacing: 0) {
              row(t)
              if c.summaries[t] != nil {
                Button { restoreSet = [t]; confirm = true } label: {
                  Image(systemName: "arrow.counterclockwise").frame(width: 40, height: 42)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundColor(teal).disabled(c.busy)
                  .accessibilityLabel("恢复 " + t.rawValue + " 原配置").help("恢复 " + t.rawValue + " 原配置")
              }
            }
          }
        }
      }.frame(height: min(CGFloat(rows.count) * 48, c.folded ? 166 : 108))
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.secondary.opacity(0.28)))
      Button {
        models = true
      } label: {
        HStack(spacing: 6) {
          Text(
            c.shown.count == 1 && c.additions.isEmpty
              ? (c.shown.values.first?.model ?? "自动匹配模型") : "自动匹配模型"
          ).lineLimit(1)
            .truncationMode(.middle)
          Spacer()
          Text("查看模型")
          Image(systemName: "chevron.right").font(.caption)
        }.foregroundColor(c.shown.isEmpty ? .secondary : teal).padding(.horizontal, 3).frame(
          height: 44
        ).contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(c.shown.isEmpty).help("查看模型目录")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
          width: 52, height: 52
        ).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text("CPA").font(.system(size: 24, weight: .bold, design: .rounded))
          HStack(spacing: 4) {
            Text("macOS 客户端 ·").font(.callout).foregroundStyle(.secondary)
            VersionButton(c: c, tint: teal)
          }
        }
        Spacer()
        HStack(spacing: 6) {
          Circle().fill(badge).frame(width: 7, height: 7)
          Text(c.failed ? "需检查" : c.current && c.installed.contains(where: { c.url($0) == c.address }) ? "已配置" : "待配置")
        }.font(.callout.weight(.medium)).foregroundColor(badge).padding(.horizontal, 10).padding(
          .vertical, 6
        ).background(Capsule().fill(badge.opacity(0.1)))
      }.padding(.bottom, 12)
      selector
      connection
      toolList
      Spacer(minLength: 8)
      Button {
        if c.needsConfirmation { switchPrompt = true } else { c.act() }
      } label: {
        HStack(spacing: 9) {
          if c.busy {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: c.syncing ? "arrow.triangle.2.circlepath" : "checkmark")
          }
          Text(c.busy ? (c.syncing ? "正在同步…" : "正在配置…") : action)
          if !c.busy && !c.targets.isEmpty { Text("· \(c.targets.count) 项").font(.callout) }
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
          c.summaries.values.map(\.updated).max().map {
            "上次同步 " + $0.formatted(date: .omitted, time: .shortened)
          }
            ?? "自动备份")
        Spacer()
        Button {
          restoreSet = c.installed.count == 1 ? Set(c.installed) : []
          confirm = true
        } label: {
          Label("恢复原配置", systemImage: "arrow.counterclockwise").frame(height: 32)
        }
        .buttonStyle(.plain).disabled(!c.configured || c.busy)
      }.font(.callout).foregroundColor(.secondary).padding(.top, 7)
    }.padding(.horizontal, 30).padding(.top, 18).padding(.bottom, 14)
      .frame(width: 478, height: 630).onAppear { inputFocused = !c.configured }.background(
        Color(nsColor: .windowBackgroundColor)
      )
      .accentColor(teal)
      .alert("确认使用" + c.provider + "？", isPresented: $switchPrompt) {
        Button("取消", role: .cancel) {}
        Button("确认配置") { c.act() }
      } message: {
        Text(c.targets.map(\.rawValue).joined(separator: "、") + " 的请求将发往 " + c.address
          + "。配置前自动备份，其他工具不变。")
      }
      .onChange(of: switchPrompt) { _ in c.inspecting = switchPrompt }
      .sheet(isPresented: $confirm) {
        VStack(alignment: .leading, spacing: 16) {
          Text("恢复原配置？").font(.title2.bold())
          Text("恢复到上一次切换前的配置。未切换过的工具将恢复到接入前，其他工具保持不变。").foregroundStyle(.secondary)
          ForEach(c.installed) { t in
            Toggle(
              t.rawValue + " → " + (c.history[t]?.last.map(Gateway.label) ?? "接入前"),
              isOn: Binding(
                get: { restoreSet.contains(t) },
                set: { value in
                  if value { restoreSet.insert(t) } else { restoreSet.remove(t) }
                }))
          }
          HStack {
            Spacer()
            Button("取消") { confirm = false }.keyboardShortcut(.cancelAction)
            Button("确认恢复", role: .destructive) {
              confirm = false
              c.restore(restoreSet)
            }.disabled(restoreSet.isEmpty)
          }
        }.frame(width: 340).padding(22)
      }
      .sheet(isPresented: $c.settings) { Preferences(c: c) }
      .onChange(of: models) { _ in c.inspecting = models || confirm }
      .onChange(of: confirm) { _ in c.inspecting = models || confirm }
      .sheet(isPresented: $models) {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("工具模型").font(.title2.bold())
            Spacer()
            Button {
              models = false
            } label: {
              Image(systemName: "xmark.circle.fill").font(.title3).frame(width: 28, height: 28)
            }
            .buttonStyle(.plain).help("关闭").accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
          }
          ScrollView {
            VStack(alignment: .leading, spacing: 8) {
              ForEach(Tool.allCases) { t in
                if let item = c.shown[t] {
                  Text(t.rawValue).font(.headline)
                  Text(item.apiURL ?? c.address).font(.callout).foregroundColor(.secondary)
                  ForEach(item.visible, id: \.self) { name in
                    Divider()
                    HStack {
                      Text(name).font(.system(.body, design: .monospaced))
                      Spacer()
                      if name == item.model { Text("默认").foregroundColor(teal) }
                    }.padding(.vertical, 6)
                  }
                }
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
        Button {
          c.settings = false
        } label: {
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
      Text(error.isEmpty ? "仅复用同一地址的 Key，确认配置后生效。" : error)
        .foregroundColor(error.isEmpty ? .secondary : .orange).font(.callout).fixedSize(
          horizontal: false, vertical: true)
      Divider()
      HStack {
        Toggle("自动安装更新", isOn: $c.automatic)
        Spacer()
        Button {
          let expected = c.offered
          Task { await c.checkUpdate(.settings, confirmed: expected) }
        } label: {
          Label(
            c.checkingUpdate ? "检查中…" : (c.offered == nil ? "检查更新" : "安装并重启"),
            systemImage: "arrow.clockwise")
        }.disabled(
          c.checkingUpdate || c.busy || draft != c.address || (c.offered != nil && !c.updateIdle))
      }
      Text(c.updateNote.isEmpty ? "启动后及每 6 小时检查，空闲时更新并重启。" : c.updateNote)
        .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Text("CPA v" + Updates.current).foregroundColor(.secondary)
        Spacer()
        Button("确定") {
          do { try c.changeAddress(draft) } catch {
            self.error = (error as? Failure)?.message ?? "地址无效"
          }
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
