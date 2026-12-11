// 批量条共用平台登记，对照 web/src/forms/ListingForm.tsx、pages/BulkBar.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct BulkListingView: View {
    let ledger: LedgerModel
    let ids: [String]
    let onQueue: () -> Void

    @AppStorage("listingChannel") private var rememberedChannel = "闲鱼"
    @Environment(\.dismiss) private var dismiss
    @State private var channel = ""
    @State private var customizing = false
    @State private var submission = FlowSubmission()

    var body: some View {
        let records = ShipmentReadModel(snapshot: ledger.snapshot).records(withIDs: ids)
        let choices = ListingChannels.suggestions(in: ledger.snapshot)
        Form {
            if records.count == 1 { ShipmentCopyTitles(records: records) }
            Section("平台") {
                Picker("平台", selection: Binding(
                    get: { customizing ? nil : channel },
                    set: { choice in
                        customizing = choice == nil
                        if let choice { channel = choice }
                    }
                )) {
                    ForEach(choices, id: \.self) { Text($0).tag(Optional($0)) }
                    Text("自定义平台").tag(String?.none)
                }
                if customizing {
                    TextField("其他平台", text: $channel).entryTransition()
                }
            }
            if records.count > 1 { ShipmentCopyTitles(records: records) }
        }
        .navigationTitle(ids.count > 1 ? "批量上架" : "标记上架")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            channel = rememberedChannel
            customizing = !choices.contains(channel)
        }
        .ledgerAnimation(value: customizing)
        .ledgerAnimation(value: records)
        .flowToolbar(title: "确认上架", disabled: records.count != ids.count ||
                     !LedgerModules(ledger.snapshot).trading, submission: submission, cancel: { dismiss() }) {
            Task {
                if await submission.send({ try FlowPayload.markListed(records: records, channel: channel) }, to: ledger) {
                    if let saved = channel.whenFilled { rememberedChannel = saved }
                    onQueue()
                    dismiss()
                }
            }
        }
    }
}
