// 单张、批量及编辑共用平台登记，对照 web/src/forms/ListingForm.tsx、pages/BulkBar.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct BulkListingView: View {
    let ledger: LedgerModel
    let ids: [String]
    var editing: Record? = nil
    let onQueue: () -> Void

    @AppStorage("listingChannel") private var rememberedChannel = "闲鱼"
    @Environment(\.dismiss) private var dismiss
    @State private var channel = ""
    @State private var url = ""
    @State private var customizing = false
    @State private var initialChannel = ""
    @State private var initialized = false
    @State private var submission = FlowSubmission()

    private enum Platform: Hashable { case saved(String), custom }

    var body: some View {
        let records = ShipmentReadModel(snapshot: ledger.snapshot).records(withIDs: ids)
        let choices = ListingChannels.suggestions(in: ledger.snapshot)
        let draft = ListingEdit(channel: channel, url: url)
        let dirty = editing.map { draft.differs(from: $0) } ?? (channel != initialChannel)
        let trading = LedgerModules(ledger.snapshot).trading
        let available = ListingAvailability(records: records, snapshot: ledger.snapshot)
        let hasQueued = ids.contains { id in
            ListingPresentation.blocksAction(ListingPresentation.operations(ledger.pending, id: id), busy: false)
        }
        let eligible = editing == nil ? available.canList(ids) : dirty
        ObiForm {
            if records.count == 1 { ShipmentCopyTitles(records: editing.map { [$0] } ?? records) }
            Section {
                platformPicker(choices)
                if customizing {
                    TextField("其他平台", text: $channel, prompt: Text("输入平台名称"))
                        .entryTransition()
                }
            }
            if editing != nil {
                Section {
                    TextField("商品链接", text: $url, prompt: Text("选填"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: { ObiSectionTitle(text: "商品链接") }
            }
            if records.count > 1 { ShipmentCopyTitles(records: records) }
        }
        .navigationTitle(ListingPresentation.title(count: ids.count, editing: editing != nil))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !initialized else { return }
            let original = editing.map(ListingEdit.init)
            initialChannel = original?.channel ?? rememberedChannel
            channel = initialChannel
            url = original?.url ?? ""
            initialized = true
        }
        .ledgerAnimation(value: customizing)
        .ledgerAnimation(value: choices)
        .ledgerAnimation(value: records)
        .flowToolbar(title: editing == nil ? "确认上架" : "保存",
                     disabled: !initialized || records.count != ids.count || !trading || !eligible || hasQueued,
                     submission: submission, dirty: dirty, cancel: { dismiss() }) {
            Task { await save(records: records, draft: draft) }
        }
    }

    private func platformPicker(_ choices: [String]) -> some View {
        Picker("平台", selection: Binding(
            get: { customizing ? .custom : .saved(channel) },
            set: { (choice: Platform) in
                switch choice {
                case .saved(let name):
                    channel = name
                    customizing = false
                case .custom:
                    if choices.contains(channel) { channel = "" }
                    customizing = true
                }
            }
        )) {
            ForEach(choices, id: \.self) { Text($0).tag(Platform.saved($0)) }
            if !customizing && !choices.contains(channel) {
                Text(channel.whenFilled ?? "未记录").tag(Platform.saved(channel))
            }
            Text("自定义平台").tag(Platform.custom)
        }
        .obiMenuRow("平台")
    }

    private func save(records: [Record], draft: ListingEdit) async {
        let queued = await submission.send({
            if let editing { return try FlowPayload.editListing(record: editing, draft: draft) }
            return try FlowPayload.markListed(records: records, channel: draft.channel)
        }, to: ledger)
        if queued {
            if editing == nil, let saved = draft.channel.whenFilled { rememberedChannel = saved }
            onQueue()
            dismiss()
        }
    }
}
