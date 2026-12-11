// 用系统相机和相册取得照片字节，缩略图状态与上传由调用方持有。
import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// 可添加、删除和排序的横向实物照片条。
struct PhotoStrip: View {
    /// 调用方当前的照片槽位，所有状态均占用名额。
    let photos: [PhotoTile]
    /// 可容纳的照片数，默认与网页相同。
    var limit = 9
    /// 按选择顺序交付本次成功读取的照片字节。
    let onAdd: ([Data]) -> Void
    /// 按稳定标识删除照片。
    let onRemove: (UUID) -> Void
    /// 将起始索引处的照片移到目标索引，索引从零开始。
    let onMove: (_ from: Int, _ to: Int) -> Void
    /// 系统相册交接字节期间通知表单，避免照片还没交付就保存。
    var onImporting: (Bool) -> Void = { _ in }

    private struct ImportResult {
        var images: [Data] = []
        var failedCount = 0
    }

    @ScaledMetric(relativeTo: .caption) private var tileSize = 88.0
    @Environment(\.openURL) private var openURL
    @State private var showLibrary = false
    @State private var selection: [PhotosPickerItem] = []
    @State private var importTask: Task<Void, Never>?
    @State private var showCamera = false
    @State private var cameraResult: PhotoCameraPicker.Result?
    @State private var showCameraDenied = false
    @State private var importMessage: String?

    private var remaining: Int { PhotoStripLayout.remaining(limit: limit, occupied: photos.count) }
    private var ids: [UUID] { photos.map(\.id) }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    cell(photo, position: index + 1)
                        .transition(.opacity)
                }
                if remaining > 0 {
                    addMenu.transition(.opacity)
                }
            }
            .ledgerAnimation(value: ids)
            .ledgerAnimation(value: remaining > 0)
        }
        .scrollIndicators(.hidden)
        .photosPicker(isPresented: $showLibrary, selection: $selection, maxSelectionCount: max(1, remaining),
                      selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current)
        .onChange(of: selection) { _, items in beginImport(items) }
        .fullScreenCover(isPresented: $showCamera, onDismiss: finishCamera) {
            PhotoCameraPicker { result in
                cameraResult = result
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .alert("照片未全部添加", isPresented: Binding(
            get: { importMessage != nil }, set: { if !$0 { importMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
        .alert("没有相机权限", isPresented: $showCameraDenied) {
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func cell(_ photo: PhotoTile, position: Int) -> some View {
        Menu {
            photoActions(for: photo.id)
        } label: {
            PhotoTileView(tile: photo, size: tileSize)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(position) 张实物照片")
        .accessibilityValue(photo.state.accessibilityValue)
        .accessibilityActions { photoActions(for: photo.id) }
    }

    @ViewBuilder
    private func photoActions(for id: UUID) -> some View {
        ForEach(PhotoStripLayout.Move.allCases, id: \.self) { action in
            if let move = PhotoStripLayout.move(action, photo: id, in: ids) {
                Button(action.title) { onMove(move.from, move.to) }
            }
        }
        Button("删除", systemImage: "trash", role: .destructive) { onRemove(id) }
    }

    private var addMenu: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("拍照", systemImage: "camera") { Task { await openCamera() } }
            }
            Button("从相册选择", systemImage: "photo.on.rectangle") { showLibrary = true }
        } label: {
            ZStack {
                if selection.isEmpty {
                    Label("添加", systemImage: "plus").font(.caption)
                } else {
                    ProgressView()
                }
            }
            .animation(LedgerMotion.fade, value: selection.isEmpty)
            .frame(width: tileSize, height: tileSize)
            .background(.quaternary, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(selection.isEmpty ? "添加照片" : "读取照片中")
        .disabled(!selection.isEmpty)
    }

    private func openCamera() async {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let granted = if permission == .notDetermined {
            await AVCaptureDevice.requestAccess(for: .video)
        } else {
            permission == .authorized
        }
        if granted {
            showCamera = true
        } else {
            showCameraDenied = true
        }
    }

    private func finishCamera() {
        defer { cameraResult = nil }
        switch cameraResult {
        case .captured(let bytes): deliver(ImportResult(images: [bytes]))
        case .failed: deliver(ImportResult(failedCount: 1))
        case .cancelled, nil: break
        }
    }

    private func loadSelection(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        var result = ImportResult()
        for item in items {
            guard !Task.isCancelled else { return }
            do {
                if let bytes = try await item.loadTransferable(type: Data.self), !bytes.isEmpty {
                    result.images.append(bytes)
                } else {
                    result.failedCount += 1
                }
            } catch {
                result.failedCount += 1
            }
        }
        guard !Task.isCancelled else { return }
        deliver(result)
        onImporting(false)
        selection = []
    }

    private func beginImport(_ items: [PhotosPickerItem]) {
        importTask?.cancel()
        guard !items.isEmpty else { importTask = nil; onImporting(false); return }
        // 离开当前行的可见范围时仍要交付照片，保存按钮等待导入结果。
        onImporting(true)
        importTask = Task { await loadSelection(items) }
    }

    private func deliver(_ result: ImportResult) {
        let images = Array(result.images.prefix(remaining))
        if !images.isEmpty { onAdd(images) }
        let skipped = result.images.count - images.count
        if result.failedCount > 0 || skipped > 0 {
            var reasons: [String] = []
            if result.failedCount > 0 { reasons.append("\(result.failedCount) 张照片读取失败。") }
            if skipped > 0 { reasons.append("\(skipped) 张照片超过照片上限。") }
            importMessage = reasons.joined()
        }
    }
}
