// 条目状态、编辑、复制检索词和选择现有副本，对照 web/src/forms/{ReservationForms,ReserveItemHead,ReserveCopyQuery,ReserveFound}.tsx。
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
    @State private var showDelete = false
    @State private var writing = false
    @State private var error: String?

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
        return model.snapshot.records.map(Record.init).first { $0.id == id }
    }
    private var waiting: Bool { writing || ReserveQueue.reserve(model) != nil }
    private var candidates: [Record] {
        ReserveRules.stockMatches(in: doc, records: model.snapshot.records.map(Record.init), item: target.item)
    }

    var body: some View {
        ReserveSheet(title: target.isMine ? "想要的专辑" : "预定的专辑",
                     submitTitle: target.item.isLocked ? nil : "保存",
                     canSubmit: !waiting && value.hasName && ReservePresentation.validDeposit(value.deposit),
                     closeTitle: target.item.isLocked ? "关闭" : "取消",
                     submit: { try await submit(.saveItem(target, value)) }) {
            Section {
                ExpandableArtwork(source: record?.cover.map(ArtworkReference.cover), loader: covers,
                                  lastSynced: model.lastSynced, catalogSources: target.item.coverSources,
                                  title: record?.title ?? ReservePresentation.rowTitle(target.item),
                                  found: target.item.status == .found, photoCount: record?.photoCount) {
                    if let record {
                        CopyRowInfo(record: record, amount: LedgerModules(model.snapshot).acquisition
                                    ? record.cost?.formatted(as: .cny) : nil, amountLabel: "成本").entryTransition()
                    } else {
                        ReserveAlbumHeading(item: target.item, grouped: false).entryTransition()
                    }
                }
                Label(ReservePresentation.status(target, record: record), systemImage: statusImage)
                    .contentTransition(.opacity)
                if target.item.recordID != nil && record == nil {
                    Text("关联的专辑已不在库里").foregroundStyle(.secondary).entryTransition()
                }
                if !(record?.title ?? target.item.title).isEmpty {
                    ReserveCopyQuery(text: ReserveRules.query(title: record?.title ?? target.item.title,
                                                             artist: record?.artist ?? target.item.artist))
                }
            }
            if target.item.isUnlinked { intake.entryTransition() }
            fields.disabled(target.item.isLocked)
            if target.item.canUnlink || target.item.canDelete {
                Section {
                    if target.item.canUnlink {
                        Button(ReservePresentation.unlinkLabel(target)) { act(.unlink(target)) }.disabled(waiting)
                    }
                    if target.item.canDelete {
                        Button("删除", role: .destructive) { showDelete = true }.disabled(waiting)
                    }
                }
                .entryTransition()
            }
            if let error { Text(error).foregroundStyle(.secondary).entryTransition() }
        }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: error)
        .confirmationDialog(ReservePresentation.itemConfirmation(target), isPresented: $showDelete,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) { act(.deleteItem(target)) }
            Button("取消", role: .cancel) {}
        }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
        .sheet(isPresented: $picker, onDismiss: completePicker) {
            ReserveCopyPicker(target: target, records: candidates, model: model, covers: covers,
                              revision: revision, linked: { afterPicker = .linked },
                              addRecord: { afterPicker = .addRecord; picker = false })
        }
    }

    private enum PickerOutcome { case linked, addRecord }

    private func completePicker() {
        let outcome = afterPicker
        afterPicker = nil
        if outcome == .linked { dismiss() }
        if outcome == .addRecord { addRecord() }
    }

    private var statusImage: String {
        if target.item.isLocked { return "shippingbox" }
        if record?.status == .transit { return "airplane" }
        return target.item.canMarkFound ? "circle" : "checkmark.circle"
    }

    private var intake: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if let title = ReservePresentation.pendingIntakeTitle(target) {
                    Text(title).font(.headline)
                    Text("到手后扫条码定版本，保存后就关联上")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button("扫码入库", systemImage: "barcode.viewfinder") {
                    if candidates.isEmpty { addRecord() } else { picker = true }
                }
                .buttonStyle(.borderedProminent)
                .disabled(waiting)
            }
        }
    }

    private var fields: some View {
        Section {
            if target.item.canEditCredits {
                ReserveInputRow(title: "专辑名", value: $value.title, prompt: "填写")
                ReserveInputRow(title: "艺人", value: $value.artist, prompt: "填写")
            }
            ReserveInputRow(title: "版本要求", value: $value.requirement, prompt: "选填，如初回限定")
            if !target.isMine {
                ReserveDepositRow(title: target.item.isLocked ? "定金 · 已抵扣" : "定金", value: $value.deposit)
            }
            ReserveInputRow(title: "备注", value: $value.note, prompt: "选填", axis: .vertical)
        }
    }

    private func submit(_ action: ReserveAction) async throws {
        try await ReserveQueue.enqueue(model, action, revision: revision)
    }

    private func act(_ action: ReserveAction) {
        guard !waiting else { return }
        writing = true
        Task {
            defer { writing = false }
            do { try await submit(action); dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct ReserveCopyQuery: View {
    let text: String
    @State private var copied = 0
    @State private var active = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            active = true
            copied += 1
            AccessibilityNotification.Announcement("已复制").post()
        } label: {
            HStack {
                Text(text).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Image(systemName: active ? "checkmark" : "doc.on.doc")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            }
        }
        .accessibilityLabel("复制检索词：\(text)")
        .accessibilityValue(active ? "已复制" : "")
        .sensoryFeedback(.success, trigger: copied)
        .ledgerAnimation(value: active)
        .task(id: copied) {
            guard copied > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(1600)); active = false }
            catch { return }
        }
    }
}
