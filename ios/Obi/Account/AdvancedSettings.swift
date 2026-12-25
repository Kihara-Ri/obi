// 对照 AdvancedSettings 和 SettingsList，行内展开时整组跟随内容移动。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct AdvancedSettings: View {
    let model: LedgerModel
    private var version: String { model.snapshot.service?["version"]?.stringValue ?? "dev" }

    private var lookup: String { model.isLocal ? "未连接" : "开启" }

    var body: some View {
        group("资料来源") {
            AdvancedDisclosure(row: AdvancedRow("MusicBrainz", .web(.musicbrainz), "条码匹配 · 曲目 · 封面", ObiInk.violet, lookup)) {
                Text("输入实物条形码，从 MusicBrainz 搜索 CD 发行版本。确认版本后自动填写专辑名、艺人、发行日期、厂牌和曲目，并记住该版本。")
                Text("展示封面优先用 iTunes 的干净数字封面，没有准确匹配时用已确认发行版的 Cover Art Archive 正面图。")
            }
            Divider()
            OnlineSetting(model: model, engine: false)
            Divider()
            AdvancedRow("iTunes · Deezer", "music.note", "按条码补数字发行", ObiInk.blue, lookup)
            Divider()
            AdvancedRow("国会图书馆 NDL", "books.vertical", "按唱片编号查日本 CD", ObiInk.muted, lookup)
        }
        Text(model.isLocal ? "资料库由服务器查询。没连接时可以先手动填写，保存为待核对。"
             : "添加专辑时输入条码或唱片编号，会依次查这些资料库；都不需要 AI 模型。")
            .obiType(.caption).foregroundStyle(ObiInk.muted).padding(.horizontal, 4).padding(.top, -7)
        group("扩展") {
            OnlineSetting(model: model, engine: true)
            Divider()
            MCPSettings(model: model)
        }
        group("关于") {
            AdvancedRow("版本", .web(.obi), value: version)
            if LedgerModules(modules: model.tables.modules).acquisition {
                Divider()
                let rate = model.snapshot.rateService
                let latest = rate?["latest"]?.stringValue.map { String($0.dropFirst(5)) } ?? "—"
                AdvancedRow("汇率缓存", "yensign.circle", "日元成本按购买当天汇率折算",
                            value: rate?["days"]?.intValue.map { "\($0) 天 · \(latest)" } ?? "不可用")
            }
            Divider()
            Link(destination: Self.issues(version)) {
                AdvancedRow("反馈问题", "bubble.left", "在 GitHub 提交 · 只预填版本与运行环境", external: true)
            }
            Divider()
            Link(destination: Self.issues(nil)) { AdvancedRow("已有问题", "exclamationmark.bubble", external: true) }
        }.ledgerAnimation(value: model.snapshot.rateService)
    }

    static func issues(_ version: String?) -> URL {
        let base = URL(string: "https://github.com/Kihara-Ri/obi/issues")!
        guard let version else { return base }
        var link = URLComponents(url: base.appendingPathComponent("new"), resolvingAgainstBaseURL: false)
        link?.queryItems = [URLQueryItem(name: "body", value: "发生了什么？\n\n复现步骤\n\n预期结果\n\nObi \(version) · iOS \(UIDevice.current.systemVersion)")]
        return link?.url ?? base
    }

    private func group<V: View>(_ label: String, @ViewBuilder rows: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).obiType(.caption, .semibold).foregroundStyle(ObiInk.muted).padding(.leading, 4)
            VStack(spacing: 0) { rows() }.clipShape(RoundedRectangle(cornerRadius: 16)).obiPanel(16)
        }
    }
}

struct AdvancedRow: View {
    let title: String, icon: ObiGlyph, sub: String, tone: Color, pill: String?, value: String?, external: Bool
    var expanded: Bool?
    init(_ title: String, _ icon: ObiGlyph, _ sub: String = "", _ tone: Color = ObiInk.muted,
         _ pill: String? = nil, value: String? = nil, external: Bool = false) {
        self.title = title
        self.icon = icon
        self.sub = sub
        self.tone = tone
        self.pill = pill
        self.value = value
        self.external = external
    }
    var body: some View {
        HStack(spacing: 12) {
            ObiIcon(icon, 20).foregroundStyle(tone)
                .frame(width: 32, height: 32).background(tone.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                if !sub.isEmpty { Text(sub).obiType(.caption).foregroundStyle(ObiInk.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let value { Text(value).obiType(.control).monospacedDigit().foregroundStyle(ObiInk.muted) }
            if let pill {
                let color = ["开启", "已安装", "可用"].contains(pill) ? ObiInk.green : ObiInk.muted
                Text(pill).obiType(.caption, .semibold).foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 3).background(color.opacity(0.15), in: Capsule())
            }
            if let expanded {
                Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                    .obiType(.caption, .semibold).foregroundStyle(ObiInk.faint)
            } else if external { Image(systemName: "arrow.up.right").foregroundStyle(ObiInk.faint) }
        }.contentTransition(.opacity).padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 62).background(ObiInk.panel).contentShape(Rectangle())
    }
}

struct AdvancedDisclosure<Detail: View>: View {
    let row: AdvancedRow
    var onClose: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder let detail: () -> Detail
    @State private var open = false
    private var header: AdvancedRow {
        var result = row
        result.expanded = open
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                ObiHaptics.tick()
                // 让外层分组和下方所有行加入同一事务，否则它们先跳到终点，压住仍在淡出的正文。
                withAnimation(reduced ? nil : .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.28)) {
                    open.toggle()
                }
            } label: { header }.accessibilityValue(open ? "已展开" : "已收起")
            VStack(alignment: .leading, spacing: 10) { detail() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .obiType(.control).foregroundStyle(ObiInk.muted).lineSpacing(3)
                .padding(.horizontal, 14).padding(.bottom, 14)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(open ? 1 : 0)
                .animation(reduced ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.18), value: open)
                .frame(height: open ? nil : 0, alignment: .top).clipped()
                .disabled(!open).allowsHitTesting(open).accessibilityHidden(!open)
        }
        .onChange(of: open) { if !open { onClose() } }
    }
}
