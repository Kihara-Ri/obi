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
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var channel = ""
    @State private var url = ""
    @State private var customizing = false
    @State private var initialChannel = ""
    @State private var initialized = false

    var body: some View {
        let records = ShipmentReadModel(snapshot: ledger.snapshot).records(withIDs: ids)
        let choices = ListingChannels.suggestions(in: ledger.snapshot)
        let draft = ListingEdit(channel: channel, url: url)
        let dirty = editing.map { draft.differs(from: $0) } ?? (channel != initialChannel)
        let trading = LedgerModules(modules: ledger.tables.modules).trading
        let available = ListingAvailability(records: records, snapshot: ledger.snapshot)
        let hasQueued = ids.contains { id in
            ListingPresentation.blocksAction(ListingPresentation.operations(ledger.pending, id: id), busy: false)
        }
        let eligible = editing == nil ? available.canList(ids) : dirty
        let choicesShown = choices + (customizing || channel.isEmpty || choices.contains(channel) ? [] : [channel])
        FlowPanel(title: ListingPresentation.title(count: ids.count, editing: editing != nil),
                  submitTitle: editing == nil ? "确认上架" : "保存",
                  canSubmit: initialized && records.count == ids.count && trading && eligible && !hasQueued,
                  edited: dirty, ledger: ledger, request: {
            if let editing { return try FlowPayload.editListing(record: editing, draft: draft) }
            return try FlowPayload.markListed(records: records, channel: draft.channel)
        }, onQueued: {
            if editing == nil, let saved = draft.channel.whenFilled { rememberedChannel = saved }
            onQueue()
        }) {
            Section {
                LabeledContent {
                    ObiWrap {
                        ForEach(choicesShown, id: \.self) { name in
                            Button(name) { pick(name) }
                                .buttonStyle(ObiChipStyle(on: channel == name && !customizing)).entryTransition()
                        }
                        Button("＋") { customize(choices) }.buttonStyle(ObiChipStyle(on: customizing))
                            .accessibilityLabel("自定义平台")
                    }
                } label: { Text("平台") }
                    .ledgerAnimation(value: choicesShown)
                if customizing {
                    TradeTextField(title: "其他平台", prompt: "输入平台名称", value: channel, focusOnOpen: true) { channel = $0 }.entryTransition()
                }
                if editing != nil {
                    TradeTextField(title: "商品链接", prompt: "选填", value: url) { url = $0 }
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never)
                }
            } header: {
                if records.count == 1 { FlowAlbums(records: editing.map { [$0] } ?? records).obiFormMargin(bottom: 12) }
            } footer: {
                if records.count > 1 { FlowAlbums(records: records).obiFormMargin(top: 16) }
            }
        }
        .obiEditPanel(height: records.count > 1 ? nil : editing == nil ? 0.42 : 0.48)
        .onAppear {
            guard !initialized else { return }
            let original = editing.map(ListingEdit.init)
            initialChannel = original?.channel ?? rememberedChannel
            channel = initialChannel
            url = original?.url ?? ""
            initialized = true
        }
        .ledgerAnimation(value: records)
    }

    private func pick(_ name: String) {
        ObiHaptics.selection(from: channel, to: name)
        animate { channel = name; customizing = false }
    }

    private func customize(_ choices: [String]) {
        animate {
            if !customizing, choices.contains(channel) { channel = "" }
            else if customizing, channel.isEmpty { channel = initialChannel }
            customizing.toggle()
        }
    }

    // 输入行是列表里的单独一行，增减要用显式动画。
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }
}
