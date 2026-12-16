// 对照 StatsPage、TradesPage 的 DownloadButton。沿用账本授权，文件由服务器生成。
import ObiSync
import SwiftUI

struct LedgerCSV: View {
    let model: LedgerModel
    let sales: Bool
    var backup = false
    var rowTitle: String? = nil
    @State private var downloading = false
    @State private var sharing = false
    @State private var saving = false
    @State private var document: Download?
    @State private var file: Download?
    @State private var failure = false
    @State private var notice: String?

    var body: some View {
        Button {
            guard !downloading else { return }
            sharing = backup
            downloading = true
        } label: {
            if let rowTitle {
                HStack {
                    Label(rowTitle, systemImage: backup ? "archivebox" : "tablecells")
                    Spacer()
                    if downloading { ProgressView().entryTransition() } else { Image(systemName: "arrow.down") }
                }.frame(minHeight: 44).contentShape(Rectangle())
            } else { ZStack {
                Text("导出").obiType(.body, .medium).opacity(downloading ? 0 : 1)
                if downloading { ProgressView().controlSize(.small).entryTransition() }
            }.padding(.horizontal, 14).frame(height: 40).obiFloating() }
        }.disabled(downloading).accessibilityLabel(rowTitle ?? (sales ? "导出交易 CSV" : "导出库存 CSV"))
        .contextMenu {
            if !backup {
                Button("分享 CSV", systemImage: "square.and.arrow.up") {
                    guard !downloading else { return }
                    sharing = true
                    downloading = true
                }
            }
        }
        .onChange(of: document?.url) { previous, _ in
            if let previous { Download.remove(previous) }
        }
        .fileMover(isPresented: $saving, file: document?.url) { result in
            document = nil
            switch result {
            case .success(let url): notice = url.lastPathComponent
            case .failure(let error): failure = (error as? CocoaError)?.code != .userCancelled
            }
        } onCancellation: {
            document = nil
        }
        .ledgerAnimation(value: downloading)
        .onChange(of: file?.url) { previous, _ in
            if let previous { Download.remove(previous) }
        }
        .sheet(item: $file) { download in
            CSVShare(file: download) { success, error in
                if success && !error { notice = download.url.lastPathComponent }
                if error { failure = true }
                file = nil
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let notice {
                Text("已导出 \(notice)").font(.footnote).fixedSize().padding(10).obiPanel()
                    .offset(y: 48).entryTransition().allowsHitTesting(false)
            }
        }
        .ledgerAnimation(value: notice)
        .task(id: notice) {
            guard notice != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            notice = nil
        }
        .alert("无法导出", isPresented: $failure) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.isLocalSample ? "文件由服务器生成，请先登录账本。" : "请检查网络和登录状态后重试。")
        }
        .task(id: downloading) {
            guard downloading else { return }
            defer { downloading = false }
            guard let client = model.apiClient else { failure = true; return }
            do {
                let response = try await client.get(backup ? "/api/backup" : "/api/export", query: sales ? [.init(name: "scope", value: "sales")] : [])
                try Task.checkCancellation()
                guard model.apiClient === client, response.statusCode == 200,
                      response.header("Content-Type")?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() == (backup ? "application/zip" : "text/csv"),
                      !response.body.isEmpty else { failure = true; return }
                let name = backup ? "obi-backup.zip" : CSVFilename.parse(response.header("Content-Disposition"), sales: sales)
                if sharing {
                    file = try Download(data: response.body, name: name)
                } else {
                    document = try Download(data: response.body, name: name)
                    saving = true
                }
            } catch { if !Task.isCancelled { failure = true } }
        }
    }

    private final class Download: Identifiable {
        let url: URL
        init(data: Data, name: String) throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            url = folder.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        }
        static func remove(_ url: URL) {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        deinit { Self.remove(url) }
    }

    private struct CSVShare: UIViewControllerRepresentable {
        let file: Download
        let completion: @MainActor (Bool, Bool) -> Void
        func makeUIViewController(context: Context) -> UIActivityViewController {
            let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
            controller.completionWithItemsHandler = { _, done, _, error in
                completion(done, error != nil)
            }
            return controller
        }
        func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
    }
}

// 与 export_csv 的两个下载名对应。拒绝路径、错误的范围和非 CSV 后缀。
enum CSVFilename {
    static func parse(_ disposition: String?, sales: Bool) -> String {
        let stem = sales ? "sales" : "albums"
        for field in disposition?.split(separator: ";").dropFirst() ?? [] {
            let parts = field.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "filename" else { continue }
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\"") { name = String(name.dropFirst().dropLast()) }
            if name.range(of: "^\(stem)-[0-9]{8}\\.csv\\z", options: .regularExpression) != nil { return name }
        }
        return "\(stem).csv"
    }
}
