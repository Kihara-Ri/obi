// 运输表单共用原生字段，顺序对照 web/src/forms/shipShared.tsx、ShipForm.tsx、ShipmentEditForm.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct FlowDateField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        LabeledContent {
            DatePicker(title, selection: Binding(
                get: { FlowDay.pickerDate(text) ?? .now },
                set: { text = FlowDay.today(now: $0) }
            ), displayedComponents: .date).labelsHidden().obiCompactPicker()
        } label: { Text(title).accessibilityHidden(true) }
    }
}

struct ShipmentFields: View {
    @Binding var draft: ShipmentDraft
    let rateLine: String?

    private func charge(_ label: String, _ field: ShipmentDraft.AmountField, _ unit: Currency, _ value: String) -> some View {
        LabeledContent(label) {
            ExchangeAmount(title: label, value: Binding(get: { value }, set: { draft.setAmount($0, field: field) }),
                           target: unit, direct: Binding(get: { unit }, set: { next in
                switch field {
                case .cost:
                    draft.packingUnit = draft.packingCurrency
                    draft.switchCurrency(to: next)
                case .duty: draft.dutyCurrency = next
                case .packing: draft.packingUnit = next
                }
                if field != .cost { draft.setAmount(value, field: field) }
            }), placeholder: unit == .cny ? "0.00" : "0")
        }
    }

    var body: some View {
        Section {
            Picker("运输方式", selection: $draft.method) {
                if draft.method.isEmpty { Text("请选择").tag("") }
                ForEach(ShipmentMethod.options(current: draft.method), id: \.value) { method in
                    Text(method.label).tag(method.value)
                }
            }
            .obiMenuRow("运输方式")
            FlowDateField(title: "发货日期", text: $draft.date)
            charge("运费", .cost, draft.currency, draft.cost)
            charge("打包费", .packing, draft.packingCurrency, draft.packing)
            charge("关税", .duty, draft.dutyCurrency, draft.duty)
            if let rateLine {
                Text(rateLine).obiType(.control).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .entryTransition()
            }
            TextField("备注", text: $draft.note, axis: .vertical)
                .lineLimit(1...5)
        }
        .ledgerAnimation(value: rateLine)
        .ledgerAnimation(value: draft.currency)
        .ledgerAnimation(value: draft.note)
    }
}

struct FlowCopyTitle: View {
    let record: Record

    var body: some View {
        VStack(alignment: .leading) {
            Text(record.title?.whenFilled ?? "未命名专辑")
            if let artist = record.artist?.whenFilled {
                Text(artist).obiType(.control).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
    }
}

struct ShipmentQuoteTask: Equatable {
    let date: String?
    let available: Bool

    @MainActor init(date: String?, ledger: LedgerModel) {
        self.date = date
        switch ledger.phase {
        case .offline, .needsLogin: available = false
        default: available = ledger.apiClient != nil
        }
    }
}
