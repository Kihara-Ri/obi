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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.coverLoader) private var covers
    @State private var orderInput: ReserveOrderInput
    @State private var customerName = ""
    @State private var customerID: String?
    @State private var albums: [ReserveManualRow] = []
    @State private var selection = ReserveCatalogSelection()
    @State private var showDelete = false
    @State private var deleting = false
    @State private var error: String?

    init(model: LedgerModel, revision: Int, mode: ReserveOrderMode) {
        self.model = model
        self.revision = revision
        self.mode = mode
        _orderInput = State(initialValue: ReserveOrderInput(mode.order))
    }

    private var storedOrder: ReserveOrder? { mode.order }
    private var customer: ReserveCustomer { customerID.map(ReserveCustomer.existing) ?? .named(customerName) }
    private var albumInputs: [ReserveAlbumInput] { selection.inputs(manual: albums.map(\.input)) }
    private var waiting: Bool { deleting || ReserveQueue.reserve(model) != nil }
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

    var body: some View {
        ReserveSheet(title: mode.title, submitTitle: submitTitle, canSubmit: canSubmit, submit: submit) {
            switch mode {
            case .new(let person):
                if person == nil { customerFields }
                metadata
                albumFields(withDeposit: true)
            case .edit(_, let order):
                metadata
                Section(title: "每张定金") {
                    ReserveGroupedRows(items: order.items) { item, grouped in
                        let record = item.recordID.flatMap { id in model.snapshot.records.lazy.map(Record.init).first { $0.id == id } }
                        ExpandableArtwork(source: record?.cover.map(ArtworkReference.cover), loader: covers,
                                          lastSynced: model.lastSynced, catalogSources: item.coverSources,
                                          title: ReservePresentation.rowTitle(item), side: 44) {
                            Text(grouped ? ReservePresentation.rowTitle(item) : item.label)
                        }
                        if item.isLocked {
                            Label("已交付 · 已抵扣", systemImage: "checkmark")
                            if let deposit = item.deposit { TradeValue("定金", deposit.formatted(as: .cny)) }
                        } else {
                            ReserveDepositRow(value: Binding(
                                get: { orderInput.deposits[item.id] ?? "" },
                                set: { orderInput.deposits[item.id] = $0 }
                            ))
                        }
                    }
                }
                if order.canDelete {
                    Button("删除", role: .destructive) { showDelete = true }.disabled(waiting)
                }
            case .addMine:
                albumFields(withDeposit: false)
                Label("入库对上时提醒 · 在想要清单里", icon: .web(.bell))
            case .add(let person, _):
                albumFields(withDeposit: true)
                Label("入库对上时提醒 · \(person.name)预定了这张", icon: .web(.bell))
            }
            if let error { Text(error).foregroundStyle(.secondary).entryTransition() }
        }
        .ledgerAnimation(value: albums.map(\.id))
        .ledgerAnimation(value: customerID)
        .ledgerAnimation(value: error)
        .confirmationDialog(storedOrder.map(ReservePresentation.orderConfirmation) ?? "", isPresented: $showDelete,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive, action: delete)
            Button("取消", role: .cancel) {}
        }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    @ViewBuilder private func albumFields(withDeposit: Bool) -> some View {
        Section(title: "要找的专辑") {
            ReserveSelectedAlbums(selection: $selection, model: model, withDeposit: withDeposit)
            NavigationLink {
                ReserveCatalogSearch(model: model, selection: $selection)
            } label: {
                Label("从公开目录选专辑", icon: "magnifyingglass")
            }
        }
        .ledgerAnimation(value: selection.picks.map(\.id))
        ReserveManualAlbums(rows: $albums, withDeposit: withDeposit)
    }

    private var customerFields: some View {
        Section {
            Picker("客户", selection: $customerID) {
                Text("输入称呼").tag(String?.none)
                ForEach(ReserveLedger(model.snapshot).customers) { person in
                    Text(person.name).tag(Optional(person.id))
                }
            }
            .obiMenuRow("客户")
            if customerID == nil {
                ReserveInputRow(title: "称呼", value: $customerName, prompt: "例如：小林").entryTransition()
            }
        }
    }

    private var metadata: some View {
        Section {
            ReserveDueField(day: $orderInput.due)
            if let order = storedOrder, order.showsLegacy {
                if order.depositSaleID != nil {
                    TradeValue("整次定金（旧）", order.legacyDeposit?.formatted(as: .cny) ?? "—")
                    Text("已在交付时抵扣").foregroundStyle(.secondary)
                } else {
                    ReserveDepositRow(title: "整次定金（旧）", value: $orderInput.legacy)
                    Text("旧版整次定金：分到每张后清空").foregroundStyle(.secondary)
                }
            }
            ReserveInputRow(title: "备注", value: $orderInput.note, prompt: "选填", axis: .vertical)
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
        try await ReserveQueue.enqueue(model, action, revision: revision)
    }

    private func delete() {
        guard case .edit(let person, let order) = mode, order.canDelete else { return }
        deleting = true
        Task {
            defer { deleting = false }
            do {
                try await ReserveQueue.enqueue(model, .deleteOrder(personID: person.id, orderID: order.id), revision: revision)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
