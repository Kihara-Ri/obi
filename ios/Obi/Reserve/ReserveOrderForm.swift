// 新委托、改委托和多张添加共用原生表单，对照 web/src/forms/{ReservationOrderForm,ReserveAlbums,ReserveDeposit}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

enum ReserveOrderMode {
    case addMine, add(ReservePerson, ReserveOrder), new(ReservePerson?), edit(ReservePerson, ReserveOrder)

    var title: String {
        switch self {
        case .addMine: "添加想要的专辑"
        case .add(let person, _): "\(person.name) 要的专辑"
        case .new(let person): person.map { "\($0.name) · 新委托" } ?? "新委托"
        case .edit: "编辑委托"
        }
    }

    var order: ReserveOrder? {
        if case .edit(_, let order) = self { order } else { nil }
    }
}

struct ReserveOrderForm: View {
    let model: LedgerModel
    let revision: Int
    let mode: ReserveOrderMode
    @State private var orderInput: ReserveOrderInput
    @State private var customerName = ""
    @State private var newTitle: UUID?
    @State private var albums: [ReserveManualRow] = []
    @State private var selection = ReserveCatalogSelection()

    init(model: LedgerModel, revision: Int, mode: ReserveOrderMode) {
        self.model = model
        self.revision = revision
        self.mode = mode
        _orderInput = State(initialValue: ReserveOrderInput(mode.order))
    }

    private var storedOrder: ReserveOrder? { mode.order }
    private var customer: ReserveCustomer { .named(customerName) }
    private var albumInputs: [ReserveAlbumInput] { selection.inputs(manual: albums.map(\.input)) }
    private var waiting: Bool { ReserveQueue.reserve(model) != nil }
    private var submitTitle: String {
        switch mode {
        case .edit: "保存"
        case .new: "添加"
        case .addMine, .add: albumInputs.isEmpty ? "添加" : "添加 \(albumInputs.count) 张"
        }
    }

    private var canSubmit: Bool {
        guard !waiting else { return false }
        switch mode {
        case .edit:
            return ReservePresentation.validDeposit(orderInput.legacy)
                && orderInput.deposits.values.allSatisfy(ReservePresentation.validDeposit)
        case .new(let person):
            return (person != nil || customer.isValid) && validAlbums
        case .addMine, .add:
            return validAlbums
        }
    }

    private var validAlbums: Bool {
        !albumInputs.isEmpty && albumInputs.allSatisfy { ReservePresentation.validDeposit($0.deposit) }
    }

    private var edited: Bool {
        orderInput != ReserveOrderInput(storedOrder) || !customerName.isEmpty || !albumInputs.isEmpty || !albums.isEmpty
    }

    var body: some View {
        ReserveSheet(title: mode.title, submitTitle: submitTitle, canSubmit: canSubmit, edited: edited,
                     submit: submit, extra: { perform in
            if case .edit(let person, let order) = mode, order.canDelete {
                ReserveDeleteButton(message: ReservePresentation.orderConfirmation(order)) {
                    perform { try await enqueue(.deleteOrder(personID: person.id, orderID: order.id)) }
                }
                .disabled(waiting)
            }
        }, fields: {
            switch mode {
            case .new(let person):
                metadata(asksCustomer: person == nil)
                albumFields(withDeposit: true)
            case .edit(_, let order):
                metadata(asksCustomer: false)
                ReserveOrderDeposits(items: order.items, legacy: Decimal(string: orderInput.legacy) ?? 0,
                                     values: $orderInput.deposits, model: model)
            case .addMine:
                albumFields(withDeposit: false, reminder: "在想要清单里")
            case .add(let person, _):
                albumFields(withDeposit: true, reminder: "\(person.name)预定了这张")
            }
        })
        .ledgerAnimation(value: albums.map(\.id))
        .ledgerAnimation(value: selection.picks.map(\.id))
    }

    @ViewBuilder private func albumFields(withDeposit: Bool, reminder: String? = nil) -> some View {
        let deposits = withDeposit ? selection.picks.map(\.deposit) + albums.map(\.input.deposit) : []
        Section {
            ReserveSelectedAlbums(selection: $selection, model: model, withDeposit: withDeposit)
        } header: {
            ReserveDepositBadges(title: "要找的专辑", values: deposits, count: selection.picks.count + albums.count)
                .obiFormMargin(bottom: 6)
        }
        ReserveCatalogSearch(model: model, selection: $selection)
        ReserveManualAlbums(rows: $albums, newTitle: $newTitle, withDeposit: withDeposit)
        Section {} header: {
            VStack(alignment: .leading, spacing: 14) {
                ReserveManualButton {
                    let row = ReserveManualRow()
                    newTitle = row.id
                    albums.append(row)
                }
                if let reminder {
                    TagLines(gap: 6, centered: true) {
                        Label("入库对上时提醒", icon: .web(.bell), size: 14).obiType(.caption).foregroundStyle(ObiInk.muted)
                        ReserveBadge(text: reminder)
                    }
                }
            }
            .obiFormMargin()
        }
    }

    private func metadata(asksCustomer: Bool) -> some View {
        Section {
            if asksCustomer { ReserveCustomerField(name: $customerName, people: ReserveLedger(model.snapshot).customers) }
            ReserveDueField(day: $orderInput.due)
            if let order = storedOrder, order.showsLegacy {
                if order.depositSaleID != nil {
                    LabeledContent("整次定金（旧）", value: order.legacyDeposit?.formatted(as: .cny) ?? "—")
                } else {
                    ReserveDepositRow(title: "整次定金（旧）", value: $orderInput.legacy)
                }
            }
            ReserveInputRow(title: "备注", value: $orderInput.note, prompt: "选填", axis: .vertical)
        } footer: {
            if let order = storedOrder, order.showsLegacy {
                ReserveHint(order.depositSaleID != nil ? "已在交付时抵扣" : "旧版整次定金：分到每张后清空").obiFormMargin(top: 10)
            }
        }
    }

    private func submit() async throws {
        let action: ReserveAction
        switch mode {
        case .addMine:
            action = .addItems(personID: ReserveLedger.mineID, orderID: ReserveLedger.mineID, albumInputs)
        case .add(let person, let order):
            action = .addItems(personID: person.id, orderID: order.id, albumInputs)
        case .new(let person):
            action = .newOrder(person.map { .existing($0.id) } ?? customer, orderInput, albumInputs)
        case .edit(let person, let order):
            action = .saveOrder(personID: person.id, orderID: order.id, orderInput)
        }
        try await enqueue(action)
    }

    private func enqueue(_ action: ReserveAction) async throws {
        try await ReserveQueue.enqueue(model, action, revision: revision)
    }
}
