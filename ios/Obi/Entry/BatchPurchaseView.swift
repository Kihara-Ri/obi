// 批量采购：共用原新增表单核版，核对全部唱片后原子写入。对应 BatchPurchaseForm.tsx。
import ObiCore
import ObiEntry
import ObiReserve
import ObiSync
import SwiftUI
struct BatchPurchaseView: View {
    let ledger: LedgerModel
    let covers: CoverLoader?
    let reauthorize: (() async -> Void)?
    let onSaved: (String) -> Void
    @State private var common = BatchPurchase()
    @State private var rows: [Row] = []
    @State private var selecting: Selection?
    @State private var leaving = false
    @State private var saving = false
    @State private var error: String?
    @State private var initialized = false
    @State private var mergeDraft: PurchaseDraft?
    private struct Row: Identifiable, Equatable {
        let id = UUID()
        var payload: JSONValue
        func text(_ name: String) -> String { payload[name]?.stringValue ?? "" }
    }
    private struct Selection: Identifiable {
        let id = UUID()
        let draft: PurchaseDraft?
        var siblings: [PurchaseDraft] = []
    }
    private var modules: LedgerModules { LedgerModules(modules: ledger.tables.modules) }
    private var drafts: [PurchaseDraft] {
        PurchaseDraft.read(ledger.snapshot).filter { draft in
            !rows.contains { BatchPurchase.draftIDs($0.payload).contains(draft.id) } && ReserveQueue.draft(ledger,id:draft.id) == nil
        }
    }
    private var count: Int { BatchPurchase.count(rows.map(\.payload)) }
    private var prepared: Result<[JSONValue], Error> { Result { try common.items(rows.map(\.payload)) } }
    private var items: [JSONValue]? { try? prepared.get() }
    private var issue: String? {
        guard !rows.isEmpty, case .failure(let failure) = prepared else { return nil }
        return failure.localizedDescription
    }
    private var total: String? {
        guard let items else { return nil }
        let sum = try? items.reduce(Int64(0)) { result, r in
            try result + BatchPurchase.minor(r["price"]?.stringValue ?? "",common.currency)
                + BatchPurchase.minor(r["buyPostage"]?.stringValue ?? "",common.currency)
                - BatchPurchase.minor(r["coupon"]?.stringValue ?? "",common.currency)
        }
        return sum.map { BatchPurchase.money($0,common.currency) }
    }
    var body: some View {
        ObiPanelForm(title:"批量采购", submitTitle:"批量入库 \(count) 张", canSubmit:items != nil && !saving,
                     edited:!rows.isEmpty || !common.order.isEmpty, busy:saving, message:error ?? issue, leaving:$leaving,
                     submit:save) {
            BatchOrderSection(common:$common, locked:!rows.isEmpty, circulation:modules.circulation,
                              locations:ledger.tables.records.compactMap { $0["location"]?.stringValue })
            Section("已核对 · \(count) 张") {
                ForEach(rows) { row in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(row.text("title")).obiType(.body,.semibold)
                            Text(row.text("artist")).obiType(.caption).foregroundStyle(ObiInk.muted)
                            HStack {
                                Text("数量 \(BatchPurchase.quantity(row.payload)) 张").obiType(.caption)
                                if row.text("purchaseDraft").isEmpty {
                                    Button { adjust(row, -1) } label: { Image(systemName:"minus.circle") }.buttonStyle(.borderless).disabled(BatchPurchase.quantity(row.payload)<=1)
                                    Button { adjust(row, 1) } label: { Image(systemName:"plus.circle") }.buttonStyle(.borderless).disabled(count>=500)
                                }
                            }
                            LabeledContent("单价") {
                                ExchangeAmount(title:"单价", value:price(row), target:common.currency,
                                               whole:common.currency == .jpy, placeholder:"必填，0 也可")
                                    .environment(\.exchangeDay, common.date)
                            }
                            if let index=rows.firstIndex(where:{$0.id==row.id}), let paid=BatchQuantityPresentation.paid(index:index, rows:rows.map(\.payload), items:items, common:common) {
                                Text("本组实付 "+paid).obiType(.caption)
                            }
                        }
                        Spacer()
                        Button("移除",role:.destructive) { rows.removeAll{$0.id==row.id} }.buttonStyle(.borderless)
                    }.entryTransition()
                }
                Button { start(nil) } label: { Label("添加一张专辑",systemImage:"plus.circle") }
            }
            if !drafts.isEmpty {
                Section("从待确认买入加入") {
                    ForEach(BatchQuantityPresentation.leaders(drafts)) { draft in
                        VStack(alignment:.leading) {
                        Button { start(draft) } label: {
                            HStack {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(draft.title).foregroundStyle(ObiInk.text)
                                    Text(draft.artist+" · "+(draft.quote ?? "")).obiType(.caption).foregroundStyle(ObiInk.muted)
                                }
                                Spacer()
                                Text("核对并加入").obiType(.control)
                            }
                        }.entryTransition()
                        if !BatchQuantityPresentation.matching(draft, among:drafts).isEmpty {
                            Button("核对同款 ×\(BatchQuantityPresentation.matching(draft, among:drafts).count+1)") { mergeDraft=draft }
                                .buttonStyle(.borderless)
                        }
                        }
                    }
                }.entryTransition()
            }
            if let total {
                Section { LabeledContent("实付合计",value:total+" "+common.currency.rawValue)
                    Text("额外费用另计人民币；确认本批全部唱片与金额后入库。").obiType(.caption).foregroundStyle(ObiInk.muted)
                }.entryTransition()
            }
        }
        .obiEditPanel()
        .ledgerAnimation(value:rows).ledgerAnimation(value:common).ledgerAnimation(value:drafts)
        .task {
            guard !initialized else { return }
            initialized=true
            common.date=EntryPurchaseDay.style.format(.now)
            common.location=UserDefaults.standard.string(forKey:"obi.entry.location") ?? ""
            common.currency=UserDefaults.standard.string(forKey:"obi.entry.currency").flatMap(Currency.init) ?? .jpy
            common.status=modules.circulation && common.currency == .jpy ? "overseas":"domestic"
        }
        .onChange(of:common.currency) { _,_ in common.postage="0";common.coupon="0" }
        .confirmationDialog("确认这些实物版本、品相、单价完全一致？", isPresented: Binding(get:{mergeDraft != nil},set:{if !$0 {mergeDraft=nil}}),presenting:mergeDraft) { draft in
            Button("确认同款，批量加入") { start(draft, siblings:BatchQuantityPresentation.matching(draft, among:drafts)) }
            Button("取消",role:.cancel){}
        }
        .sheet(item:$selecting) { sel in
            AddRecordView(ledger:ledger,catalog:entryCatalog(ledger:ledger),covers:covers,reauthorize:reauthorize,
                          reserve:sel.draft.map { .draft($0) },batch:common,batchKey:sel.id,
                          onCollected:{payload in
                            let siblingData=sel.siblings.map { JSONValue.object([.init("id",.string($0.id)),.init("note",.string($0.entryNote))]) }
                            let members=(payload.objectMembers ?? [])+[.init("_lot",.string(UUID().uuidString.lowercased())),
                                .init("_quantity",.number(String(1+sel.siblings.count))),.init("_siblings",.array(siblingData))]
                            rows.append(Row(payload:.object(members)))
                          },onSaved:{_ in})
        }
    }
    private func price(_ row:Row)->Binding<String> {
        Binding(get:{row.text("price")},set:{price in
            guard let i=rows.firstIndex(where:{$0.id==row.id}) else { return }
            let members=(rows[i].payload.objectMembers ?? []).filter{$0.key != "price"}
            rows[i].payload = .object(members+[.init("price",.string(price))])
        })
    }
    private func start(_ draft:PurchaseDraft?, siblings:[PurchaseDraft] = []) {
        if let draft, rows.isEmpty {
            common.currency=draft.currency ?? common.currency;common.date=draft.date ?? common.date
            common.location=draft.location ?? common.location
            common.status=modules.circulation && common.currency == .jpy ? "overseas":"domestic"
        } else if let draft, draft.currency != common.currency {error="不同币种请另建批次";return}
        guard !common.location.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {error="请先填写整单购买渠道";return}
        error=nil;selecting=Selection(draft:draft,siblings:siblings)
    }
    private func adjust(_ row:Row,_ delta:Int) {
        guard let i=rows.firstIndex(where:{$0.id==row.id}), count+delta<=500 else {return}
        let quantity=BatchPurchase.quantity(row.payload)+delta
        guard quantity>=1 else {return}
        rows[i].payload = .object((row.payload.objectMembers ?? []).filter{$0.key != "_quantity"}+[.init("_quantity",.number(String(quantity)))])
    }
    private func save() {
        guard !saving else {return}
        saving=true;error=nil
        Task {
            do {
                let body=try common.body(rows.map(\.payload))
                try await ledger.enqueue(path:"/api/records",body:body,summary:"批量采购 · \(count) 张")
                common.remember()
                onSaved(common.status);leaving=true
            } catch {self.error=error.localizedDescription}
            saving=false
        }
    }
}
