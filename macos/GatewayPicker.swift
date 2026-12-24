import SwiftUI

/// Keep the selected label outside Menu so AppKit never flattens it into a single title or image.
struct GatewayPicker: View {
  @ObservedObject var c: Controller
  let tint: Color
  @State private var open = false
  @State private var hovering = false
  @FocusState private var focus: Int?

  private var selected: Int {
    Gateway.presets.firstIndex { $0.url == c.address } ?? Gateway.presets.count
  }

  var body: some View {
    Button { open.toggle() } label: {
      HStack(spacing: 10) {
        GatewayIcon(index: selected, size: 32)
        VStack(alignment: .leading, spacing: 2) {
          Text(c.provider).font(.headline).lineLimit(1)
          Text(verbatim: c.address).font(.caption).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.down").foregroundColor(tint)
      }
      .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
      .contentShape(Rectangle())
      .overlay(RoundedRectangle(cornerRadius: 11).stroke(open || hovering ? tint : Color.secondary.opacity(0.3)))
    }
    .buttonStyle(.plain).onHover { hovering = $0 }
    .accessibilityLabel("选择服务商").accessibilityValue(c.provider + "，" + c.address)
    .help(c.address)
    .onChange(of: c.busy || !c.ready || c.settings) { if $0 { open = false } }
    .popover(isPresented: $open, arrowEdge: .bottom) {
      VStack(spacing: 2) {
        ForEach(Gateway.presets.indices, id: \.self) { index in
          let item = Gateway.presets[index]
          option(index, item.name, URL(string: item.url)?.host ?? item.url)
        }
        Divider().padding(.vertical, 2)
        option(Gateway.presets.count, "自定义地址…",
          selected == Gateway.presets.count ? URL(string: c.address)?.host : nil)
      }
      .padding(7).frame(width: 348)
      .onAppear { focus = selected }
      .onMoveCommand { direction in
        let count = Gateway.presets.count + 1
        if direction == .up || direction == .down {
          focus = ((focus ?? selected) + (direction == .down ? 1 : -1) + count) % count
        }
      }
      .onExitCommand { open = false }
    }
  }

  private func option(_ index: Int, _ title: String, _ domain: String?) -> some View {
    let checked = index == selected
    return Button {
      open = false
      guard !c.busy, c.ready else { return }
      if Gateway.presets.indices.contains(index) {
        try? c.changeAddress(Gateway.presets[index].url)
      } else {
        c.settings = true
      }
    } label: {
      HStack(spacing: 10) {
        GatewayIcon(index: index, size: 26)
        Text(title).font(.headline).fixedSize()
        if let domain {
          Text(verbatim: domain).font(.callout).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 0)
        if checked { Image(systemName: "checkmark").foregroundColor(tint) }
      }
      .padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle())
      .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(checked ? 0.12 : 0)))
    }
    .buttonStyle(.plain).focused($focus, equals: index)
    .onHover { if $0 { focus = index } }
    .accessibilityLabel(title + (domain.map { "，" + $0 } ?? ""))
    .accessibilityAddTraits(checked ? .isSelected : [])
  }
}

private struct GatewayIcon: View {
  let index: Int
  let size: CGFloat

  // Use the bundled originals only. Never contact a gateway to draw a menu.
  private static let images: [NSImage?] = Gateway.presets.map { item in
    guard let file = item.icon else { return NSApplication.shared.applicationIconImage }
    guard let url = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "providers")
    else { return nil }
    return NSImage(contentsOf: url)
  }

  var body: some View {
    Group {
      if Self.images.indices.contains(index), let image = Self.images[index] {
        Image(nsImage: image).resizable().scaledToFit()
          .background(Color.white).clipShape(RoundedRectangle(cornerRadius: size / 4))
      } else {
        Image(systemName: "network").foregroundStyle(.secondary)
      }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
}
