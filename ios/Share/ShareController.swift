// 系统分享只收查询素材。图片在扩展内读条码，原图不写入收件箱。
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import OSLog

final class ShareController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard children.isEmpty else { return }
        let inputs = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = inputs.flatMap { $0.attachments ?? [] }
        let host = UIHostingController(rootView: SharePreview(providers: providers, fallback: inputs.first?.attributedContentText?.string ?? "") { [weak self] saved in
            if saved { self?.extensionContext?.completeRequest(returningItems: nil) }
            else { self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

private struct SharePreview: View {
    let providers: [NSItemProvider]
    let fallback: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let finish: (Bool) -> Void
    @State private var text = ""
    @State private var loading = true
    @State private var saving = false
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if loading { ProgressView() }
                    else { TextField("条码、编号或专辑名", text: $text, axis: .vertical).lineLimit(1...6) }
                } header: { Text("查询内容") } footer: {
                    Text("仅保存在本机。打开 Obi 的分享收件箱后可编辑并查询。")
                }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("存到 Obi").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { finish(false) }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let item = InboxItem(text), !saving else { return }
                        saving = true
                        Task {
                            do {
                                try await Task.detached { try item.save() }.value
                                finish(true)
                            } catch { saving = false; message = error.localizedDescription }
                        }
                    }.disabled(saving || loading || InboxItem(text) == nil)
                }
            }
        }
        .task {
            let raw = await extract()
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("file:") ? "" : raw
            withAnimation(reduceMotion ? nil : .default) {
                loading = false
                text = value
                if value.isEmpty { message = "没有读到唯一条码或文字，请手动输入。" }
            }
        }
        .animation(reduceMotion ? nil : .default, value: message)
        .onChange(of: text) { message = text.utf8.count > 2048 ? "内容过长，请缩短后保存。" : "" }
    }

    private func extract() async -> String {
        for provider in providers where provider.canLoadObject(ofClass: NSURL.self) {
            let link: String? = await withCheckedContinuation { continuation in
                provider.loadObject(ofClass: NSURL.self) { object, _ in
                    let url = object as? URL
                    continuation.resume(returning: ["https", "http"].contains(url?.scheme?.lowercased() ?? "") ? url?.absoluteString : nil)
                }
            }
            if let link { return link }
        }
        // 分享文件也可能声明文本类型，先读图片，避免把临时文件地址填进查询框。
        if let imageProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            return await barcode(from: imageProvider) ?? ""
        }
        for provider in providers where provider.canLoadObject(ofClass: NSString.self) {
            let value: String? = await withCheckedContinuation { continuation in
                provider.loadObject(ofClass: NSString.self) { object, _ in
                    continuation.resume(returning: object as? String)
                }
            }
            if let value, !value.isEmpty { return value }
        }
        if !fallback.isEmpty { return fallback }
        for type in [UTType.url, .text] {
            guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) }) else { continue }
            let data: Data? = await withCheckedContinuation { continuation in
                let identifier = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: type) == true }
                provider.loadDataRepresentation(forTypeIdentifier: identifier ?? type.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            guard let data else { continue }
            if type == .url {
                if let url = URL(dataRepresentation: data, relativeTo: nil),
                   ["http", "https"].contains(url.scheme?.lowercased()) { return url.absoluteString }
            } else if type == .text {
                return String(data: data, encoding: .utf8) ?? ""
            }
        }
        return ""
    }

    private func barcode(from provider: NSItemProvider) async -> String? {
        // 具体格式使用 ImageIO 限制解码尺寸。public.image 可能是归档对象，不能直接当成 PNG。
        for type in provider.registeredTypeIdentifiers where UTType(type)?.conforms(to: .image) == true {
            guard type != UTType.image.identifier else { continue }
            let data: Data? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, let code = await Task.detached(operation: { SharedBarcode.decode(data) }).value {
                return code
            }
        }
        return await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                // 分享宿主可以给出临时文件，须在回调结束前读取。
                if let pixels = (item as? UIImage)?.cgImage {
                    Task.detached { continuation.resume(returning: SharedBarcode.decode(pixels)) }
                    return
                }
                var bytes = item as? Data
                if let url = item as? URL, url.isFileURL { bytes = try? Data(contentsOf: url) }
                if let bytes {
                    Task.detached { continuation.resume(returning: SharedBarcode.decode(bytes)) }
                    return
                }
                #if DEBUG
                Logger().notice("ObiShare: unsupported image representation")
                #endif
                continuation.resume(returning: nil)
            }
        }
    }
}
