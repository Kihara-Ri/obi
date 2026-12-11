// 单独试用录入组件，演示数据只保存在当前页面内。
#if DEBUG
import ImageIO
import SwiftUI
import UIKit

struct EntryComponentsDemo: View {
    private static let chips = [
        NeedChip(key: "medium", label: "介质"),
        NeedChip(key: "region", label: "地区"),
        NeedChip(key: "packaging", label: "包装"),
        NeedChip(key: "obi", label: "侧标")
    ]

    @State private var barcode = ""
    @State private var showScanner = false
    @State private var wantsManualEntry = false
    @State private var showManualEntry = false
    @State private var manualCode = ""
    @State private var photos: [PhotoTile] = []
    @State private var filled: Set<String> = []

    var body: some View {
        List {
            Section("条码") {
                Button("扫描条码", systemImage: "barcode.viewfinder") { showScanner = true }
                LabeledContent("扫码结果") {
                    Text(barcode.isEmpty ? "—" : barcode)
                        .monospacedDigit()
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(LedgerMotion.fade, value: barcode)
                }
            }
            Section("实物照片") {
                PhotoStrip(photos: photos, onAdd: add,
                           onRemove: { id in photos.removeAll { $0.id == id } },
                           onMove: { from, to in
                               let moved = photos.remove(at: from)
                               photos.insert(moved, at: to)
                           })
                Button("演示失败") {
                    photos.append(PhotoTile(id: UUID(), state: .failed("处理失败")))
                }
                .disabled(PhotoStripLayout.remaining(limit: 9, occupied: photos.count) == 0)
            }
            Section("缺项") {
                ForEach(Self.chips) { chip in
                    Toggle(chip.label, isOn: Binding(
                        get: { filled.contains(chip.key) },
                        set: { if $0 { filled.insert(chip.key) } else { filled.remove(chip.key) } }
                    ))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NeedChipsBar(items: Self.chips.filter { !filled.contains($0.key) }) { filled.insert($0) }
                .padding(.horizontal)
                .background(.bar, ignoresSafeAreaEdges: [])
        }
        .navigationTitle("组件演示")
        .sheet(isPresented: $showScanner, onDismiss: {
            if wantsManualEntry {
                wantsManualEntry = false
                manualCode = ""
                showManualEntry = true
            }
        }) {
            BarcodeScanSheet(onScan: { barcode = $0 }, onManualEntry: { wantsManualEntry = true })
        }
        .alert("手动输入条码", isPresented: $showManualEntry) {
            TextField("条码", text: $manualCode).keyboardType(.numberPad)
            Button("确定") {
                var gate = BarcodeScanGate()
                if let code = gate.accept(manualCode, at: .zero) { barcode = code }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func add(_ images: [Data]) {
        let added = images.map { _ in PhotoTile(id: UUID(), state: .processing) }
        photos.append(contentsOf: added)
        Task {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            for (tile, bytes) in zip(added, images) {
                guard let index = photos.firstIndex(where: { $0.id == tile.id }) else { continue }
                photos[index].state = thumbnail(bytes).map(PhotoTile.State.complete) ?? .failed("处理失败")
            }
        }
    }

    private func thumbnail(_ bytes: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 384
        ]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

#Preview("录入组件") {
    NavigationStack { EntryComponentsDemo() }
}
#endif
