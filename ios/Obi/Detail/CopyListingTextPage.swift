// 上架文案二级页：Agent 按副本保存的标题和正文，只看和复制。对照 web/src/forms/detail/ListingCopyPage.tsx。
import ObiCore
import SwiftUI
import UIKit

struct ListingText: Equatable {
    let title, body: String
    let needsReview: Bool

    init?(_ record: Record) {
        let value = record.json["salesCopy"]
        guard let title = value?["title"]?.stringValue, let body = value?["body"]?.stringValue else { return nil }
        self.title = title
        self.body = listingLines(body).joined(separator: "\n")
        needsReview = value?["needsReview"]?.boolValue ?? false
    }

    /// 闲鱼只有一个描述框，标题即第一行。
    var clipboard: String { title + "\n\n" + body }
}

struct CopyListingTextPage: View {
    let record: Record?
    @State private var copied: String?
    @State private var sequence = 0

    var body: some View {
        let text = record.flatMap(ListingText.init)
        ObiDetailPage(title: "上架文案") {
            if let text {
                if text.needsReview {
                    Text("资料或照片改过，发布前请复核").obiType(.caption).foregroundStyle(ObiInk.muted)
                        .entryTransition()
                }
                ObiSection("标题", icon: .web(.moduleTag), action: AnyView(copyButton("标题", text.title))) {
                    Text(verbatim: text.title).obiType(.row, .semibold).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.vertical, 4)
                }
                let lines = text.body.components(separatedBy: "\n")
                ObiSection("正文", icon: .web(.moduleList), action: AnyView(copyButton("正文", text.body))) {
                    ObiRows {
                        ForEach(lines.indices, id: \.self) { index in
                            Text(verbatim: lines[index]).obiType(.body).lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 9)
                        }
                    }
                }
            } else { ContentUnavailableView("还没有上架文案", systemImage: "doc.text") }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let text {
                copyButton("文案", text.clipboard, primary: true)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(ObiInk.panel).entryTransition()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .ledgerAnimation(value: record)
        .task(id: sequence) {
            guard sequence > 0 else { return }
            try? await Task.sleep(for: .milliseconds(1600))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func copyButton(_ part: String, _ value: String, primary: Bool = false) -> some View {
        let done = copied == part
        return Button {
            UIPasteboard.general.string = value
            ObiHaptics.tick()
            copied = part
            sequence += 1
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    ObiIcon(.web(.copy), 16).opacity(done ? 0 : 1)
                    ObiIcon("checkmark", 16).opacity(done ? 1 : 0)
                }
                Text(primary ? "复制文案" : "复制").obiType(.control, .semibold)
            }
            .foregroundStyle(primary ? ObiInk.black : ObiInk.link)
            .padding(.horizontal, primary ? 16 : 8)
            .frame(maxWidth: primary ? .infinity : nil, minHeight: primary ? 48 : 44)
            .background {
                if primary { Color.clear.obiPanel(12, fill: ObiInk.yellow) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, primary ? 0 : -8).padding(.vertical, primary ? 0 : -8)
        .accessibilityLabel("复制" + part).accessibilityValue(done ? "已复制" : "")
        .ledgerAnimation(value: done)
    }
}
