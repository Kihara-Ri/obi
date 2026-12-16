// 对照 core/backup-file.ts 与 ConfirmForm。只检查包头和账本摘要，完整性由服务器核验。
import Foundation
import ObiSync
import SwiftUI
import UniformTypeIdentifiers

final class BackupPreview: Identifiable, Sendable {
    let file: URL
    let archive: Bool
    let summary: String

    init(source: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.copyItem(at: source, to: copy)
        do {
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copy.path)
            let handle = try FileHandle(forReadingFrom: copy)
            defer { try? handle.close() }
            let length = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
            let header = try handle.read(upToCount: 4)
            try handle.seek(toOffset: 0)
            archive = header == Data([80,75,3,4])
            let ledger: Data
            if archive {
                let manifest = try Self.entry(handle, "manifest.json", limit: 64 << 20)
                guard try JSONDecoder().decode(Header.self, from: manifest).format == "album-ledger-archive" else {
                    throw Failure.invalid
                }
                ledger = try Self.entry(handle, "ledger.json", limit: 512 << 20)
            } else {
                guard length <= 512 << 20, let data = try handle.readToEnd() else { throw Failure.invalid }
                ledger = data
            }
            summary = try Self.describe(ledger)
            file = copy
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: file) }

    enum Failure: Error { case invalid }
    private struct Header: Decodable { let format: String }
    private struct Skip: Decodable {}
    private struct Ledger: Decodable {
        let format: String
        let createdAt: String?
        let records, sales: [Skip]
        let shipments: [Skip]?
    }
    static func describe(_ bytes: Data) throws -> String {
        let ledger = try JSONDecoder().decode(Ledger.self, from: bytes)
        guard ledger.format == "album-ledger" else { throw Failure.invalid }
        let date = ledger.createdAt?.replacingOccurrences(of: "T", with: " ") ?? "—"
        return "备份日期  \(date)\n\(ledger.records.count) 张专辑、\(ledger.shipments?.count ?? 0) 个包裹和 \(ledger.sales.count) 笔交易。"
    }
    private static func entry(_ handle: FileHandle, _ name: String, limit: Int) throws -> Data {
        guard let h = try handle.read(upToCount: 30), h.count == 30 else { throw Failure.invalid }
        func word(_ i: Int) -> Int { Int(h[i]) + (Int(h[i + 1]) << 8) }
        let length = word(18) + (word(20) << 16)
        guard h.prefix(4) == Data([80,75,3,4]), word(6) & 9 == 0, word(8) == 0,
              length > 0, length <= limit,
              try handle.read(upToCount: word(26)) == Data(name.utf8) else { throw Failure.invalid }
        try handle.seek(toOffset: handle.offset() + UInt64(word(28)))
        guard let data = try handle.read(upToCount: length), data.count == length else { throw Failure.invalid }
        return data
    }
}

struct BackupRestore: View {
    let model: LedgerModel
    @State private var selecting = false
    @State private var preview: BackupPreview?
    @State private var busy = false
    @State private var message = ""
    @State private var acknowledged = false

    var body: some View {
        Button {
            selecting = true
        } label: {
            HStack {
                Label("用备份文件恢复", systemImage: "arrow.counterclockwise")
                Spacer()
                if busy { ProgressView().entryTransition() }
            }.foregroundStyle(ObiInk.red).frame(minHeight: 44).contentShape(Rectangle())
        }.disabled(busy)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.zip, .json]) { result in
            guard let source = try? result.get() else { return }
            busy = true
            message = ""
            Task {
                defer { busy = false }
                do {
                    let copy = try await Task.detached { try BackupPreview(source: source) }.value
                    acknowledged = false
                    preview = copy
                } catch { message = "无法识别这个文件，请选 Obi 的完整备份。" }
            }
        }
        .sheet(item: $preview) { item in
            VStack(alignment: .leading, spacing: 18) {
                Text("恢复完整备份").font(.headline)
                Text(item.summary)
                Text(item.archive ? "将替换当前账本、照片和封面。" : "旧版备份只替换账本，现有照片保留不动。")
                Text("恢复前会自动保存当前数据。").foregroundStyle(ObiInk.muted)
                Toggle("我确认用此备份替换当前数据", isOn: $acknowledged)
                if !model.pending.isEmpty { Text("请先处理待发记录。").foregroundStyle(ObiInk.red) }
                if model.phase != .idle { Text("请先连接服务器并完成同步。") }
                HStack {
                    Button("取消") { preview = nil }
                    Spacer()
                    Button(busy ? "恢复中…" : "确认恢复", role: .destructive) { restore(item) }
                        .disabled(!acknowledged || !model.pending.isEmpty || model.phase != .idle)
                }.buttonStyle(.bordered)
            }.padding(22).disabled(busy).interactiveDismissDisabled(busy)
                .presentationDetents([.medium, .large]).ledgerAnimation(value: busy)
                .ledgerAnimation(value: model.phase).ledgerAnimation(value: model.pending.count)
        }
        Text(message.isEmpty ? "会替换当前账本和照片" : message)
            .font(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity).ledgerAnimation(value: message)
    }

    private func restore(_ item: BackupPreview) {
        guard !busy, acknowledged, model.pending.isEmpty, model.phase == .idle, let client = model.apiClient else { return }
        busy = true
        Task {
            defer { busy = false; preview = nil }
            do {
                _ = try await client.restoreBackup(file: item.file, archive: item.archive)
                await model.refresh()
                guard model.apiClient === client else { return }
                message = model.phase == .idle ? "已恢复备份。" : "服务器已恢复，请重新同步。"
            } catch { message = "未能确认恢复结果，请刷新核对账本后再操作。" }
        }
    }
}
