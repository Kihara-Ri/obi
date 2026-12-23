// 系统分享与 AirPrint 使用同一份文件，对照 web/src/forms/LabelSheetForm.tsx 和 core/label-sheet.ts。
import CoreTransferable
import ObiCore
import ObiFlow
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ShipmentLabelView: View {
    let shipment: Shipment
    let read: ShipmentReadModel

    @Environment(\.dismiss) private var dismiss
    @State private var file: ShipmentLabelPDF?
    @State private var generating = false
    @State private var error: String?

    var body: some View {
        let labels = LabelSheet.labels(for: shipment, in: read)
        ObiList {
            Section {
                Text(LabelSheet.instructions(count: labels.count))
                    .obiType(.control)
                ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                    VStack(alignment: .leading) {
                        Text(label.code).obiType(.body, .semibold).monospacedDigit()
                        Text("\(label.artist) — \(label.title)")
                    }
                }
            }
            if let file {
                ShareLink(item: file, preview: SharePreview(Text(file.name))) {
                    Label("分享 PDF", systemImage: "square.and.arrow.up")
                }
                .entryTransition()
                if UIPrintInteractionController.isPrintingAvailable {
                    Button("打印 PDF", systemImage: "printer") { printPDF(file) }.entryTransition()
                }
            }
        }
        .navigationTitle("打印标签")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(file == nil ? "取消" : "完成") { dismiss() }.disabled(generating)
            }
            if file == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button(generating ? "正在生成…" : "生成 PDF") { generate(labels) }
                        .disabled(generating || labels.isEmpty)
                }
            }
        }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
        .ledgerAnimation(value: file != nil)
        .ledgerAnimation(value: generating)
        .sensoryFeedback(.success, trigger: file != nil)
        .sensoryFeedback(.error, trigger: error) { _, message in message != nil }
        .interactiveDismissDisabled(generating)
    }

    private func generate(_ labels: [ShipmentLabel]) {
        generating = true
        Task {
            defer { generating = false }
            do {
                let data = try await Task.detached { try LabelSheet.render(labels) }.value
                file = ShipmentLabelPDF(data: data, name: LabelSheet.filename(batch: shipment.batch ?? ""))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func printPDF(_ file: ShipmentLabelPDF) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = file.name
        info.orientation = .portrait
        info.outputType = .general
        controller.printInfo = info
        controller.printingItem = file.data
        if !controller.present(animated: true, completionHandler: { _, _, failure in
            if let failure { error = failure.localizedDescription }
        }) {
            error = "无法打开系统打印"
        }
    }
}

private struct ShipmentLabelPDF: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }
            .suggestedFileName { $0.name }
    }
}
