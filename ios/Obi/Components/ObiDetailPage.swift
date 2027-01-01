// 二级查看页共用的骨架：页面底色、分组标题、「标签 — 值」行、编辑入口和备注块。
// 对照 web/src/forms/DetailDrawer.css 的 .detail-page 与 forms/detail/Rows.tsx。查看页推入导航栈，编辑用 obiEditSheet 弹出。
import SwiftUI

struct ObiDetailPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .labeledContentStyle(ObiRowStyle())
        .obiType(.body).foregroundStyle(ObiInk.text).tint(ObiInk.link)
        .background(ObiInk.panel)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

/// 分组卡片：图标、标题、右上角的编辑入口，内容在下面。对照 web/src/forms/detail/DetailSection.tsx。
struct ObiSection<Content: View>: View {
    let title: String
    let icon: ObiGlyph
    let edit: ObiSectionEdit?
    let action: AnyView?
    @ViewBuilder let content: () -> Content

    init(_ title: String, icon: ObiGlyph, edit: ObiSectionEdit? = nil, action: AnyView? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.icon = icon
        self.action = action
        self.edit = edit
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ObiIcon(icon, 16).foregroundStyle(ObiInk.muted).frame(width: 28, height: 28)
                    .background(ObiInk.surface3, in: .rect(cornerRadius: 8))
                Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                action
                if let edit { ObiEditLink(edit, title: "编辑").entryTransition() }
            }
            .padding(.bottom, 6)
            content()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .obiPanel(fill: ObiInk.track)
        .ledgerAnimation(value: edit?.label)
    }
}

/// label 是读屏用的完整名称，如「编辑买入信息」。
struct ObiSectionEdit {
    let label: String
    var enabled = true
    let run: () -> Void
}

/// 铅笔加短文字的编辑入口，点按范围比看起来大。
struct ObiEditLink: View {
    let edit: ObiSectionEdit
    let title: String

    init(_ edit: ObiSectionEdit, title: String) {
        self.edit = edit
        self.title = title
    }

    var body: some View {
        Button(action: edit.run) {
            HStack(spacing: 5) {
                ObiIcon(.web(.pen), 14)
                Text(title).obiType(.control, .semibold)
            }
            .foregroundStyle(ObiInk.link).fixedSize()
            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, -10).padding(.vertical, -8)
        .disabled(!edit.enabled).opacity(edit.enabled ? 1 : 0.45).ledgerAnimation(value: edit.enabled)
        .accessibilityLabel(edit.label)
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
    /// 写在值下面的一行小字，说明这个数怎么来的。
    var details: [String: String] = [:]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let values = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
        let rows = fields.compactMap { name, value in value?.whenFilled.map { Field(id: name, value: $0) } }
        ObiRows {
            ForEach(rows) { row in
                LabeledContent {
                    VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                        values {
                            Text(row.value).fontWeight(strong.contains(row.id) ? .bold : nil)
                                .fixedSize(horizontal: false, vertical: true)
                            if let note = notes[row.id] {
                                Text(note).obiType(.detail).foregroundStyle(ObiInk.faint)
                            }
                        }
                        if let detail = details[row.id] {
                            Text(detail).obiType(.caption).foregroundStyle(ObiInk.muted)
                                .fixedSize(horizontal: false, vertical: true).entryTransition()
                        }
                    }
                    .contentTransition(.opacity)
                } label: { Text(row.id) }
            }
        }
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: notes)
        .ledgerAnimation(value: details)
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
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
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
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
