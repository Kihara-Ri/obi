// 连接账本、写队列与艺人资料页，对照 web/src/forms/ArtistDrawer.tsx。
import Foundation
import Observation
import ObiArtist
import ObiCore
import ObiNetwork
import ObiSync

@MainActor @Observable
final class ArtistPageState {
    let ledger: LedgerModel
    let library: ArtistLibrary
    let covers: CoverLoader?
    let artwork = ArtistArtworkLoader()

    private(set) var refreshRequest = 0
    private(set) var writeReload = 0
    private var acknowledged: [PendingOperation] = []
    private(set) var saving: String?
    private(set) var feedback: Feedback?
    var category = ArtistCategory.album
    var filter = ArtistWorkFilter.all
    var expanded: String?
    var picking: ArtistCopy?

    struct Feedback: Equatable {
        let success: Bool
        let message: String?
        let id = UUID()
    }

    struct Revision: Equatable {
        let copies: [String]
        let proofs: [[String?]]
    }

    init(name: String, ledger: LedgerModel, covers: CoverLoader?) {
        self.ledger = ledger
        self.covers = covers
        library = ArtistLibrary(name: name)
    }

    var service: ArtistService? { ledger.apiClient.map(ArtistService.init) }
    var collection: ArtistCollection { ArtistCollection(name: library.name, snapshot: ledger.snapshot) }
    var modules: LedgerModules { LedgerModules(modules: ledger.tables.modules) }

    var bindingBusy: Bool { visibleQueue.contains { $0.path == ArtistWrite.bind.path } || saving == library.name }
    var canManageIdentity: Bool { saving == nil && visibleQueue.isEmpty && !library.searchBusy }

    func revision(_ copies: [ArtistCopy]) -> Revision {
        Revision(copies: copies.map(\.id), proofs: copies.map {
            [$0.title, $0.record.releaseInfo?.musicBrainzReleaseId, $0.record.releaseInfo?.barcode]
        })
    }

    var queue: [PendingOperation] {
        let ids = Set(collection.copies.map(\.id))
        let name = library.name
        return ledger.pending.filter { operation in
            guard ArtistWrite.allCases.contains(where: { $0.path == operation.path }),
                  let json = try? JSONValue(data: operation.body) else { return false }
            return json["artist"]?.stringValue?.utf8.elementsEqual(name.utf8) == true
                || json["recordId"]?.stringValue.map(ids.contains) == true
        }
    }

    var visibleQueue: [PendingOperation] { queue + acknowledged }

    func queueEntry(for copy: ArtistCopy) -> PendingOperation? {
        visibleQueue.first { (try? JSONValue(data: $0.body))?["recordId"]?.stringValue == copy.id }
    }

    func canEdit(_ copy: ArtistCopy) -> Bool {
        saving == nil && !bindingBusy && queueEntry(for: copy) == nil
    }

    func observeQueue(previous: [PendingOperation]) {
        for entry in ArtistPresentation.acknowledged(previous, remaining: ledger.pending) {
            reloadAfterWrite(entry)
        }
    }

    func finishWriteReload(_ request: Int) {
        if request == writeReload { acknowledged.removeAll() }
    }

    private func reloadAfterWrite(_ entry: PendingOperation) {
        guard !acknowledged.contains(where: { $0.path == entry.path && $0.body == entry.body }) else { return }
        acknowledged.append(entry)
        writeReload += 1
    }

    func refresh() {
        Task {
            await covers?.disk.retryMissing()
            refreshRequest += 1
        }
    }

    func pick(for copy: ArtistCopy) {
        expanded = nil
        picking = copy
    }

    func open(_ work: ArtistWork) {
        if let picking { link(picking, to: work) }
        else { expanded = expanded == work.id ? nil : work.id }
    }

    func bind(_ candidate: ArtistCandidate) {
        guard canManageIdentity else { return }
        enqueue(.bind, subject: library.name, summary: "确认艺人 · \(candidate.name)") {
            try ArtistWrite.bind(name: self.library.name, id: candidate.id, expected: self.library.expectedIdentity)
        }
    }

    func link(_ copy: ArtistCopy, to work: ArtistWork) {
        guard canEdit(copy) else { return }
        let expected = ArtistWrite.expectedWork(for: copy.id, snapshot: ledger.snapshot, checks: library.verification)
        enqueue(.link, subject: copy.id, summary: "关联作品 · \(copy.title)") {
            try ArtistWrite.link(name: self.library.name, copy: copy, workID: work.id, expected: expected)
        }
    }

    func unlink(_ copy: ArtistCopy, from link: ArtistWorkLink) {
        guard canEdit(copy), link.state == "confirmed", let id = link.workID else { return }
        enqueue(.unlink, subject: copy.id, summary: "取消关联 · \(copy.title)") {
            try ArtistWrite.unlink(copyID: copy.id, expected: id)
        }
    }

    private func enqueue(_ write: ArtistWrite, subject: String, summary: String, body: () throws -> Data) {
        do {
            let bytes = try body()
            saving = subject
            Task {
                defer { saving = nil }
                do {
                    try await ledger.enqueue(path: write.path, body: bytes, summary: summary)
                    // The sender can finish before SwiftUI renders the inserted queue row.
                    if !ledger.pending.contains(where: { $0.path == write.path && $0.body == bytes }) {
                        reloadAfterWrite(PendingOperation(path: write.path, body: bytes, summary: summary))
                    }
                    if picking?.id == subject { picking = nil }
                    if write == .bind { library.clearResolution() }
                    feedback = Feedback(success: true, message: nil)
                } catch {
                    feedback = Feedback(success: false, message: error.localizedDescription)
                }
            }
        } catch {
            feedback = Feedback(success: false, message: error.localizedDescription)
        }
    }
}
