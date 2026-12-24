// 列出一批包裹的标签，生成 PDF 后交给系统分享面板打印或存下，对照 web/src/forms/LabelSheetForm.tsx 和 core/label-sheet.ts。
import ObiCore
import ObiFlow
import SwiftUI

struct ShipmentLabelView: View {
    let shipment: Shipment
    let read: ShipmentReadModel

    @State private var file: SharedFile?
    @State private var sharing: SharedFile?
    @State private var generating = false
    @State private var leaving = false
    @State private var error: String?

    var body: some View {
        let labels = LabelSheet.labels(for: shipment, in: read)
        ObiPanelForm(title: "打印标签", submitTitle: generating ? "正在生成…" : file == nil ? "生成 PDF" : "分享 PDF",
                     canSubmit: !labels.isEmpty, busy: generating, message: error, leaving: $leaving,
                     submit: { if let file { sharing = file } else { generate(labels) } }) {
            Section {
                ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(label.code).obiType(.control, .semibold).monospacedDigit().foregroundStyle(ObiInk.text).fixedSize()
                        Text("\(label.artist) — \(label.title)").obiType(.control).foregroundStyle(ObiInk.muted).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { ShipmentNote(LabelSheet.instructions(count: labels.count)).obiFormMargin(bottom: 12) }
        }
        .obiEditPanel(height: 0.62)
        // 系统分享面板里自带「打印」，取消分享后文件留着，按钮仍可再点。
        .sheet(item: $sharing) { file in
            FileShareSheet(file: file) { done, failed in
                sharing = nil
                if failed { error = "分享失败，请重试" } else if done { leaving = true }
            }
            .presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.success, trigger: file != nil)
        .sensoryFeedback(.error, trigger: error) { _, message in message != nil }
    }

    private func generate(_ labels: [ShipmentLabel]) {
        generating = true
        error = nil
        Task {
            defer { generating = false }
            do {
                let data = try await Task.detached { try LabelSheet.render(labels) }.value
                let ready = try SharedFile(data: data, name: LabelSheet.filename(batch: shipment.batch ?? ""))
                file = ready
                sharing = ready
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
