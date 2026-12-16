// 冷启动等待账本恢复，热启动等现有抽屉关闭，不替换未保存的输入。
import ObiSync
import SwiftUI

struct ShortcutPresenter: ViewModifier {
    let ledger: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let available: Bool
    private let gate = DeviceGate.shared
    private let requests = QuickRequests.shared
    @State private var showing: QuickAction?

    func body(content: Content) -> some View {
        let next = available && gate.active && !gate.locked && showing == nil ? requests.pending : nil
        content
            .task(id: next) {
                guard let next else { return }
                while UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .contains(where: { $0.keyWindow?.rootViewController?.presentedViewController != nil }) {
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                }
                guard !Task.isCancelled, gate.active, !gate.locked, requests.pending == next else { return }
                requests.pending = nil
                showing = next
            }
            .sheet(item: $showing) { target in
                switch target {
                case .add:
                    AddRecordView(ledger: ledger, catalog: entryCatalog(ledger: ledger), covers: covers,
                                  reauthorize: reauthorize) { _ in }
                case .inbox, .lookup, .scan:
                    NavigationStack {
                        Group {
                            if target == .inbox { InboxView(ledger: ledger, covers: covers) }
                            else { LookupRootView(model: ledger, covers: covers, openStore: target == .scan) }
                        }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showing = nil }
                            }
                        }
                        .copyDetails(model: ledger, covers: covers)
                    }
                }
            }
    }
}
