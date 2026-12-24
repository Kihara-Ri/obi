// 运输表单共用原生字段，顺序对照 web/src/forms/shipShared.tsx、ShipForm.tsx、ShipmentEditForm.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipmentFields<Lead: View, Note: View>: View {
    @Binding var draft: ShipmentDraft
    let rateLine: String?
    /// 行组上方的说明和专辑，备注下方的预览框。
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let note: () -> Note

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
            ObiDateChips(title: "发货日期", day: $draft.date)
            charge("运费", .cost, draft.currency, draft.cost)
            charge("打包费", .packing, draft.packingCurrency, draft.packing)
            charge("关税", .duty, draft.dutyCurrency, draft.duty)
        } header: { lead() } footer: {
            if let rateLine {
                Text(rateLine).obiType(.filter).foregroundStyle(ObiInk.muted).monospacedDigit().contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true).dashedNote(vertical: 7)
                    .obiFormMargin(top: 10).entryTransition()
            }
        }
        Section {
            TradeTextField(title: "备注", prompt: "选填", value: draft.note, multiline: true) { draft.note = $0 }
        } footer: { note().obiFormMargin(top: 12) }
        .ledgerAnimation(value: rateLine)
        .ledgerAnimation(value: draft.currency)
        .ledgerAnimation(value: draft.note)
    }
}

/// 面板里不进卡片的说明句。
struct ShipmentNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true).ledgerAnimation(value: text)
    }
}

extension ShipmentFields where Lead == EmptyView, Note == EmptyView {
    init(draft: Binding<ShipmentDraft>, rateLine: String?) {
        self.init(draft: draft, rateLine: rateLine, lead: { EmptyView() }, note: { EmptyView() })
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
