// 编辑和管理入口，对照 web/src/forms/DetailDrawer.tsx 与 detail/ManagePage.tsx。
import ObiCore
import SwiftUI
import ObiSync

struct CopyEditRoute: Identifiable {
    let kind: CopyEditKind
    let record: Record
    var rejected: PendingOperation?
    var id: CopyEditKind { kind }
}

struct CopyEditToolbar: ToolbarContent {
    let record: Record
    let acquire: Bool
    @Binding var route: CopyEditRoute?

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("编辑") { route = .init(kind: .metadata, record: record) }
            Menu("更多", systemImage: "ellipsis") {
                ForEach(CopyEditKind.menu(acquisition: acquire)) { kind in
                    Button(kind.rawValue) { route = .init(kind: kind, record: record) }
                }
            }
        }
    }
}
