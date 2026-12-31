// 查询结果的附属行：各资料库结果与单库重试、返回上次结果、重读曲目。对照 web/src/forms/record/SourceRows.tsx。
import ObiCore
import ObiEntry
import SwiftUI

/// 状态行与候选列表之间的两行。
struct EntryResultRows: View {
    let model: RecordEntryModel

    var body: some View {
        Group {
            if !model.sourceRows.isEmpty { EntrySourceRows(model: model).entryTransition() }
            if EntryResultBar.visible(model) { EntryResultBar(model: model).entryTransition() }
        }
        .ledgerAnimation(value: model.sourceStates)
        .ledgerAnimation(value: model.previous)
    }
}

private struct EntrySourceRows: View {
    let model: RecordEntryModel

    var body: some View {
        VStack(spacing: 4) {
            ForEach(model.sourceRows, id: \.key) { row in
                let failed = row.state != "found" && row.state != "none"
                HStack(spacing: 8) {
                    Image(systemName: failed ? "exclamationmark" : "checkmark")
                        .foregroundStyle(failed ? ObiInk.warning : ObiInk.green).accessibilityHidden(true)
                    Text("\(row.label)　\(detail(row.label, row.state))").foregroundStyle(ObiInk.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if failed {
                        Button(model.retryingSource == row.key ? "重试中…" : "只重试这个") {
                            ObiHaptics.tick()
                            Task { await model.retrySource(row.key) }
                        }
                        .buttonStyle(.borderless).foregroundStyle(ObiInk.link).disabled(!model.retryingSource.isEmpty)
                    }
                }
                .obiType(.control).frame(minHeight: 32)
            }
        }
        .padding(12).obiPanel(fill: ObiInk.track)
        .ledgerAnimation(value: model.retryingSource)
    }

    private func detail(_ label: String, _ state: String) -> String {
        switch state {
        case "found": "有结果"
        case "none": "没有"
        default: state.replacingOccurrences(of: label, with: "").trimmingCharacters(in: .whitespaces)
        }
    }
}

/// 状态行下面的一行小操作。
private struct EntryResultBar: View {
    let model: RecordEntryModel

    static func visible(_ model: RecordEntryModel) -> Bool {
        model.previous != nil && !model.busy && (model.phase == .bound || model.phase == .choosing)
            || model.message == "曲目详情暂不可用"
    }

    var body: some View {
        HStack {
            if model.message == "曲目详情暂不可用" {
                Button("重读曲目") { ObiHaptics.tick(); Task { await model.retryDetail() } }
            }
            Spacer(minLength: 0)
            if let previous = model.previous, model.phase == .bound {
                Button("‹ 返回 \(previous.candidates.count) 个结果") { ObiHaptics.tick(); model.backToResults() }
            } else if model.previous != nil, model.phase == .choosing {
                Button("保留刚才选的") { ObiHaptics.tick(); model.keepChosen() }
            }
        }
        .buttonStyle(.borderless).obiType(.control, .semibold).foregroundStyle(ObiInk.link)
        .frame(minHeight: 34)
    }
}
