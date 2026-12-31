// 具体发行版的展开、复制和选用，对照 web/src/pages/LookupCard.tsx 与 components/ReleaseCandidateCard/ReleaseCandidateCard.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI
import UIKit

struct LookupCandidateRow: View {
    let candidate: ReleaseCandidate
    let context: LookupResultContext
    let owned: String
    var tag: String?
    var album: CatalogAlbum?

    @State private var open = false
    @State private var showDetails = false
    @State private var details: JSONValue?
    @State private var detailError: String?
    @State private var asksMedium = false
    @State private var chosen: Medium?
    @State private var request: Work?

    private var current: JSONValue { details ?? candidate.releaseInfo }
    private var targetID: String? { context.session.target?.id }
    private var busy: Bool { request != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ObiReveal(open: open) { expanded }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .obiPanel(16, fill: album == nil ? ObiInk.track : ObiInk.panel)
        .onChange(of: targetID) { _, _ in
            if request?.action == .adopt { request = nil }
            asksMedium = false
            chosen = nil
        }
        .task(id: request) {
            guard let work = request else { return }
            let resolved = await loadDetails()
            guard !Task.isCancelled, work == request else { return }
            request = nil
            switch work.action {
            case .details: break
            case .copy, .question: copy(resolved, question: work.action == .question)
            case .adopt: adopt(resolved)
            }
        }
        .ledgerAnimation(value: open)
        .ledgerAnimation(value: showDetails)
        .ledgerAnimation(value: details)
        .ledgerAnimation(value: detailError)
        .ledgerAnimation(value: asksMedium)
        .ledgerAnimation(value: busy)
    }

    private var header: some View {
        let summary = ReleaseInfo(candidate.releaseInfo)
        let publicArt = candidate.coverSmall.whenFilled ?? candidate.cover.whenFilled ?? album?.cover
        let own = UUID(uuidString: candidate.id).flatMap { _ in
            URL(string: "https://coverartarchive.org/release/\(candidate.id)/front-250")
        }
        let fallback = publicArt.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } ?? album?.caaURL
        return Button { ObiHaptics.tick(); open.toggle() } label: {
            HStack(spacing: 12) {
                LookupThumbnailFallback(primary: own, fallback: fallback, side: 48).accessibilityHidden(true)
                EntryReleaseSummary(title: summary.catalogNumber?.whenFilled ?? candidate.title, artist: "",
                                    info: candidate.releaseInfo, sources: candidateSources(candidate).joined(separator: " · "),
                                    tag: tag)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ObiFoldMark(open: open)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "已展开" : "已收起")
        .accessibilityHint(open ? "收起版本资料" : "展开版本资料")
        .contextMenu { copyActions }
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text([displayReleaseTitle(candidate.title), candidate.artist].filter { !$0.isEmpty }.joined(separator: " · "))
                    .obiType(.control).foregroundStyle(ObiInk.muted)
                if let url = URL(string: candidate.url), url.scheme == "https", url.host != nil {
                    HStack(spacing: 4) {
                        Text("资料来源")
                        entrySourceLink((sourceOf(candidate.id).label, url))
                    }
                    .obiType(.caption).foregroundStyle(ObiInk.muted).tint(ObiInk.link)
                }
            }
            EntryReleaseFacts(info: candidate.releaseInfo)
            detailDisclosure
            if asksMedium && targetID != nil {
                Picker("实物介质", selection: $chosen) {
                    Text("请选择").tag(nil as Medium?)
                    ForEach(Medium.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                .obiMenuRow("实物介质")
                .entryTransition()
            }
            HStack(spacing: 8) { copyActions }.buttonStyle(DrawerButton())
            Button { start(.adopt) } label: {
                Text(LookupPresentation.candidateAction(candidate, confirming: targetID != nil, busy: busy))
                    .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            }
            .buttonStyle(DrawerButton(primary: true))
            .disabled(!LookupPresentation.actionAllowed(busy: busy, locked: context.session.verificationLocked,
                                                        asksMedium: asksMedium, chosen: chosen))
        }
        .padding(.top, 14).padding(.bottom, 4)
    }

    private var detailDisclosure: some View {
        EntryFoldBox(title: "曲目与版本资料", open: $showDetails) {
            VStack(alignment: .leading, spacing: 6) {
                if busy && details == nil { ObiBanner("读取详情中…", tone: .busy).entryTransition() }
                if let detailError { ObiBanner(detailError).entryTransition() }
                let info = ReleaseInfo(current)
                fact("包装", info.packaging)
                fact("版次说明", info.edition)
                fact("介质", info.format)
                if !isDigitalReference(current) { fact("碟数", info.discCount?.whenFilled.map { $0 + " 张" }) }
                if !info.trackDiscs.isEmpty {
                    CopyTracklist(discs: info.trackDiscs, reference: isDigitalReference(current)).entryTransition()
                }
            }
            .obiType(.control)
        }
        .onChange(of: showDetails) { _, expanded in
            if expanded && details == nil { start(.details) }
        }
    }

    @ViewBuilder private var copyActions: some View {
        Button("复制资料") { start(.copy) }.disabled(busy)
        Button("复制为提问") { start(.question) }.disabled(busy)
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?) -> some View {
        if let value = value?.whenFilled { LabeledContent(label, value: value).entryTransition() }
    }

    private func start(_ action: Action) {
        guard request == nil else { return }
        request = Work(action: action)
    }

    private func loadDetails() async -> JSONValue {
        if let details { return details }
        detailError = nil
        do {
            let result = try await context.session.service.details(candidate)
            try Task.checkCancellation()
            details = result
            return result
        } catch {
            if !Task.isCancelled {
                detailError = error.localizedDescription + "（曲目暂不可用，已显示基本资料）"
                context.session.announce(detailError ?? "", success: false, showMessage: !showDetails)
            }
            return candidate.releaseInfo
        }
    }

    private func copy(_ info: JSONValue, question: Bool) {
        let text = LookupCopyText.release(candidate, info: info, owned: owned)
        UIPasteboard.general.string = question ? LookupCopyText.question(text, info: info) : text
        context.session.announce(LookupPresentation.copyConfirmation(question: question))
    }

    private func adopt(_ info: JSONValue) {
        let medium = chosen.flatMap { LookupMedium(rawValue: $0.rawValue) } ?? context.medium
        if targetID != nil && reportedMedium(withLookupMedium(info, medium)) == nil {
            asksMedium = true
            return
        }
        context.session.adopt(.init(candidate: candidate, details: info, medium: medium))
    }

    private enum Action: Equatable { case details, copy, question, adopt }

    private struct Work: Equatable {
        let id = UUID()
        let action: Action
    }
}
