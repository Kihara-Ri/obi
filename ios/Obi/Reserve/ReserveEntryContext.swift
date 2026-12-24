// 委托及草稿的录入入口和提示，对照 web/src/forms/record/{ReserveLink,DraftLink}.tsx。
import ObiEntry
import ObiReserve
import ObiSync
import SwiftUI

enum ReserveEntryContext {
    case wanted(ReserveTarget), draft(PurchaseDraft)

    var id: String {
        switch self {
        case .wanted(let target): target.id
        case .draft(let draft): draft.id
        }
    }

    var message: String {
        switch self {
        case .wanted(let target):
            target.isMine ? "按实物查到发行版后保存，这张会在想要清单里记为已入手。"
                : "按实物查到发行版后保存，这张会记为已找到，不会出现在上架里。"
        case .draft(let draft):
            (draft.via.map { "\($0) 记下的草稿。" } ?? "") + "核对发行版和金额后保存才入账，草稿随之清除。"
        }
    }

    var heading: String {
        switch self {
        case .wanted(let target):
            (target.isMine ? "你想要的" : "为 \(target.name) 找") + " · " + target.item.label
        case .draft(let draft):
            ["待确认买入", draft.title, draft.quote].compactMap { $0 }.joined(separator: " · ")
        }
    }

    var prefill: EntryPrefill {
        switch self {
        case .wanted(let target):
            EntryPrefill(title: target.item.title, artist: target.item.artist)
        case .draft(let draft):
            draft.entryPrefill
        }
    }

    func search(_ model: RecordEntryModel) async {
        guard case .draft(let draft) = self else { return }
        if let barcode = draft.barcode, !barcode.isEmpty {
            _ = await model.search(kind: .barcode, value: barcode)
        } else if let number = draft.catalogNumber, !number.isEmpty {
            _ = await model.search(kind: .catalog, value: number)
        }
    }
}

extension PurchaseDraft {
    var entryPrefill: EntryPrefill {
        var input = EntryPrefill(title: title, artist: artist)
        input.currency = currency
        input.price = price?.original
        input.postage = buyPostage?.original
        input.date = date
        input.location = location
        input.note = entryNote
        return input
    }
}

struct ReserveEntryBanner: View {
    let context: ReserveEntryContext?

    var body: some View {
        if let context {
            VStack(alignment: .leading, spacing: 3) {
                Text(context.heading).obiType(.control, .semibold).foregroundStyle(ObiInk.text)
                Text(context.message).obiType(.caption).foregroundStyle(ObiInk.muted)
            }
            .dashedNote(vertical: 10)
            .accessibilityElement(children: .combine)
            .entryTransition()
        }
    }
}

struct ReserveMatch: Identifiable, Equatable {
    let target: ReserveTarget
    let recordID: String
    var operationID: UUID? = nil
    var id: String { recordID }
}

extension View {
    func reserveMatchDialog(_ match: Binding<ReserveMatch?>, ledger: LedgerModel, confirm: @escaping (ReserveMatch) -> Void,
                            cancel: @escaping () -> Void = {}) -> some View {
        confirmationDialog(match.wrappedValue?.target.matchTitle ?? "", isPresented: Binding(
            get: { match.wrappedValue != nil }, set: { shown in
                if !shown {
                    if let id = match.wrappedValue?.operationID { ledger.releaseRecordMatch(id) }
                    match.wrappedValue = nil
                }
            }
        ), titleVisibility: .visible, presenting: match.wrappedValue) { hit in
            Button(hit.target.associationLabel) { confirm(hit) }
            Button("不是这张", role: .cancel) {
                if let id = hit.operationID { Task { await ledger.discard(id) } }
                cancel()
            }
        } message: { hit in
            Text(hit.target.matchMessage)
        }
    }
}

struct ReserveEntryAuthorization: View {
    let ledger: LedgerModel
    let reauthorize: (() async -> Void)?

    var body: some View {
        if let reauthorize {
            SyncStatusBar(model: ledger, reauthorize: reauthorize)
        } else {
            Label("需要重新登录", systemImage: "person.crop.circle.badge.exclamationmark")
                .foregroundStyle(ObiInk.muted)
        }
    }
}
