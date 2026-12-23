// 功能预设、依赖和预览，与 web/src/core/modules.ts、ModuleChooser.tsx 同步。
import ObiCore
import ObiSync
import SwiftUI

struct FeatureChoice: Codable, Equatable {
    struct Flags: Codable, Equatable {
        var acquisition, trading, circulation, showcase: Bool
        init(_ bits: Int) {
            acquisition = bits & 8 != 0
            trading = bits & 4 != 0
            circulation = bits & 2 != 0
            showcase = bits & 1 != 0
        }
        var bits: Int { (acquisition ? 8 : 0) + (trading ? 4 : 0) + (circulation ? 2 : 0) + (showcase ? 1 : 0) }
        mutating func toggle(_ bit: Int) {
            self = Flags(bits ^ bit)
            if bit == 2 && circulation { acquisition = true }
            if bit == 8 && !acquisition { circulation = false }
        }
    }
    var enabled: Flags
    var startPage: String
    init(_ snapshot: LedgerSnapshot) {
        let m = LedgerModules(snapshot)
        enabled = Flags(0)
        enabled.acquisition = m.acquisition
        enabled.trading = m.trading
        enabled.circulation = m.circulation
        enabled.showcase = m.showcase
        startPage = snapshot.modules.map(Modules.init)?.startPage == "gallery" ? "gallery" : "domestic"
    }
}

struct ModuleChooser: View {
    let model: LedgerModel
    @Binding var draft: FeatureChoice
    @State private var saving = false
    @State private var message = ""
    @State private var expanded = false
    private let presets = [0, 1, 8, 12, 14]
    private let names = ["整理收藏", "展示收藏", "收藏与购入", "收藏与交易", "海外周转"]
    private let icons: [WebIcon] = [.moduleDisc, .moduleGrid, .moduleReceipt, .moduleTag, .modulePlane]
    private let descriptions = [0:"只想把家里的 CD 登记清楚、随时查得到", 1:"想翻着封面欣赏，像逛自己的唱片墙",
        8:"想记下每张的买入价、日期和渠道", 12:"收藏之外会出手二手，要上架、成交和算利润",
        14:"从日本等地代购，要追踪海外库存和国际运费", 4:"只管卖，不问进价", 5:"边晒边卖，摆出来就是货架",
        9:"买了就要摆出来，花多少心里有数", 13:"买、晒、卖一条龙", 10:"万里迢迢运回来，只进不出",
        11:"万里迢迢运回来，就为了摆着看", 15:"我全都要"]
    private var bits: Int { draft.enabled.bits }
    private var home: Binding<String> {
        Binding(get: { draft.enabled.showcase ? draft.startPage : "domestic" }, set: { draft.startPage = $0 })
    }
    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 6) {
                ForEach(presets.indices, id: \.self) { i in
                    Button {
                        ObiHaptics.selection(from: bits, to: presets[i])
                        draft.enabled = .init(presets[i])
                    } label: {
                        VStack(spacing: 12) {
                            ObiIcon(.web(icons[i]), 24)
                            Text(names[i]).obiType(.detail, .medium).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity, minHeight: 76).choiceCard(bits == presets[i])
                    }
                }
            }
            Text((presets.contains(bits) ? "" : "自定义组合 · ") + (descriptions[bits] ?? ""))
                .obiType(.control).frame(minHeight: 20).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { tile(1, 1, "收藏展示"); tile(8, 2, "购入记录") }
                GridRow { tile(4, 3, "二手交易"); tile(2, 4, "海外周转") }
            }
            HStack {
                Text("打开时进入").bold()
                Spacer()
                ObiSegments(values: draft.enabled.showcase ? ["domestic", "gallery"] : ["domestic"], selection: home, height: 32) {
                    Label($0 == "gallery" ? "展示" : "管理", icon: .web($0 == "gallery" ? .moduleGrid : .moduleList), size: 15)
                }.frame(width: draft.enabled.showcase ? 132 : 80)
            }
            HStack {
                let unchanged = draft == FeatureChoice(model.snapshot)
                Button(saving ? "保存中…" : "保存") { save() }
                    .bold().padding(.horizontal, 16).frame(height: 38)
                    .background(ObiInk.yellow, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(ObiInk.black)
                    .disabled(saving || unchanged).opacity(unchanged ? 0.5 : 1)
                if !message.isEmpty { Text(message).obiType(.caption).entryTransition() }
                Spacer()
            }
            preview
            DisclosureGroup("全部变化与说明", isExpanded: $expanded) {
                Text("基础收藏（照片、搜索、备份与导出）始终开启。关闭模块只收起入口，原有购买、包裹和交易记录全部保留，重新开启即可继续。")
                if !draft.enabled.showcase && draft.startPage == "gallery" {
                    Text("展示已关闭，将进入收藏管理；重新开启后恢复展示首页。")
                }
            }.tint(ObiInk.muted)
        }.buttonStyle(.plain).obiType(.control).padding(15).obiPanel(14)
        .disabled(saving).ledgerAnimation(value: draft).ledgerAnimation(value: expanded)
        .ledgerAnimation(value: message).onChange(of: draft) { message = "" }
    }
    private func tile(_ bit: Int, _ index: Int, _ name: String) -> some View {
        let on = bits & bit != 0
        return Button { ObiHaptics.tick(); draft.enabled.toggle(bit) } label: {
            HStack {
                ObiIcon(.web(icons[index]), 24).frame(width: 34, height: 34)
                    .foregroundStyle(on ? ObiInk.black : ObiInk.muted)
                    .background(on ? ObiInk.yellow : ObiInk.line, in: RoundedRectangle(cornerRadius: 9))
                Text(name).obiType(.album, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }.padding(10).frame(height: 60).choiceCard(on)
            .overlay(alignment: .topTrailing) {
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(ObiInk.black, ObiInk.yellow).padding(6).entryTransition() }
            }
        }.accessibilityAddTraits(on ? .isSelected : [])
    }
    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                RoundedRectangle(cornerRadius: 6).fill(ObiInk.line).frame(width: 40, height: 40)
                VStack(alignment: .leading) { Capsule().frame(height: 6); Capsule().frame(width: 84, height: 6) }.foregroundStyle(ObiInk.line)
            }
            if draft.enabled.acquisition { line("买入信息与成本", .moduleYen) }
            if draft.enabled.trading { line("上架与售卖草稿", .moduleTag) }
            if draft.enabled.circulation { line("运输与运费分摊", .moduleTruck) }
            if draft.enabled.trading { line("交易历史与利润", .moduleChart) }
            Spacer(minLength: 12)
            Divider()
            HStack {
                Label("库存", icon: .web(.navDomestic))
                if draft.enabled.circulation { Label("在途", icon: .web(.navTransit)) }
                if draft.enabled.trading { Label("售出中", icon: .web(.navShipping)) }
                Label("更多", icon: .web(.navMore))
            }.labelStyle(.iconOnly).foregroundStyle(ObiInk.muted).frame(maxWidth: .infinity)
        }.padding(14).frame(width: 216, height: 300).obiPanel(26, fill: ObiInk.page)
    }
    private func line(_ name: String, _ icon: WebIcon) -> some View {
        Label(name, icon: .web(icon), size: 15).obiType(.detail).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .obiPanel(7, fill: ObiInk.track).entryTransition()
    }
    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.enqueue(path: "/api/modules", body: JSONEncoder().encode(draft), summary: "功能组合")
                await model.refresh()
                message = draft == FeatureChoice(model.snapshot) ? "已保存" : "尚未同步，请查看待处理。"
            } catch { message = "未能保存，请重试。" }
        }
    }
}

private extension View {
    func choiceCard(_ on: Bool) -> some View {
        obiPanel(10, fill: on ? ObiInk.yellow.opacity(0.17) : ObiInk.track)
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(on ? ObiInk.link : ObiInk.line) }
    }
}
