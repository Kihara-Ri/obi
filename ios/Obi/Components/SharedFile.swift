// 写到临时目录的文件和系统分享面板，对照 web/src/core/download.ts。文件随对象释放删除。
import SwiftUI
import UIKit

final class SharedFile: Identifiable {
    let url: URL

    init(data: Data, name: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        url = folder.appending(path: name.replacingOccurrences(of: "/", with: "-"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

struct FileShareSheet: UIViewControllerRepresentable {
    let file: SharedFile
    /// 是否已分享，是否出错。
    let completion: @MainActor (Bool, Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, error in completion(done, error != nil) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
