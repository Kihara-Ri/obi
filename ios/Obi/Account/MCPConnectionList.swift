// 「已连接」按客户端归组，「闲置」收成一行，点开可多选一起撤销。对应网页 McpConnectionList。
import ObiSync
import SwiftUI

struct MCPConnectionList: View {
    let model: LedgerModel
    let access: MCPAccess
    @Binding var opened: String?
    let act: (MCPAccess.Connection, MCPConnectionRow.Action) -> Void
    let revoke: ([MCPAccess.Connection]) -> Void
    @State private var groups = Set<String>()
    @State private var idleOpen = false
    @State private var picked = Set<String>()

    private var list: [MCPAccess.Connection] { access.connections() }

    var body: some View {
        let active = list.filter(\.idleReason.isEmpty)
        let idle = list.filter { !$0.idleReason.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            Text(list.isEmpty ? "还没有连接" : "已连接 · \(active.count)").bold()
            ForEach(MCPAccess.grouped(active)) { group in
                VStack(alignment: .leading, spacing: 9) {
                    if group.members.count > 1 { header(group) }
                    if group.members.count == 1 || groups.contains(group.id) {
                        ForEach(group.members) { row($0, inGroup: group.members.count > 1) }.transition(.opacity)
                    }
                }.padding(10).obiPanel(10)
            }
            if !idle.isEmpty { idleSection(idle).transition(.opacity) }
        }.ledgerAnimation(value: groups).ledgerAnimation(value: idleOpen).ledgerAnimation(value: picked)
    }

    private func row(_ item: MCPAccess.Connection, inGroup: Bool = false) -> some View {
        MCPConnectionRow(model: model, access: access, item: item, inGroup: inGroup, opened: opened == item.id,
                         toggle: { opened = opened == item.id ? nil : item.id }, act: { act(item, $0) })
    }

    private func header(_ group: MCPAccess.Group) -> some View {
        let open = groups.contains(group.id)
        let used = group.members.compactMap(\.lastUsed).max().map { " · " + MCPAccess.ago($0) } ?? ""
        return Button { if open { groups.remove(group.id) } else { groups.insert(group.id) } } label: {
            HStack(spacing: 10) {
                MCPMark(text: group.members[0].mark)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.members[0].name).bold()
                    Text("\(group.members.count) 个授权" + used).obiType(.caption)
                }.multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0))
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityValue(open ? "已展开" : "已收起")
    }

    @ViewBuilder private func idleSection(_ idle: [MCPAccess.Connection]) -> some View {
        let chosen = idle.filter { picked.contains($0.id) }
        Button { ObiHaptics.tick(); idleOpen.toggle() } label: {
            HStack {
                Text("闲置 · \(idle.count)").bold()
                Image(systemName: "chevron.down").rotationEffect(.degrees(idleOpen ? 180 : 0))
                Spacer()
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityValue(idleOpen ? "已展开" : "已收起")
        if idleOpen {
            Text("已有更新的授权，或 30 天没用过。").obiType(.caption)
            ForEach(idle) { item in
                HStack(alignment: .top, spacing: 6) {
                    let on = picked.contains(item.id)
                    Button { if on { picked.remove(item.id) } else { picked.insert(item.id) } } label: {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").obiType(.page)
                            .foregroundStyle(on ? ObiInk.link : ObiInk.muted).frame(width: 36, height: 44)
                    }.accessibilityLabel("选择 " + item.name).accessibilityAddTraits(on ? .isSelected : [])
                    row(item)
                }.padding(10).obiPanel(10)
            }
            HStack {
                Button(chosen.count == idle.count ? "全不选" : "全选") {
                    picked = chosen.count == idle.count ? [] : Set(idle.map(\.id))
                }.foregroundStyle(ObiInk.link)
                Spacer()
                Button(chosen.isEmpty ? "撤销所选" : "撤销所选 \(chosen.count) 个") { revoke(chosen) }
                    .foregroundStyle(ObiInk.red).opacity(chosen.isEmpty ? 0.4 : 1).disabled(chosen.isEmpty)
            }.frame(minHeight: 44)
        }
    }
}
