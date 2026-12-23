// 在系统大号 sheet 内扫码，成功后等高亮可见再退场。
import SwiftUI

/// 由调用方通过 sheet 呈现，一次只提交一个条码。
struct BarcodeScanSheet: View {
    /// 选择扫码结果后的回调。
    let onScan: (String) -> Void
    /// 选择手动输入后的回调。
    let onManualEntry: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var result: String?
    @State private var scannerReady = false

    var body: some View {
        NavigationStack {
            BarcodeScannerView(
                acceptsScans: result == nil,
                onScan: { code in if result == nil { result = code } },
                onManualEntry: {
                    dismiss()
                    onManualEntry()
                },
                onReadinessChange: { scannerReady = $0 }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if scannerReady {
                        Text("对准封底或侧标上的条码")
                            .obiType(.control)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(.regularMaterial)
                            .transition(.opacity)
                    }
                }
                .animation(LedgerMotion.fade, value: scannerReady)
            }
            .navigationTitle("扫描条码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(result != nil)
                }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(result != nil)
        .task(id: result) {
            guard let result else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            dismiss()
            onScan(result)
        }
    }
}
