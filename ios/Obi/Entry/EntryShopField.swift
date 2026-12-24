// 购买渠道：上层品牌、下层分店，两层都可横滑，对照 web/src/components/{ShopField,ShopLines,ShopBranchPanel}.tsx。
import ObiEntry
import SwiftUI

struct EntryShopField: View {
    let model: RecordEntryModel
    let locations: [String]
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    private enum Typing { case shop, branch }
    @State private var typing: Typing?
    @State private var text = ""
    /// 输入前的店，输入放弃时还原。
    @State private var before = ""
    @State private var open: String?
    /// 分店面板里排第一的店，点选分店时不重排。
    @State private var lead = ""
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var value: String { model.draft.location }

    var body: some View {
        let groups = groups(with: typing == nil ? value : "")
        let opened = groups.first { $0.id == open && $0.shops.count > 1 }
        VStack(alignment: .leading, spacing: 0) {
            Text("购买渠道").obiType(.control, .medium).foregroundStyle(ObiInk.muted).padding(.bottom, 8)
            ShopLines(items: groups.map(ShopChip.brand) + [.add("＋ 新店铺")], gap: 6, focus: open ?? holder(groups)?.id) { chip in
                switch chip {
                case .brand(let group): brand(group)
                case .shop, .add: add(chip.label, .shop)
                }
            }
            if let opened { branches(opened).entryTransition() }
            if typing == .shop { newShop(matchShops(groups, query: text)).padding(.top, 8).entryTransition() }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain).accessibilityLabel("购买渠道").accessibilityValue(value)
        .accessibilityFocused(announced, equals: .location)
        .id(EntryAnchor.location)
        .onAppear {
            lead = value
            if let group = holder(groups), group.shops.count > 1 { open = group.id }
        }
        .onChange(of: focus.wrappedValue) { old, new in if old == .location, new != .location { commit() } }
        .ledgerAnimation(value: groups)
        .ledgerAnimation(value: value)
    }

    private func groups(with current: String) -> [ShopGroup] {
        groupShops(mergeShops(locations, extra: [current]), brands: OrderChannel.brands)
    }

    private func holds(_ group: ShopGroup) -> Bool { group.shops.contains { normShop($0.name) == normShop(value) } }
    private func holder(_ groups: [ShopGroup]) -> ShopGroup? { value.isEmpty ? nil : groups.first(where: holds) }

    private func brand(_ group: ShopGroup) -> some View {
        let chain = group.shops.count > 1, tab = chain && open == group.id
        return Button { tap(group) } label: {
            HStack(spacing: 5) {
                OrderChannel(name: group.label).accessibilityHidden(true)
                Text(group.label)
                if chain {
                    Text(String(group.shops.count)).obiType(.tag).monospacedDigit().foregroundStyle(ObiInk.muted)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                        .background(tab ? ObiInk.panel : ObiInk.track, in: Capsule()).accessibilityLabel("\(group.shops.count) 家分店")
                }
            }
        }
        .buttonStyle(ShopChipStyle(kind: tab ? .tab : !holds(group) ? .plain : chain ? .holds : .on))
        .accessibilityAddTraits(holds(group) ? .isSelected : [])
    }

    private func add(_ title: String, _ kind: Typing) -> some View {
        Button(title) { start(kind) }.buttonStyle(ShopChipStyle(kind: .quiet(typing == kind)))
    }

    private func branches(_ group: ShopGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ShopLines(items: leadFirst(group.shops, lead: lead).map { .shop($0, branchLabel($0.name, aliases: group.aliases)) }
                        + [.add("＋ 新分店")], inset: 8, focus: nil) { chip in
                if case .shop(let shop, let label) = chip {
                    let on = normShop(shop.name) == normShop(value)
                    Button(label) { pick(shop.name) }.buttonStyle(ShopChipStyle(kind: on ? .on : .branch))
                        .accessibilityAddTraits(on ? .isSelected : [])
                } else { add(chip.label, .branch) }
            }
            .id(group.id).entryTransition()
            if typing == .branch {
                HStack(spacing: 8) {
                    Text(group.label).obiType(.control, .semibold).foregroundStyle(ObiInk.muted).fixedSize()
                    field("分店名，如 吉祥寺店", label: group.label + " 新分店名称", group: group)
                }
                .entryTransition()
            }
        }
        .padding(8).background(ObiInk.surface3, in: .rect(cornerRadius: 14))
    }

    private func newShop(_ matches: [(group: ShopGroup, shop: Shop)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            field("店铺名称，可搜已有店铺", label: "新店铺名称", group: nil)
            if !matches.isEmpty {
                ObiWrap(gap: 6, leading: true) {
                    ForEach(matches, id: \.shop.name) { hit in
                        Button { take(hit.group, hit.shop.name) } label: {
                            HStack(spacing: 5) { OrderChannel(name: hit.shop.name).accessibilityHidden(true); Text(hit.shop.name) }
                        }
                        .buttonStyle(ShopChipStyle(kind: .plain))
                    }
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: matches.map(\.shop))
    }

    private func field(_ prompt: String, label: String, group: ShopGroup?) -> some View {
        TextField(prompt, text: $text).accessibilityLabel(label).autocorrectionDisabled().submitLabel(.done)
            .focused(focus, equals: .location).onSubmit(commit)
            .onChange(of: text) { _, raw in
                guard typing != nil else { return }
                let name = group.map { branchName($0, branch: raw) } ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
                model.setLocation(name.isEmpty ? before : name)
            }
            .entryBox()
            // 输入框挂上之后才能接焦点。
            .task { await Task.yield(); focus.wrappedValue = .location }
    }
}

extension EntryShopField {
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }

    private func pick(_ name: String) {
        ObiHaptics.selection(from: value, to: name)
        animate { typing = nil; model.setLocation(name) }
        text = ""
        if focus.wrappedValue == .location { focus.wrappedValue = nil }
    }

    private func take(_ group: ShopGroup, _ name: String) {
        pick(name)
        animate { lead = name; open = group.shops.count > 1 ? group.id : nil }
    }

    private func tap(_ group: ShopGroup) {
        // 输入到一半去点别的品牌，回到输入前的店。
        if typing != nil { pick(before) }
        guard group.shops.count > 1 else { pick(group.shops[0].name); animate { open = nil }; return }
        animate {
            if open != group.id { lead = value }
            open = open == group.id ? nil : group.id
        }
    }

    private func start(_ kind: Typing) {
        guard typing != kind else { return }
        if typing == nil { before = value } else { model.setLocation(before) }
        text = ""
        animate { typing = kind; if kind == .shop { open = nil } }
    }

    private func commit() {
        guard let kind = typing else { return }
        let name = text.whenFilled == nil ? "" : value
        if kind == .shop, !name.isEmpty {
            // 与已有店铺同名就用已有写法。只是部分相符时留在输入状态，由人点候选或写完整。
            let known = groups(with: "")
            for group in known {
                if let same = group.shops.first(where: { normShop($0.name) == normShop(name) }) { take(group, same.name); return }
            }
            if !matchShops(known, query: text).isEmpty { return }
        }
        animate {
            typing = nil
            model.setLocation(name.isEmpty ? before : name)
            guard !name.isEmpty else { return }
            lead = name
            if kind == .shop { open = groups(with: name).first { $0.shops.count > 1 && holds($0) }?.id }
        }
        text = ""
        if focus.wrappedValue == .location { focus.wrappedValue = nil }
    }
}
