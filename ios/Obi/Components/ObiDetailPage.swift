// 二级查看页共用的骨架：页面底色、分组标题、「标签 — 值」行、编辑入口和备注块。
// 对照 web/src/forms/DetailDrawer.css 的 .detail-page 与 forms/detail/Rows.tsx。查看页推入导航栈，编辑用 obiEditSheet 弹出。
import SwiftUI

struct ObiDetailPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .labeledContentStyle(ObiRowStyle())
        .obiType(.body).foregroundStyle(ObiInk.text).tint(ObiInk.link)
        .background(ObiInk.panel)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

struct ObiSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                .padding(.top, 20).padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 在相邻行之间画分隔线，末行不画。行本身用 LabeledContent。
struct ObiRows<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group(subviews: content()) { rows in
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    VStack(spacing: 0) {
                        if row.id != rows.first?.id { ObiInk.line.frame(height: 1) }
                        row
                    }
                    .entryTransition()
                }
            }
        }
    }
}

/// 空值整行隐藏。strong 加粗结论行，notes 在值后补一段浅色小字。
struct ObiFieldRows: View {
    let fields: [(String, String?)]
    var strong: Set<String> = []
    var notes: [String: String] = [:]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let values = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
        let rows = fields.compactMap { name, value in value?.whenFilled.map { Field(id: name, value: $0) } }
        ObiRows {
            ForEach(rows) { row in
                LabeledContent {
                    values {
                        Text(row.value).fontWeight(strong.contains(row.id) ? .bold : nil)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = notes[row.id] {
                            Text(note).obiType(.detail).foregroundStyle(ObiInk.faint)
                        }
                    }
                    .contentTransition(.opacity)
                } label: { Text(row.id) }
            }
        }
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: notes)
    }

    private struct Field: Identifiable, Equatable {
        let id: String
        let value: String
    }
}

struct ObiRowStyle: LabeledContentStyle {
    @Environment(\.dynamicTypeSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 18))
        layout {
            configuration.label.obiType(.caption).foregroundStyle(ObiInk.faint)
            configuration.content.obiType(.body).foregroundStyle(ObiInk.text).monospacedDigit()
                .multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing)
                .frame(maxWidth: .infinity, alignment: size.isAccessibilitySize ? .leading : .trailing)
        }
        .padding(.horizontal, 2).padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}

/// 分组末尾的编辑入口，紧跟它要改的内容。
struct ObiEntryButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                Spacer()
                Image(systemName: "chevron.right").obiType(.control, .medium).foregroundStyle(ObiInk.muted)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .obiPanel(fill: ObiInk.track).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 8)
        .opacity(enabled ? 1 : 0.45).ledgerAnimation(value: enabled)
    }
}

struct ObiNote: View {
    var label: String?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label { Text(label).obiType(.detail, .semibold).foregroundStyle(ObiInk.faint) }
            Text(text).obiType(.control).foregroundStyle(ObiInk.text).contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13).padding(.vertical, 10)
        .background(ObiInk.track, in: .rect(cornerRadius: WebMetric.smallRadius))
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }
}
