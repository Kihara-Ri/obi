// 撤销仅在请求仍由本机保留时出现，详情和库存复用同一浮条。
import ObiSync
import SwiftUI

struct UndoUpload: View {
    let ledger: LedgerModel
    @State private var error: String?
    @State private var working = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let item = ledger.pending.last { ($0.undoUntil ?? .distantPast) > tick.date && $0.state == .waiting }
            VStack {
                if let item {
                    HStack {
                        Text(item.summary).lineLimit(1).contentTransition(.opacity)
                        Spacer()
                        Button("撤销") {
                            guard !working else { return }
                            working = true
                            Task {
                                defer { working = false }
                                do { try await ledger.undo(item.id); ObiHaptics.tick() }
                                catch { self.error = error.localizedDescription }
                            }
                        }.disabled(working).frame(minWidth: 54, minHeight: 44)
                    }
                    .font(.subheadline).padding(.horizontal, 14).obiFloating()
                    .padding(.horizontal, 20).entryTransition()
                }
            }.ledgerAnimation(value: item?.id)
        }
        .alert("无法撤销", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }
}
