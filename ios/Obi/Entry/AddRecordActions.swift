// 新增表单的缺项定位、草稿清理和提交。
import ObiCore
import ObiEntry
import SwiftUI

extension AddRecordView {
    func go(to need: EntryNeed, proxy: ScrollViewProxy) {
        let anchor = EntryAnchor(need)
        let request = UUID()
        focusRequest = request
        inputFocus = nil
        if focus != anchor { focus = nil }
        withAnimation(reduceMotion ? nil : LedgerMotion.layout, completionCriteria: .removed) {
            proxy.scrollTo(anchor, anchor: .center)
        } completion: {
            guard focusRequest == request else { return }
            announced = anchor
            guard anchor.acceptsInputFocus, need != .reading else { return }
            if anchor.receivesInputRequest {
                inputFocus = EntryInputFocus(id: request, anchor: anchor)
            } else {
                focus = anchor
            }
        }
    }

    func submit() {
        guard !saving else { return }
        focus = nil
        let request: (path: String, body: Data, summary: String)
        do { request = try ReserveEntryWorkflow.request(model, context: reserve, ledger: ledger) }
        catch { preparationError = error.localizedDescription; return }
        if let onCollected {
            do {
                let row = try JSONValue(data: request.body)
                saving = true
                recovery.finish { onCollected(row); dismiss() }
            } catch { preparationError = error.localizedDescription }
            return
        }
        saving = true
        Task {
            do {
                reserveMatch = try await ReserveEntryWorkflow.enqueue(request, context: reserve, ledger: ledger,
                                                                      entry: model.draft, allowsWaiting: !model.isOffline)
                recovery.write(nil)
                if reserveMatch == nil { finishSaving() }
            } catch {
                queueError = error.localizedDescription
                saving = false
            }
        }
    }

    func finishSaving() { recovery.finish { onSaved(model.draft.status); dismiss() } }

    func confirmReserve(_ match: ReserveMatch) {
        ReserveEntryWorkflow.finish(match, in: ledger, saved: finishSaving) { preparationError = $0 }
    }

    func abandon() { recovery.finish { model.cancelSearch(); dismiss() } }
}
