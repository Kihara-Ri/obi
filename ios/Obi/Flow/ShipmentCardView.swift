// 包裹动作与历史批次详情，对照 web/src/pages/ShipmentCard.tsx、ShipmentDrawer.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipmentCardView: View {
    let shipment: Shipment
    private let detail: Bool
    let ledger: LedgerModel
    let covers: CoverLoader?
    private let focus: CopyLink?
    private let pulse: Bool
    @State private var sheet: ShipmentSheet?
    @State private var cancelling = false
    @State private var submission = FlowSubmission()

    init(shipment: Shipment, ledger: LedgerModel, covers: CoverLoader?, expanded: Bool = false,
         focus: CopyLink? = nil, pulse: Bool = false) {
        self.shipment = shipment
        detail = expanded
        self.ledger = ledger
        self.covers = covers
        self.focus = focus
        self.pulse = pulse
    }

    var body: some View {
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let copies = read.copies(in: shipment)
        let info = ShipmentPresentation(shipment)
        if let id = shipment.id, LedgerModules(modules: ledger.tables.modules).circulation {
            let operations = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/shipment-update",
                                                                                      "/api/shipment-action"], id: id)
            let rollback = FlowQueuePresentation.operations(operations, paths: ["/api/shipment-action"],
                                                            action: "undo_arrive")
            let rejection = FlowQueuePresentation.rejection(rollback)
            VStack(alignment: .leading, spacing: 8) {
                ShipmentFacts(info: info, status: info.status(days: read.daysInTransit(shipment)), copies: copies)
                actions(read.cardActions(for: shipment), waiting: operations.contains { $0.state == .waiting })
                if let rejection, shipment.status == "arrived" {
                    Button("还不能回滚签收", systemImage: "exclamationmark.triangle") {
                        sheet = .blockers(rejection)
                    }
                    .buttonStyle(.borderless)
                    .entryTransition()
                    .accessibilityHint("查看原因")
                }
                if !copies.isEmpty {
                    ShipmentStack(copies: copies, iconOnly: shipment.status != "arrived", covers: covers,
                                  lastSynced: ledger.lastSynced, expanded: detail, focus: focus, pulse: pulse, allRecords: ledger.tables.copies)
                }
            }
            .obiType(.control)
            .padding(.horizontal, 15).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading).obiPanel(14)
            .opacity(shipment.status == "arrived" && !detail ? 0.82 : 1)
            .shelfInset(14)
            .modifier(ShipmentCardPresentation(sheet: $sheet, cancelling: $cancelling, submission: submission,
                                                shipment: shipment, read: read, ledger: ledger, covers: covers, id: id))
            .entryTransition()
            FlowQueueStatus(ledger: ledger, operations: operations)
                .ledgerAnimation(value: operations)
        }
    }

    @ViewBuilder private func actions(_ actions: [ShipmentReadModel.CardAction], waiting: Bool) -> some View {
        if !actions.isEmpty {
            FitRow(gap: 7, lineGap: 8, stretch: true) { actionControls(actions, waiting: waiting) }
            .entryTransition()
            .ledgerAnimation(value: actions)
        }
    }

    @ViewBuilder private func actionControls(_ actions: [ShipmentReadModel.CardAction], waiting: Bool) -> some View {
        ForEach(actions, id: \.self) { action in
            Button { ObiHaptics.tick(); open(action) } label: {
                Text(action.label).obiType(.control, action == .arrive ? .semibold : .medium).fixedSize()
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(action == .arrive ? ObiInk.black : action == .cancel ? ObiInk.muted : ObiInk.text)
                    .background(action == .arrive ? ObiInk.yellow : action == .cancel ? Color.clear : ObiInk.track,
                                in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        if action == .edit || action == .labels {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(ObiInk.line)
                        }
                    }
            }
                .buttonStyle(.plain)
                .accessibilityLabel(action == .labels ? "打印标签" : action.label)
                .disabled((waiting || submission.busy) && action != .labels)
        }
    }

    private func open(_ action: ShipmentReadModel.CardAction) {
        switch action {
        case .arrive: sheet = .confirm(.arrive)
        case .edit: sheet = .edit
        case .labels: sheet = .labels
        case .cancel: cancelling = true
        case .undoArrival: sheet = .confirm(.undoArrival)
        }
    }

}

private struct ShipmentCardPresentation: ViewModifier {
    @Binding var sheet: ShipmentSheet?
    @Binding var cancelling: Bool
    let submission: FlowSubmission
    let shipment: Shipment
    let read: ShipmentReadModel
    let ledger: LedgerModel
    let covers: CoverLoader?
    let id: String

    func body(content: Content) -> some View {
        content
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .edit: ShipmentEditView(ledger: ledger, shipment: shipment)
                case .labels: ShipmentLabelView(shipment: shipment, read: read)
                case .confirm(let action):
                    ShipmentConfirmationView(action: action, shipmentID: id, ledger: ledger, covers: covers)
                case .blockers(let message):
                    ShipmentConfirmationView(action: .undoArrival, shipmentID: id, ledger: ledger, covers: covers,
                                             rejection: message)
                }
            }
            .confirmationDialog(ShipmentConfirmation.cancel.title, isPresented: $cancelling, titleVisibility: .visible) {
                Button("确认", role: .destructive) {
                    guard ShipmentReadModel(snapshot: ledger.snapshot).shipment(id: id)?.status == "transit" else { return }
                    Task { _ = await submission.send({ try FlowPayload.cancelShipment(id: id) }, to: ledger) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(ShipmentConfirmation.cancel.message(count: ShipmentPresentation(shipment).count))
            }
            .flowFeedback(submission)
    }
}

private enum ShipmentSheet: Identifiable {
    case edit, labels, confirm(ShipmentConfirmation), blockers(String)

    var id: String {
        switch self {
        case .edit: "edit"
        case .labels: "labels"
        case .confirm(let action): action.rawValue
        case .blockers: "blockers"
        }
    }
}

struct ShipmentDetailView: View {
    let id: String
    let ledger: LedgerModel
    let covers: CoverLoader?
    var focus: CopyLink? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var didLocate = false
    @State private var pulse = false

    var body: some View {
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let shipment = read.shipment(id: id)
        let target = focus.flatMap { wanted in
            shipment.map { read.copies(in: $0) }.flatMap { copies in
                copies.contains { $0.record.id.map(CopyLink.init) == wanted } ? wanted : nil
            }
        }
        ScrollViewReader { scroll in
            ObiDetailPage(title: "运输批次") {
                if let shipment {
                    ShipmentCardView(shipment: shipment, ledger: ledger, covers: covers, expanded: true,
                                     focus: target, pulse: pulse).entryTransition()
                } else {
                    ContentUnavailableView("这批运输已不存在。", image: WebIcon.box.rawValue).entryTransition()
                }
            }
            .refreshable { await ledger.refresh() }
            .ledgerAnimation(value: shipment)
            .task(id: target) {
                guard let target, !didLocate else { return }
                // Give the system navigation push and the initially expanded layout time
                // to settle. Never retry after a return or a normal data refresh.
                do {
                    try await Task.sleep(for: .milliseconds(reduced ? 50 : 400))
                    try Task.checkCancellation()
                    didLocate = true
                    withAnimation(reduced ? nil : .smooth(duration: 0.48)) {
                        scroll.scrollTo(target, anchor: .center)
                        pulse = !reduced
                    }
                    try await Task.sleep(for: .milliseconds(1800))
                    withAnimation(reduced ? nil : .easeOut(duration: 0.55)) { pulse = false }
                } catch { pulse = false }
            }
        }
    }
}
