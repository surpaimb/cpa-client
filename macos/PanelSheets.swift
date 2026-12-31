import SwiftUI

struct RestoreToolsSheet: View {
  let installed: [Tool]
  let history: [Tool: [String]]
  @Binding var restoreSet: Set<Tool>
  @Binding var confirm: Bool
  let restore: (Set<Tool>) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("恢复原配置？").font(.title2.bold())
      Text("恢复到上一次切换前的配置。未切换过的工具将恢复到接入前，其他工具保持不变。").foregroundStyle(.secondary)
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(installed) { t in
            Toggle(
              t.rawValue + " → " + (history[t]?.last.map(Gateway.label) ?? "接入前"),
              isOn: Binding(
                get: { restoreSet.contains(t) },
                set: { value in
                  if value { restoreSet.insert(t) } else { restoreSet.remove(t) }
                }))
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: min(230, CGFloat(installed.count) * 34))
      HStack {
        Spacer()
        Button("取消") { confirm = false }.keyboardShortcut(.cancelAction)
        Button("确认恢复", role: .destructive) {
          confirm = false
          restore(restoreSet)
        }.disabled(restoreSet.isEmpty)
      }
    }.frame(width: 340).padding(22)
  }
}

struct ToolModelsSheet: View {
  let shown: [Tool: Summary]
  let address: String
  let teal: Color
  @Binding var models: Bool

  var body: some View {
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
            if let item = shown[t] {
              Text(t.rawValue).font(.headline)
              Text(item.apiURL ?? address).font(.callout).foregroundColor(.secondary)
              ForEach(item.visible, id: \.self) { name in
                Divider()
                HStack {
                  Text(name).font(.system(.body, design: .monospaced))
                  Spacer()
                  if name == item.model && !t.preview { Text("默认").foregroundColor(teal) }
                }.padding(.vertical, 6)
              }
            }
          }
        }
      }
    }.frame(width: 340, height: 360).padding(22)
  }
}
