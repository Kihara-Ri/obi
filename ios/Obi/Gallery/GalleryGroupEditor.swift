// 通过展示组版本号提交有序的副本 ID，保留已售出和暂不可见的成员。
import ObiCore
import ObiSync
import SwiftUI

struct GalleryGroupEditor: View {
    @State var group: GalleryGroup
    let records: [Record]
    let model: LedgerModel
    let revision: Int
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var deleting = false
    @State private var busy = false
    @State private var error: String?
    private let path = "/api/showcase/groups"
    var body: some View {
        let selected = Set(group.ids)
        let available = InventorySearch.filter(records, query: query).filter { !selected.contains($0.id ?? "") }
        let names = Dictionary(records.compactMap { row in row.id.map { ($0, row.title ?? "") } }, uniquingKeysWith: { a, _ in a })
        let pending = model.pending.contains { $0.path == path }
        VStack {
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Text(group.id.isEmpty ? "新建展示组" : "编辑展示组").bold()
                Spacer()
                Button("保存") { save(false) }.buttonStyle(ObiActionStyle(primary: true))
                    .disabled(group.name.whenFilled == nil || pending)
            }.padding(.horizontal)
            if pending { Text("已有展示组修改待同步").obiType(.caption) }
            if let error { Text(error).foregroundStyle(ObiInk.red) }
            ObiList {
                TextField("展示组名称", text: $group.name)
                Section(title: "已选 \(group.ids.count) 张") {
                    ForEach(group.ids, id: \.self) { id in
                        HStack {
                            Button("移除", systemImage: "minus.circle") { group.ids.removeAll { $0 == id } }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                            Text(names[id] ?? "暂不在收藏中")
                        }
                    }.onMove { group.ids.move(fromOffsets: $0, toOffset: $1) }
                }.environment(\.editMode, .constant(.active))
                if !group.id.isEmpty {
                    Button("删除展示组", role: .destructive) { deleting = true }.disabled(pending)
                }
                Section(title: "添加专辑") {
                    TextField("搜索专辑或艺人", text: $query)
                    ForEach(available.compactMap(ShelfEntry.init)) { item in
                        Button { if let id = item.record.id { group.ids.append(id) } } label: {
                            Label([item.record.title, item.record.artist].compactMap { $0 }.joined(separator: " · "), icon: .web(.plus))
                        }
                    }
                }
            }.listStyle(.plain)
        }.padding(.top).disabled(busy).ledgerAnimation(value: group.ids).ledgerAnimation(value: query)
            .confirmationDialog("删除这个展示组？专辑将保留。", isPresented: $deleting) {
                Button("删除展示组", role: .destructive) { save(true) }
            }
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
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
