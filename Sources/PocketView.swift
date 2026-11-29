import SwiftUI

struct PocketView: View {
    @ObservedObject var model: PocketModel
    let openItem: (MenuExtra) -> Void
    let close: () -> Void
    @FocusState private var searching: Bool
    @State private var hovered: String?

    var body: some View {
        let items = model.matches
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 29, height: 29).accessibilityHidden(true)
                Text("拾栏").font(.system(size: 16, weight: .semibold))
                if model.trusted {
                    Divider().frame(height: 20).padding(.horizontal, 3)
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索应用或图标", text: $model.query)
                        .textFieldStyle(.plain).focused($searching)
                        .onSubmit { if let item = model.selectedItem { openItem(item) } }
                        .onChange(of: model.query) { model.selection = nil }
                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                            searching = true
                        } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清空搜索")
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    if model.trusted {
                        Button("刷新图标") { model.refresh() }.disabled(model.loading)
                        Divider()
                    }
                    Button("退出拾栏") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle").frame(width: 24, height: 24) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("更多选项")
                Button(action: close) { Image(systemName: "xmark").frame(width: 24, height: 24) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("关闭面板")
            }
            .padding(.horizontal, 17).padding(.vertical, 10)
            Divider()

            if model.trusted {
                if let notice = model.notice {
                    HStack {
                        Text(notice).font(.caption).lineLimit(2)
                        Spacer()
                        Button { model.notice = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("关闭提示")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4).background(.orange.opacity(0.1))
                }
                HStack(spacing: 0) {
                    strip(.hidden, items: items.filter { $0.section == .hidden })
                    Divider()
                    strip(.visible, items: items.filter { $0.section == .visible })
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "accessibility")
                        .font(.system(size: 32, weight: .light)).foregroundStyle(.teal).accessibilityHidden(true)
                    Text(model.waitingForAccess ? "等待系统确认授权" : "允许访问菜单栏图标").font(.headline)
                    Text("在「隐私与安全性 → 辅助功能」中开启「拾栏」。如果开关已开仍看到这里，请移除列表中的旧条目，再从访达拖入当前这份拾栏。")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Button("打开辅助功能设置", action: model.requestAccess)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .tint(Color(red: 0.11, green: 0.40, blue: 0.35)).padding(.top, 4)
                    Button("在访达中显示当前这份拾栏") {
                        model.waitingForAccess = true
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.controlSize(.small)
                }
                .padding(.horizontal, 30).frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            HStack(spacing: 7) {
                Image(systemName: "keyboard")
                Text(model.shortcutAvailable ? "⌃⌥空格 呼出" : "快捷键被占用，可从访达打开拾栏")
                if model.trusted {
                    Divider().frame(height: 12)
                    let current = items.first { $0.id == hovered } ?? model.selectedItem
                    Text(current?.displayName ?? "").lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                if model.trusted {
                    let unknown = items.filter { $0.section == .unlocated }
                    if !unknown.isEmpty {
                        itemMenu("未定位 \(unknown.count)", items: unknown)
                            .help("系统未提供可确认的位置。这些图标仍可搜索和打开。")
                    }
                    let saved = items.filter { model.pins.contains($0.pinKey) }
                    if !saved.isEmpty { itemMenu("收藏 \(saved.count)", items: saved) }
                    if model.loading { ProgressView().controlSize(.small) }
                    else { Text("\(items.count) 个图标").monospacedDigit() }
                }
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.13)))
        .onAppear { searching = model.trusted }
        .onChange(of: model.trusted) { searching = model.trusted }
    }

    private func itemMenu(_ label: String, items: [MenuExtra]) -> some View {
        Menu(label) {
            ForEach(items) { item in Button(item.displayName) { openItem(item) } }
        }.menuStyle(.borderlessButton).fixedSize()
    }

    private func strip(_ section: BarSection, items: [MenuExtra]) -> some View {
        let selected = model.selectedItem?.id
        let hidden = section == .hidden
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: hidden ? "eye.slash" : "eye")
                Text(hidden ? "隐藏区域" : "展示区域").fontWeight(.semibold)
                Text("\(items.count)").monospacedDigit().foregroundStyle(.secondary)
            }.font(.callout)
            if items.isEmpty {
                Text(model.loading ? "正在读取…" : model.query.isEmpty ? "暂无图标" : "没有匹配图标")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(alignment: .center, spacing: 3) {
                            ForEach(items) { item in
                                let saved = model.pins.contains(item.pinKey)
                                Button { openItem(item) } label: {
                                    VStack(spacing: 5) {
                                        ZStack(alignment: .topTrailing) {
                                            if model.opening == item.id { ProgressView().controlSize(.small) }
                                            else if let icon = item.icon {
                                                Image(nsImage: icon).resizable().interpolation(.high)
                                                    .aspectRatio(contentMode: .fit).frame(width: 26, height: 26)
                                            } else {
                                                Image(systemName: "menubar.rectangle").frame(width: 26, height: 26)
                                            }
                                            if saved {
                                                Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.teal)
                                                    .offset(x: 5, y: -2)
                                            }
                                        }
                                        .frame(height: 28)
                                        Text(item.title).font(.caption).lineLimit(1).truncationMode(.tail)
                                    }
                                    .frame(width: 62, height: 60)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(
                                        selected == item.id ? Color.teal.opacity(0.14) :
                                            (hovered == item.id ? Color.primary.opacity(0.07) : .clear)))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).id(item.id).help(item.displayName)
                                .accessibilityLabel(item.displayName)
                                .contextMenu {
                                    Button(saved ? "取消收藏" : "收藏") { model.togglePin(item) }
                                }
                                .onHover { inside in
                                    if inside { hovered = item.id }
                                    else if hovered == item.id { hovered = nil }
                                }
                            }
                        }
                    }
                    .onChange(of: selected) { _, id in
                        if let id, items.contains(where: { $0.id == id }) { proxy.scrollTo(id) }
                    }
                    .onChange(of: model.query) {
                        if let id = items.first?.id { proxy.scrollTo(id, anchor: .leading) }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
