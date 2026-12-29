// 复用副本摘要和原币价。只展示核对线索，不自动关联或入库。
import ObiCore
import ObiSync
import SwiftUI

struct StoreResults: View {
    let check: StoreCheck
    let model: LedgerModel
    let covers: CoverLoader?
    let lookup: (String) -> Void

    private var headline: (String, String, Color) {
        switch check.finding {
        case .owned: ("已有收藏", "checkmark.circle.fill", ObiInk.green)
        case .history: ("有历史记录", "clock.arrow.circlepath", ObiInk.blue)
        case .missing: ("本机账本未找到", "magnifyingglass", ObiInk.muted)
        }
    }

    var body: some View {
        let modules = LedgerModules(modules: model.tables.modules)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(headline.0, systemImage: headline.1).obiType(.body, .semibold).foregroundStyle(headline.2)
                    .accessibilityAddTraits(.updatesFrequently)
                Spacer()
                if !check.copies.isEmpty { Text("\(check.copies.count) 张").monospacedDigit() }
            }
            Text(check.code).obiType(.control).monospacedDigit().foregroundStyle(ObiInk.muted)
            if !model.pending.isEmpty {
                Label("有待处理操作，结果以本机副本为准", systemImage: "clock")
                    .obiType(.caption).foregroundStyle(ObiInk.warning)
            }
            ForEach(check.copies) { entry in
                let record = entry.record
                Divider()
                HStack {
                    Text(StoreCheck.status(record)).obiBadge(ObiInk.blue)
                    if modules.acquisition, let date = record.date?.whenFilled {
                        Text(LedgerDate.day(date)).obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                }
                let amount = modules.acquisition ? "买入 " + (StoreCheck.price(record) ?? "—") : nil
                CopyRow(record: record, covers: covers, lastSynced: model.lastSynced,
                        amount: amount, amountLabel: "原币买入价")
            }
            if modules.trading && !check.leads.isEmpty {
                Divider()
                Text("同名需求 · 待核对").obiType(.control, .semibold)
                ForEach(check.leads.indices, id: \.self) { index in
                    Text(check.leads[index].matchMessage).obiType(.control)
                }
            }
            Button("查发行版", systemImage: "magnifyingglass") { lookup(check.code) }
                .buttonStyle(ObiActionStyle(primary: true))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).obiPanel(16)
            .ledgerAnimation(value: model.pending.isEmpty)
    }
}
