// 条目状态、编辑、底部操作和选择现有副本，对照 web/src/forms/{ReservationForms,ReserveFound}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct ReserveItemForm: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let revision: Int
    let target: ReserveTarget
    let addRecord: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var value: ReserveAlbumInput
    @State private var picker = false
    @State private var afterPicker: PickerOutcome?

    init(model: LedgerModel, covers: CoverLoader?, revision: Int, target: ReserveTarget, addRecord: @escaping () -> Void) {
        self.model = model
        self.covers = covers
        self.revision = revision
        self.target = target
        self.addRecord = addRecord
        _value = State(initialValue: ReserveAlbumInput(target.item))
    }

    private var doc: ReserveLedger { ReserveLedger(model.snapshot) }
    private var record: Record? {
        guard let id = target.item.recordID else { return nil }
        return model.tables.firstCopy(matching: id)
    }
    private var waiting: Bool { ReserveQueue.reserve(model) != nil }
    private var candidates: [Record] {
        ReserveRules.stockMatches(in: doc, records: model.tables.copies, item: target.item)
    }

    var body: some View {
        ReserveSheet(title: target.isMine ? "想要的专辑" : "预定的专辑",
                     submitTitle: target.item.isLocked ? nil : "保存",
                     canSubmit: !waiting && value.hasName
                        && [value.deposit, value.price, value.postage, value.packing].allSatisfy(ReservePresentation.validDeposit),
                     closeTitle: target.item.isLocked ? "关闭" : "取消",
                     edited: value != ReserveAlbumInput(target.item), height: 0.72,
                     submit: { try await submit(.saveItem(target, value)) }, extra: { perform in
            if target.item.canDelete {
                ReserveDeleteButton(message: ReservePresentation.itemConfirmation(target)) {
                    perform { try await submit(.deleteItem(target)) }
                }
                .disabled(waiting)
            }
            if target.item.canUnlink {
                Button(ReservePresentation.unlinkLabel(target)) { perform { try await submit(.unlink(target)) } }
                    .disabled(waiting)
            }
        }, fields: {
            if !target.isMine {
                ReserveProfitSections(item: target.item, record: record, sales: model.tables.sales,
                                      showsProfit: LedgerModules(modules: model.tables.modules).acquisition, value: $value) { header }
            }
            Section { fields.disabled(target.item.isLocked) } header: {
                if target.isMine { header }
            }
        })
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: value.price)
        .sheet(isPresented: $picker, onDismiss: completePicker) {
            ReserveCopyPicker(target: target, records: candidates, model: model, covers: covers,
                              revision: revision, linked: { afterPicker = .linked },
                              addRecord: { afterPicker = .addRecord; picker = false })
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ReserveItemHead(target: target, record: record, covers: covers, lastSynced: model.lastSynced,
                            showsCost: LedgerModules(modules: model.tables.modules).acquisition)
            if target.item.recordID != nil && record == nil {
                ReserveHint("关联的专辑已不在库里").entryTransition()
            }
            if let title = ReservePresentation.pendingIntakeTitle(target) { intake(title).entryTransition() }
        }
        .obiFormMargin(bottom: 14)
    }

    private enum PickerOutcome { case linked, addRecord }

    private func completePicker() {
        let outcome = afterPicker
        afterPicker = nil
        if outcome == .linked { dismiss() }
        if outcome == .addRecord { addRecord() }
    }

    private func intake(_ title: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).obiType(.control, .semibold).foregroundStyle(ObiInk.green)
                Text("到手后扫条码定版本，保存后就关联上").obiType(.caption).foregroundStyle(ObiInk.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if candidates.isEmpty { addRecord() } else { picker = true }
            } label: {
                Label("扫码入库", icon: "barcode.viewfinder", size: 18).labelStyle(.titleAndIcon)
                    .obiType(.control, .semibold).foregroundStyle(ObiInk.black).fixedSize()
                    .padding(.horizontal, 12).frame(minHeight: 40)
                    .background(ObiInk.yellow, in: .rect(cornerRadius: 10))
            }
            .buttonStyle(.plain).disabled(waiting)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).obiPanel(fill: ObiInk.page)
    }

    @ViewBuilder private var fields: some View {
        if target.item.canEditCredits {
            ReserveInputRow(title: "专辑名", value: $value.title)
            ReserveInputRow(title: "艺人", value: $value.artist)
        }
        ReserveInputRow(title: "版本要求", value: $value.requirement, prompt: "选填，如初回限定")
        ReserveInputRow(title: "备注", value: $value.note, prompt: "选填", axis: .vertical)
    }

    private func submit(_ action: ReserveAction) async throws {
        try await ReserveQueue.enqueue(model, action, revision: revision)
    }
}
