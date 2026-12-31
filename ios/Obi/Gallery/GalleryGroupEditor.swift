// 通过展示组版本号提交有序的副本 ID，保留已售出和暂不可见的成员。对照 web/src/forms/ShowcaseGroupForm.tsx。
import ObiCore
import ObiSync
import SwiftUI

struct GalleryGroupEditor: View {
    private let original: GalleryGroup
    @State private var group: GalleryGroup
    let records: [Record]
    let model: LedgerModel
    let revision: Int
    let art: (ShelfEntry, CGFloat) -> ArtworkView
    @State private var leaving = false
    @State private var query = ""
    @State private var deleting = false
    @State private var busy = false
    @State private var error: String?
    private let path = "/api/showcase/groups"

    init(group: GalleryGroup, records: [Record], model: LedgerModel, revision: Int,
         art: @escaping (ShelfEntry, CGFloat) -> ArtworkView) {
        original = group
        _group = State(initialValue: group)
        self.records = records
        self.model = model
        self.revision = revision
        self.art = art
    }

    var body: some View {
        let selected = Set(group.ids)
        let available = InventorySearch.filter(records, query: query).filter { !selected.contains($0.id ?? "") }.compactMap(ShelfEntry.init)
        let entries = Dictionary(records.compactMap(ShelfEntry.init).compactMap { row in row.record.id.map { ($0, row) } },
                                 uniquingKeysWith: { a, _ in a })
        let pending = model.pending.contains { $0.path == path }
        ObiPanelForm(title: group.id.isEmpty ? "新建展示组" : "编辑展示组", submitTitle: busy ? "正在保存…" : "保存展示组",
                     canSubmit: group.name.whenFilled != nil && !pending, edited: group != original, busy: busy,
                     message: error ?? (pending ? "已有展示组修改待同步" : nil), leaving: $leaving, submit: { save(false) },
                     extra: {
            if !group.id.isEmpty {
                Button("删除组") { deleting = true }.disabled(pending)
                    .confirmationDialog("删除这个展示组？专辑将保留。", isPresented: $deleting, titleVisibility: .visible) {
                        Button("删除展示组", role: .destructive) { ObiHaptics.press(); save(true) }
                    }
            }
        }) {
            Section {
                LabeledContent("展示组名称") {
                    TextField("例如：夜晚的唱片", text: $group.name).multilineTextAlignment(.trailing).accessibilityLabel("展示组名称")
                }
            }
            Section {
                ForEach(group.ids, id: \.self) { id in
                    line(entries[id], missing: "暂不在收藏中") {
                        ReserveRemoveButton(label: "移出组：" + (entries[id]?.record.title ?? "组成员")) {
                            withAnimation(LedgerMotion.layout) { group.ids.removeAll { $0 == id } }
                        }
                    }
                    .entryTransition()
                }
                .onMove { group.ids.move(fromOffsets: $0, toOffset: $1) }
            } header: { heading("展示顺序", note: "\(group.ids.count) 张") } footer: {
                if group.ids.isEmpty {
                    Text("从下面添加专辑，拖动右侧把手可排列展示顺序。").obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin()
                }
            }
            Section {
                TextField("搜索专辑或艺人，添加到组", text: $query).obiType(.body).autocorrectionDisabled().frame(minHeight: 32)
                ForEach(available) { item in
                    Button {
                        if let id = item.record.id { withAnimation(LedgerMotion.layout) { group.ids.append(id) } }
                    } label: {
                        line(item, missing: "") { ObiIcon(.web(.plus), 16).foregroundStyle(ObiInk.link).frame(width: 32, height: 32) }
                    }
                    .buttonStyle(.plain).accessibilityHint("添加到组").entryTransition()
                }
                if available.isEmpty {
                    Text(query.whenFilled == nil ? "收藏中的专辑都已加入本组" : "没有匹配的可添加专辑")
                        .obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
                }
            } header: { heading("添加专辑") }
        }
        // 放在整个列表上，单独加在分区上不出现拖动把手。
        .environment(\.editMode, .constant(.active))
        .obiEditPanel()
        .ledgerAnimation(value: group.ids).ledgerAnimation(value: query)
    }

    private func heading(_ title: String, note: String = "") -> some View {
        HStack(spacing: 6) {
            Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
            Text(note).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.numericText())
        }
        .obiFormMargin(top: 6, bottom: 6)
    }

    private func line(_ entry: ShelfEntry?, missing: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            if let entry { art(entry, 40).accessibilityHidden(true) } else {
                Text("—").foregroundStyle(ObiInk.faint).frame(width: 40, height: 40).background(ObiInk.track, in: .rect(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry?.record.title ?? missing).obiType(.album, .semibold).foregroundStyle(ObiInk.text)
                if let entry { Text(TradePresentation.albumLine(entry.record, showsCost: false)).obiType(.caption).foregroundStyle(ObiInk.muted) }
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .contentShape(Rectangle())
    }

    private func save(_ delete: Bool) {
        busy = true
        var body: [String: Any] = ["expectedRevision": revision, "action": delete ? "delete" : group.id.isEmpty ? "create" : "update"]
        if !group.id.isEmpty { body["id"] = group.id }
        if !delete { body["name"] = group.name; body["recordIds"] = group.ids }
        Task {
            defer { busy = false }
            do {
                try await model.enqueue(path: path, body: JSONSerialization.data(withJSONObject: body), summary: "展示组 · " + group.name)
                leaving = true
            } catch { self.error = error.localizedDescription }
        }
    }
}
