// 展示范围、三列真实封面预览和布局设置，对照 GalleryPage 与 GallerySettings。
import ObiCore
import ObiSync
import SwiftUI

enum GalleryPanel: String, Identifiable {
    case mode = "展示方式", scope = "展示范围", settings = "展示设置"
    var id: Self { self }
}

struct GalleryDrawer: View {
    let page: GalleryPanel
    @Binding var options: GalleryOptions
    let records: [Record]
    let entries: [ShelfEntry]
    let groups: [GalleryGroup]
    let model: LedgerModel
    let art: (ShelfEntry, CGFloat) -> ArtworkView
    @Environment(\.dismiss) private var dismiss
    @State private var editing: GalleryGroup?
    private var mode: GalleryMode { options.mode }

    var body: some View {
        VStack {
            HStack {
                Text(page.rawValue).obiType(.body, .semibold)
                Spacer()
                Button("关闭", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            Divider()
            ScrollView {
                switch page {
                case .mode:
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                        ForEach(GalleryMode.allCases) { choice in
                            Button {
                                ObiHaptics.selection(from: options.mode, to: choice)
                                options.mode = choice
                                dismiss()
                            } label: {
                                VStack {
                                    preview(choice).frame(maxWidth: .infinity).frame(height: 84).clipped()
                                    Text(choice.rawValue).obiType(.caption, .semibold)
                                }.frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .obiPanel(12, fill: choice == mode ? ObiInk.yellow.opacity(0.3) : ObiInk.track)
                                    .overlay { if choice == mode { RoundedRectangle(cornerRadius: 12).stroke(ObiInk.link) } }
                            }.buttonStyle(.plain).accessibilityAddTraits(choice == mode ? .isSelected : [])
                        }
                    }
                case .settings: settings
                case .scope: scope
                }
            }
        }.padding().foregroundStyle(ObiInk.text).background(ObiInk.panel)
            .presentationDetents([.fraction(0.66), .large])
            .sheet(item: $editing) { group in
                GalleryGroupEditor(group: group, records: records, model: model,
                                   revision: model.snapshot.settings["showcase-groups-v1"]?["revision"]?.intValue ?? 0, art: art)
            }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            setting("顺序") {
                ObiSegments(values: (options.scope.groupID == nil ? [] : ["组内顺序"]) + ["最近加入", "按艺人", "按专辑名"],
                            selection: $options.order) { Text($0).lineLimit(1).minimumScaleFactor(0.7) }
            }
            if !mode.focus {
                setting("封面大小") {
                    ObiSegments(values: [0, 1, 2], selection: $options.density) { Text(["小", "中", "大"][$0]) }
                }
            }
            if mode.wall {
                setting("间距") {
                    ObiSegments(values: [0, 1, 2, 3], selection: $options.spacing) { Text(["贴紧", "小", "标准", "大"][$0]) }
                }
                setting("滑动方向") {
                    ObiSegments(values: [false, true], selection: $options.horizontal) { Text($0 ? "水平" : "垂直") }
                }
            }
            if mode == .tiles || mode == .table { Toggle("显示标题与艺术家", isOn: $options.titles).tint(ObiInk.yellow) }
            if mode == .waterfall { Text("瀑布流里标题随封面错落排列，始终显示。").foregroundStyle(ObiInk.muted) }
        }.obiType(.control, .semibold)
    }

    private func setting<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label).frame(width: 64, alignment: .leading)
            content()
        }
    }

    private var scope: some View {
        LazyVStack(alignment: .leading) {
            row(.all)
            row(.favorites)
            Button("新建展示组", icon: .web(.plus)) { editing = GalleryGroup(id: "", name: "", ids: []) }
                .buttonStyle(ObiActionStyle(primary: true))
            ForEach(groups) { group in
                HStack {
                    row(.group(group.id))
                    Button("编辑") { editing = group }.buttonStyle(ObiActionStyle(primary: false))
                }
            }
            Text("按艺人").obiType(.caption, .semibold).foregroundStyle(ObiInk.muted).padding(.top)
            ForEach(Set(records.compactMap { $0.artist?.whenFilled }).sorted(), id: \.self) { row(.artist($0)) }
        }.ledgerAnimation(value: groups)
    }

    private func row(_ scope: GalleryScope) -> some View {
        Button {
            ObiHaptics.selection(from: options.scope, to: scope)
            options.scope = scope
            if scope.groupID != nil { options.order = "组内顺序" }
            else if options.order == "组内顺序" { options.order = "最近加入" }
            dismiss()
        } label: {
            HStack {
                Text(scope.label(groups))
                Spacer()
                if scope == options.scope { Image(systemName: "checkmark") }
            }.padding(.horizontal).frame(minHeight: 44).obiPanel(10, fill: ObiInk.track)
        }.buttonStyle(.plain)
    }

    private func preview(_ choice: GalleryMode) -> some View {
        ZStack {
            if entries.isEmpty { Image(systemName: "opticaldisc").foregroundStyle(ObiInk.muted) }
            ForEach(0..<min(entries.count, choice.focus || choice == .film ? 5 : 9), id: \.self) { i in
                let offset = Double(i - (choice == .crate ? 0 : 2))
                let pose = OrbitPose(choice, offset)
                let x = CGFloat(i % 3 - 1) * 26
                let y = CGFloat(i / 3 - 1) * 26
                if choice.focus || choice == .film {
                    art(entries[i], choice == .film ? 34 : 44)
                        .rotation3DEffect(.degrees(pose.yaw), axis: (0, 1, 0))
                        .rotationEffect(.degrees(pose.roll)).scaleEffect(pose.scale)
                        .offset(x: choice == .film ? 37 * offset : 44 * pose.x, y: 44 * pose.y).zIndex(pose.z)
                } else {
                    art(entries[i], 24).rotationEffect(.degrees(choice == .table ? Double(i % 3 - 1) * 9 : 0))
                        .offset(x: x, y: y + (choice == .waterfall && i % 3 == 1 ? 10 : 0))
                        .rotationEffect(.degrees(choice == .isometric ? -35 : 0))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
