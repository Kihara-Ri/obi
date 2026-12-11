// 运输表单共用原生字段，顺序对照 web/src/forms/shipShared.tsx、ShipForm.tsx、ShipmentEditForm.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct FlowDateField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { FlowDay.pickerDate(text) ?? .now },
            set: { text = FlowDay.today(now: $0) }
        ), displayedComponents: .date)
    }
}

struct ShipmentFields: View {
    @Binding var draft: ShipmentDraft
    let rateLine: String?

    private enum AmountInput: Hashable { case freight, packing }

    @FocusState private var amountInput: AmountInput?
    @State private var freight = ""
    @State private var packing = ""

    var body: some View {
        Section {
            Picker("运输方式", selection: $draft.method) {
                if draft.method.isEmpty { Text("请选择").tag("") }
                ForEach(ShipmentMethod.options(current: draft.method), id: \.value) { method in
                    Text(method.label).tag(method.value)
                }
            }
            FlowDateField(title: "发货日期", text: $draft.date)
            LabeledContent {
                TextField("运费", text: $freight, prompt: Text(draft.currency == .jpy ? "0" : "0.00"))
                    .keyboardType(draft.currency == .jpy ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($amountInput, equals: .freight)
                    .onChange(of: freight) { _, value in draft.setAmount(value, field: .cost) }
            } label: { Text("运费") }
            Picker("币种", selection: Binding(
                get: { draft.currency },
                set: { currency in
                    draft.switchCurrency(to: currency)
                    freight = draft.cost
                    packing = draft.packing
                }
            )) {
                Text("円").tag(Currency.jpy)
                Text("元").tag(Currency.cny)
            }
            .pickerStyle(.segmented)
            LabeledContent {
                HStack(spacing: 4) {
                    TextField("打包费", text: $packing, prompt: Text("0"))
                        .keyboardType(draft.currency == .jpy ? .numberPad : .decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($amountInput, equals: .packing)
                        .onChange(of: packing) { _, value in draft.setAmount(value, field: .packing) }
                    Text(draft.currency == .jpy ? "円" : "元").foregroundStyle(.secondary)
                }
            } label: { Text("打包费") }
            if let rateLine {
                Text(rateLine).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .entryTransition()
            }
            TextField("备注", text: $draft.note, axis: .vertical)
                .lineLimit(1...5)
        }
        .onAppear {
            freight = draft.cost
            packing = draft.packing
        }
        .onChange(of: amountInput) { previous, _ in
            if previous == .freight { freight = draft.cost }
            if previous == .packing { packing = draft.packing }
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
                Text(artist).font(.footnote).foregroundStyle(.secondary)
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
