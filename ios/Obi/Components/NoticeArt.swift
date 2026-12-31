// 灵动岛提示左侧的封面：按请求里提到的编号在账本里找副本；多张时叠两层，一张也找不到用图标。
import ObiCore
import SwiftUI

enum NoticeArt {
    static func find(_ refs: [String], in snapshot: LedgerSnapshot) -> [ArtworkReference] {
        guard !refs.isEmpty else { return [] }
        let wanted = Set(refs)
        let records = snapshot.records.map(Record.init)
        var matched = records.filter { wanted.contains($0.id ?? "") }
        if matched.isEmpty {
            let items = Set(snapshot.sales.map(Sale.init).filter { wanted.contains($0.id ?? "") }
                .flatMap { $0.items ?? [] }.compactMap(\.recordId))
            matched = records.filter { items.contains($0.id ?? "") }
        }
        let paths = matched.isEmpty ? refs.filter { $0.hasPrefix("/api/cover/") } : matched.map { $0.cover ?? "" }
        return paths.prefix(3).map { .cover($0) }
    }
}

struct NoticeCover: View {
    let art: [ArtworkReference]
    let loader: CoverLoader?
    let side: CGFloat
    var fallback: String
    var tone: Color

    var body: some View {
        if let first = art.first {
            ZStack(alignment: .leading) {
                if art.count > 1 {
                    RoundedRectangle(cornerRadius: side / 6).fill(Color.white.opacity(0.22))
                        .frame(width: side, height: side * 0.82).offset(x: side * 0.14)
                }
                ArtworkView(source: first, label: "封面", loader: loader, lastSynced: nil,
                            side: side, radius: side / 6, fillSquare: true)
            }
            .padding(.trailing, art.count > 1 ? side * 0.14 : 0)
            .accessibilityHidden(true)
        } else {
            Image(systemName: fallback).font(.system(size: side * 0.5, weight: .semibold)).foregroundStyle(tone)
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        }
    }
}
