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
        self.body = body
        needsReview = value?["needsReview"]?.boolValue ?? false
    }

    /// 闲鱼只有一个描述框，标题即第一行。
    var clipboard: String { title + "\n\n" + body }
}

struct CopyListingTextPage: View {
    let record: Record?
    @State private var copied = 0

    var body: some View {
        ObiDetailPage(title: "上架文案") {
            if let text = record.flatMap(ListingText.init) {
                if text.needsReview {
                    Text("资料或照片改过，发布前请复核").obiType(.caption).foregroundStyle(ObiInk.muted)
                }
                Text(text.title).obiType(.row, .semibold).foregroundStyle(ObiInk.text).textSelection(.enabled)
                Text(text.body).obiType(.body).foregroundStyle(ObiInk.text).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    UIPasteboard.general.string = text.clipboard
                    ObiHaptics.tick()
                    copied += 1
                } label: {
                    Text(copied > 0 ? "已复制" : "复制文案").contentTransition(.opacity)
                        .obiType(.control).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.bordered).ledgerAnimation(value: copied)
            } else { ContentUnavailableView("还没有上架文案", systemImage: "doc.text") }
        }
        .toolbar(.hidden, for: .tabBar)
        .ledgerAnimation(value: record)
    }
}
