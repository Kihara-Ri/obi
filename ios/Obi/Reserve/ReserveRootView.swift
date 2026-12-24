// 「找专辑」的分段、队列入口和弹层，对照 web/src/pages/{ReservationsPage,WantedList}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import ObiTrade
import SwiftUI

struct ReserveRootView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    var reauthorize: (() async -> Void)? = nil
    let back: () -> Void

    @AppStorage("album-reserve-tab") private var tab = ReserveTab.mine
    @State private var exportPerson: ReservePerson?
    @State private var route: ReserveSheetRoute?
    @State private var deletion: ReserveTarget?
    @State private var showsPending = false
    @State private var saving = false
    @State private var feedback: ReserveFeedback?
    @State private var confirmation: ReserveMatch?
    @State private var deferredEntry: ReserveEntryContext?

    private var trading: Bool { LedgerModules(model.snapshot).trading }
    private var doc: ReserveLedger { ReserveLedger(model.snapshot) }
    private var records: [Record] { model.snapshot.records.map(Record.init) }
    private var waiting: Bool { saving || ReserveQueue.reserve(model) != nil }

    private var reserveOperations: [PendingOperation] {
        model.pending.filter { $0.path == ReserveRequest.reservationsPath }
            + ReserveEntryWorkflow.queued(in: model)
    }

    var body: some View {
        if trading {
            ObiList(minRow: 0) {
                Group {
                    if !reserveOperations.isEmpty || feedback?.error != nil {
                        ObiCardEdge(.top).entryTransition()
                        ForEach(reserveOperations) { operation in
                            ReserveQueueRow(operation: operation) { showsPending = true }
                                .listRowSeparator(.hidden, edges: .bottom).entryTransition()
                        }
                        if let feedback, let error = feedback.error {
                            Label(error, systemImage: "exclamationmark.circle").listRowSeparator(.hidden, edges: .bottom).entryTransition()
                        }
                        ObiCardEdge(.bottom).entryTransition()
                    }
                    if tab == .mine { wanted.entryTransition() }
                    else {
                        ReserveCustomerList(exportPerson: $exportPerson, doc: doc, records: records, model: model, covers: covers,
                                            waiting: waiting, open: open, toggle: toggle, delete: { deletion = $0 },
                                            showPending: { showsPending = true })
                            .entryTransition()
                    }
                }.obiCardRows()
            }
            .listStyle(.plain)
            .contentMargins(.top, 8, for: .scrollContent).navigationTitle("找专辑")
            .safeAreaInset(edge: .top, spacing: 0) {
                ZStack {
                    HeaderSwitch(value: $tab, choices: [.mine, .orders]) { choice in
                        choice.label(count: choice == .mine ? doc.wanted.count : doc.wantedCount + doc.foundCount)
                    }
                    HStack {
                        Button(action: back) {
                            HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("更多") }.obiType(.row, .medium).headerLabel().frame(height: 44)
                        }
                        Spacer()
                        Button(tab.action) { open(tab == .mine ? .addMine : .newOrder(nil)) }
                            .disabled(waiting).contentTransition(.opacity)
                            .padding(.horizontal, 14).frame(height: 40).obiFloating()
                    }
                }.buttonStyle(.plain).obiType(.body, .medium).padding(.horizontal, 16).frame(height: 64)
                    .foregroundStyle(ObiInk.text).headerShield()
            }
            .refreshable { await model.refresh() }
            .ledgerAnimation(value: doc)
            .ledgerAnimation(value: tab)
            .ledgerAnimation(value: feedback)
            .ledgerAnimation(value: model.pending)
            .sensoryFeedback(trigger: feedback) { _, new in new?.error == nil ? .success : .error }
            .sheet(item: $route, onDismiss: openDeferredEntry, content: sheet)
            .sheet(item: $exportPerson) { person in
                StockExport(model: model, covers: covers, customerID: person.id)
            }
            .sheet(isPresented: $showsPending) {
                NavigationStack { PendingOperationsView(model: model) }
            }
            .confirmationDialog(deletion.map(ReservePresentation.itemConfirmation) ?? "", isPresented: Binding(
                get: { deletion != nil }, set: { if !$0 { deletion = nil } }
            ), titleVisibility: .visible, presenting: deletion) { target in
                Button("删除", role: .destructive) { act(.deleteItem(target)) }
                Button("取消", role: .cancel) {}
            }
            .reserveMatchDialog($confirmation, ledger: model, confirm: confirmMatch)
            .task(id: model.pendingRecordMatchIDs) {
                if route == nil && confirmation == nil { confirmation = ReserveEntryWorkflow.resume(in: model) }
            }
            .onChange(of: model.snapshot.cursor) { _, _ in
                if route == nil && confirmation == nil { confirmation = ReserveEntryWorkflow.resume(in: model) }
            }
        }
    }

    private var wanted: some View {
        Section {
            if doc.mine.isEmpty {
                ReserveEmpty(orders: false, waiting: waiting) { open(.addMine) }
                    .listRowBackground(Color.clear).entryTransition()
            } else {
                ObiCardEdge(.top)
                if doc.wanted.isEmpty { Text("想要的都已入手。").foregroundStyle(ObiInk.muted).entryTransition() }
                wantedRows(doc.wanted, leads: true)
                if !doc.acquired.isEmpty {
                    ReserveHistory(title: "已入手 \(doc.acquired.count) 张") { wantedRows(doc.acquired) }
                        .entryTransition()
                }
                ObiCardEdge(.bottom)
            }
        }
    }

    private func wantedRows(_ items: [ReserveItem], leads: Bool = false) -> some View {
        ReserveGroupedRows(items: items, leads: leads) { item, grouped in
            let target = ReserveTarget(mine: item)
            ReserveItemRow(target: target, grouped: grouped, record: record(item.recordID), covers: covers,
                           lastSynced: model.lastSynced, waiting: waiting,
                           open: { open(.item(target)) }, toggle: { toggle(target) }, delete: { deletion = target })
        }
    }

    private func record(_ id: String?) -> Record? { records.first { id != nil && $0.id == id } }

    private func toggle(_ target: ReserveTarget) {
        if target.item.canMarkFound { act(.found(target, recordID: nil)) }
        else if target.item.canUnlink && target.item.isUnlinked { act(.unlink(target)) }
    }

    private func act(_ action: ReserveAction) {
        guard !waiting else { return }
        saving = true
        let revision = doc.revision
        Task {
            defer { saving = false }
            do {
                try await ReserveQueue.enqueue(model, action, revision: revision)
                feedback = ReserveFeedback()
            } catch { feedback = ReserveFeedback(error: error.localizedDescription) }
        }
    }

    private func confirmMatch(_ match: ReserveMatch) {
        saving = true
        ReserveEntryWorkflow.finish(match, in: model, saved: {
            saving = false
            feedback = ReserveFeedback()
        }, failed: {
            saving = false
            feedback = ReserveFeedback(error: $0)
        })
    }

    private func open(_ page: ReserveRoute) {
        route = ReserveSheetRoute(page: page, revision: doc.revision)
    }

    @ViewBuilder private func sheet(_ presented: ReserveSheetRoute) -> some View {
        let revision = presented.revision
        switch presented.page {
        case .addMine:
            ReserveOrderForm(model: model, revision: revision, mode: .addMine)
        case .add(let person, let order):
            ReserveOrderForm(model: model, revision: revision, mode: .add(person, order))
        case .newOrder(let person):
            ReserveOrderForm(model: model, revision: revision, mode: .new(person))
        case .order(let person, let order):
            ReserveOrderForm(model: model, revision: revision, mode: .edit(person, order))
        case .person(let person):
            ReservePersonForm(model: model, revision: revision, person: person)
        case .item(let target):
            ReserveItemForm(model: model, covers: covers, revision: revision, target: target) {
                deferredEntry = .wanted(target)
                route = nil
            }
        case .entry(let context):
            AddRecordView(ledger: model, catalog: entryCatalog(ledger: model), covers: covers,
                          reauthorize: reauthorize, reserve: context, onSaved: { _ in })
        case .deliver(let delivery):
            SaleSheet(records: delivery.recordIDs.compactMap { record($0) }, ledger: model,
                      lastChannel: "私人", fromBulkBar: false, delivery: delivery)
        }
    }

    private func openDeferredEntry() {
        guard let deferredEntry, trading else { return }
        self.deferredEntry = nil
        open(.entry(deferredEntry))
    }
}
