// 未核对副本和写队列行，对照 web/src/pages/{LookupPage,PendingReleases}.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct LookupVerificationRows: View {
    let session: LookupSession

    var body: some View {
        if !session.operations.isEmpty {
            Section {
                FlowQueueStatus(ledger: session.ledger, operations: session.operations)
            }
            .entryTransition()
        }
        Group {
            if let target = session.target {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(LookupPresentation.targetTitle(target.title)).contentTransition(.opacity)
                        HStack(spacing: 12) {
                            Button("退出核对") { session.setTarget(nil) }
                                .buttonStyle(.bordered)
                                .disabled(session.submitting)
                            Button("查不到，标为已处理", action: session.markHandled)
                                .buttonStyle(.bordered)
                                .tint(.orange)
                                .disabled(session.verificationLocked)
                        }
                    }
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: session.target)
        .ledgerAnimation(value: session.operations)
    }
}

struct LookupPendingRows: View {
    let session: LookupSession
    let covers: CoverLoader?
    let start: (Record) -> Void

    var body: some View {
        let pending = LookupOwnership.pending(session.records).compactMap(ShelfEntry.init)
        Group {
            if !pending.isEmpty {
                Section {
                    ForEach(pending) { entry in
                        Button { start(entry.record) } label: {
                            LookupCopySummary(record: entry.record, covers: covers, session: session)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .obiPanel(14, fill: ObiInk.track).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).shelfInset()
                        .disabled(session.submitting)
                        .entryTransition()
                    }
                } header: {
                    Text("未核对版本 · \(pending.count) 张").contentTransition(.numericText())
                        .obiType(.caption, .semibold).foregroundStyle(ObiInk.faint)
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: pending)
    }
}

struct LookupCopySummary: View {
    let record: Record
    let covers: CoverLoader?
    let session: LookupSession

    var body: some View {
        let circulation = LedgerModules(session.ledger.snapshot).circulation
        HStack {
            ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面", loader: covers,
                        lastSynced: session.ledger.lastSynced, side: 44, radius: 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayReleaseTitle(record.title ?? ""))
                    .obiType(.control, .heavy).foregroundStyle(ObiInk.text).lineLimit(1)
                Text(record.artist ?? "").obiType(.caption, .semibold).foregroundStyle(ObiInk.muted).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(LookupOwnership.status(record.status, circulation: circulation))
                .obiBadge(record.status == .domestic ? ObiInk.green : ObiInk.blue).fixedSize()
        }
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: circulation)
    }
}
