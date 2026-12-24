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
    let urls: [URL]
    /// 是否已分享，是否出错。
    let completion: @MainActor (Bool, Bool) -> Void

    init(urls: [URL], completion: @escaping @MainActor (Bool, Bool) -> Void) {
        self.urls = urls
        self.completion = completion
    }

    /// 文件由调用方的状态持有，面板关闭后才释放。
    init(file: SharedFile, completion: @escaping @MainActor (Bool, Bool) -> Void) {
        self.init(urls: [file.url], completion: completion)
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, error in completion(done, error != nil) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
