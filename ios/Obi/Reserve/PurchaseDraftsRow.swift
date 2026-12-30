// 库存汇总中的待确认买入入口，对照 web/src/pages/PurchaseDrafts.tsx 和 web/src/forms/record/DraftLink.tsx。
import ObiReserve
import ObiSync
import SwiftUI

struct PurchaseDraftsRow: View {
    let model: LedgerModel
    let covers: CoverLoader?
    var reauthorize: (() async -> Void)? = nil
    @State private var shown = false
    @State private var match: ReserveMatch?
    @State private var error: String?

    private var drafts: [PurchaseDraft] {
        LedgerModules(modules: model.tables.modules).acquisition ? PurchaseDraft.read(model.snapshot) : []
    }

    var body: some View {
        Group {
            if !drafts.isEmpty {
                Button { shown = true } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "tray").foregroundStyle(ObiInk.muted).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                HStack { title; countBadge }
                                VStack(alignment: .leading) { title; countBadge }
                            }
                            Text("Agent 记下的，核对后保存才入账")
                                .obiType(.caption)
                                .foregroundStyle(ObiInk.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").obiType(.control, .semibold)
                            .foregroundStyle(ObiInk.faint).accessibilityHidden(true)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("待确认买入 \(drafts.count) 张")
                .accessibilityHint("Agent 记下的，核对后保存才入账")
                .entryTransition()
            }
        }
        .sheet(isPresented: $shown, onDismiss: resumeEntry) {
            PurchaseDraftsView(model: model, covers: covers, reauthorize: reauthorize)
        }
        .reserveMatchDialog($match, ledger: model) { hit in
            ReserveEntryWorkflow.finish(hit, in: model, saved: {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }, failed: { error = $0 })
        }
        .alert("想要与委托", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) { Button("好", role: .cancel) {} } message: { Text(error ?? "") }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
        .task(id: model.pendingRecordMatchIDs) { resumeEntry() }
        .onChange(of: model.snapshot.cursor) { _, _ in resumeEntry() }
        .ledgerAnimation(value: drafts.count)
        .onChange(of: LedgerModules(modules: model.tables.modules).acquisition) { _, enabled in
            if !enabled { shown = false }
        }
    }

    private var title: some View {
        Text("待确认买入").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
    }

    private var countBadge: some View {
        Text(drafts.count, format: .number)
            .obiType(.caption, .semibold).monospacedDigit()
            .foregroundStyle(ObiInk.text)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .contentTransition(.numericText())
    }

    private func resumeEntry() {
        guard !shown, match == nil else { return }
        match = ReserveEntryWorkflow.resume(in: model)
    }
}
