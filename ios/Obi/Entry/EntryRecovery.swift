// 添加与编辑共用草稿入口。恢复后重建表单内的本地输入缓冲，避免旧值回写。
import ObiEntry
import ObiSync
import SwiftUI

@MainActor @Observable final class EntryRecovery {
    var generation = 0
    var ready = false
    var closed = false
    var saved: EntryCheckpoint?
    var error: String?
    private var key = ""
    private var ledger: LedgerModel?
    private var unreadable = false
    private var writer: Task<Void, Never>?

    func open(_ ledger: LedgerModel, key: String) async {
        guard self.ledger == nil else { return }
        self.ledger = ledger
        self.key = key
        do { saved = try await ledger.loadDraft(EntryCheckpoint.self, key: key) }
        catch { unreadable = true; self.error = "无法读取草稿：\(error.localizedDescription)" }
        ready = true
    }

    func write(_ content: EntryCheckpoint?) {
        guard ready, !closed, saved == nil, let ledger else { return }
        if unreadable { error = "原草稿无法读取，已保留原文件"; return }
        let previous = writer
        writer = Task { [key] in
            await previous?.value
            do { try await ledger.saveDraft(content, key: key) }
            catch { self.error = "草稿保存失败：\(error.localizedDescription)" }
        }
    }

    func finish(_ content: EntryCheckpoint? = nil, then close: @escaping () -> Void) {
        guard !closed else { return }
        error = nil
        write(content)
        closed = true
        Task {
            await writer?.value
            if error != nil && content != nil { closed = false; return }
            close()
        }
    }
}

struct EntryRecoveryModifier: ViewModifier {
    let recovery: EntryRecovery
    let ledger: LedgerModel
    let key: String
    let model: RecordEntryModel
    let value: EntryCheckpoint
    let dirty: Bool
    let saving: Bool
    var restored: (EntryCheckpoint) -> Void = { _ in }
    @State private var deleting = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        @Bindable var recovery = recovery
        let enabled = recovery.ready && recovery.saved == nil && !recovery.closed && !saving
        content
            .allowsHitTesting(enabled)
            .task { await recovery.open(ledger, key: key) }
            .task(id: Check(value: value, enabled: enabled, dirty: dirty)) {
                guard enabled else { return }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard !Task.isCancelled else { return }
                recovery.write(dirty ? value : nil)
            }
            .onChange(of: phase) {
                if enabled && phase != .active { recovery.write(dirty ? value : nil) }
            }
            .sheet(isPresented: Binding(get: { recovery.saved != nil }, set: { _ in })) {
                if let saved = recovery.saved {
                    let compatible = saved.revision == value.revision && saved.modules == value.modules
                    NavigationStack {
                        ObiForm {
                            Section(title: compatible ? "上次未保存" : "账本已变化，请核对草稿") {
                                let input = saved.draft
                                ForEach(Array([saved.title, saved.number, input.title, input.artist, input.note,
                                               input.noteAlbum, input.storage, input.location].enumerated()), id: \.offset) { _, text in
                                    if !text.isEmpty { Text(text).textSelection(.enabled) }
                                }
                                if !input.price.isEmpty { Text(input.price + " " + input.currency.rawValue) }
                                if !saved.photos.isEmpty { Text("实物照片 · \(saved.photos.count)") }
                            }
                            Section {
                                if compatible {
                                    Button("恢复草稿") {
                                        guard model.restoreCheckpoint(saved) else { recovery.error = "草稿无法恢复"; return }
                                        restored(saved)
                                        recovery.generation += 1
                                        recovery.saved = nil
                                    }
                                } else {
                                    let images = saved.photos.compactMap { photo -> Data? in
                                        if case .ready(let bytes) = photo.state { return bytes }
                                        return nil
                                    }
                                    if !images.isEmpty {
                                        Button("仅追加新照片（\(images.count)）") {
                                            if model.appendRecoveredPhotos(images) { recovery.saved = nil }
                                        }.disabled(images.count + model.photos.count > 9)
                                    }
                                }
                                Button("保留草稿并返回") { recovery.saved = nil; recovery.closed = true; dismiss() }
                                Button("删除草稿", role: .destructive) { deleting = true }
                                    .confirmationDialog("删除本机草稿和其中的新照片？", isPresented: $deleting, titleVisibility: .visible) {
                                        Button("删除草稿", role: .destructive) { ObiHaptics.press(); recovery.saved = nil; recovery.write(nil) }
                                        Button("取消", role: .cancel) {}
                                    }
                            }
                        }.navigationTitle("本机草稿").navigationBarTitleDisplayMode(.inline)
                    }.interactiveDismissDisabled().presentationDetents([.medium, .large])
                }
            }
            .alert("本机草稿", isPresented: Binding(get: { recovery.error != nil }, set: { if !$0 { recovery.error = nil } })) {
                Button("好") { recovery.error = nil }
            } message: { Text(recovery.error ?? "") }
    }

    private struct Check: Equatable {
        let value: EntryCheckpoint
        let enabled: Bool
        let dirty: Bool
    }
}
