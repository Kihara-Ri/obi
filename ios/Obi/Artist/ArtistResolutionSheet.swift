// 艺人候选搜索与绑定确认，对照 web/src/components/{ArtistResolution,ArtistHero/ArtistSource}.tsx。
import ObiArtist
import SwiftUI

/// 还没认出是哪位艺人时，页面里的说明和入口。
struct ArtistResolutionEntry: View {
    let library: ArtistLibrary
    let open: () -> Void

    var body: some View {
        let offline = library.searchError != nil || library.resolution?.status == "unavailable"
        let missing = library.resolution?.status == "not_found"
        VStack(alignment: .leading, spacing: 12) {
            if library.searchBusy {
                ObiBanner("正在查找艺人资料…", tone: .busy).entryTransition()
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(offline ? library.searchError ?? "暂时无法连接资料库。" : missing ? "资料库暂未找到该艺人。" : "确认是哪位艺人")
                        .obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                    Text(offline ? "本地收藏仍可使用。" : missing ? "本地收藏不受影响。可调整名称重新搜索。" : "确认后按这位艺人读取作品目录。")
                        .obiType(.control).foregroundStyle(ObiInk.muted)
                }
                .contentTransition(.opacity).entryTransition()
                Button(offline ? "重试" : missing ? "调整搜索名称" : "确认艺人", action: open)
                    .buttonStyle(ObiActionStyle(primary: !offline && !missing)).entryTransition()
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: WebMetric.summaryRadius).strokeBorder(ObiInk.strongLine, style: .init(dash: [4])) }
    }
}

struct ArtistResolutionSheet: View {
    enum Mode: Hashable, Identifiable {
        case initial, change
        /// 带着艺人页里填好的名称打开，直接开始找。
        case search(String)
        var id: Self { self }
    }

    let page: ArtistPageState
    let mode: Mode
    @State private var leaving = false
    @State private var name = ""
    @State private var selectedID: String?
    @State private var submit: Search?
    @State private var awaitingBind = false

    private struct Search: Equatable {
        let name: String?
        let id = UUID()
    }

    var body: some View {
        let library = page.library
        let response = showsResponse ? library.resolution : nil
        let candidates = response?.candidates ?? []
        let selected = candidates.first { $0.id == selectedID }
        ObiPanelForm(title: mode == .initial ? "确认艺人" : "更换艺人", submitTitle: selected == nil ? nil : "确认艺人",
                     canSubmit: page.canManageIdentity, message: awaitingBind ? page.feedback?.message : nil, leaving: $leaving,
                     submit: { if let selected { awaitingBind = true; page.bind(selected) } }) {
            if library.searchBusy {
                Section { ProgressView("正在查找艺人资料…") }.entryTransition()
            } else if let error = showsResponse ? library.searchError ?? response?.error : nil {
                Section {
                    HStack {
                        Label(error, systemImage: "exclamationmark.circle").contentTransition(.opacity)
                        Spacer()
                        Button("重试") { submit = Search(name: submit?.name) }.buttonStyle(.borderless)
                    }
                }
                .entryTransition()
            }
            if let response {
                ArtistCandidates(result: response, candidates: candidates, selectedID: $selectedID) {
                    submit = Search(name: submit?.name)
                }
                .entryTransition()
            }
            searchField
            if let selected {
                Section {} footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ArtistPresentation.confirmation(local: library.name, candidate: selected))
                            .obiType(.filter).foregroundStyle(ObiInk.text).contentTransition(.opacity)
                        Text(ArtistPresentation.bindingExplanation).obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(ObiInk.wash, in: .rect(cornerRadius: WebMetric.smallRadius))
                    .obiFormMargin()
                }
                .entryTransition()
            }
        }
        .obiEditPanel()
        .ledgerAnimation(value: selectedID)
        .ledgerAnimation(value: library.searchBusy)
        .ledgerAnimation(value: library.searchError)
        .ledgerAnimation(value: response)
        .ledgerAnimation(value: page.feedback)
        .task {
            if case .search(let term) = mode {
                name = term
                submit = Search(name: term)
            } else if mode == .change || (mode == .initial && library.searchError != nil) {
                submit = Search(name: nil)
            }
        }
        .task(id: submit) {
            guard let submit, page.canManageIdentity else { return }
            selectedID = nil
            let resolved = await library.search(page.service, term: submit.name,
                                                force: mode != .initial || library.profile?.isBound == true)
            guard resolved, !Task.isCancelled else { return }
            page.refresh()
            leaving = true
        }
        .onChange(of: page.feedback) { _, feedback in
            if awaitingBind, feedback?.success == true { leaving = true }
        }
        .sensoryFeedback(.error, trigger: library.searchError) { _, new in new != nil }
    }

    private var showsResponse: Bool { mode == .initial || submit != nil }

    private var searchField: some View {
        Section {
            HStack(spacing: 8) {
                TextField("输入要搜索的名称", text: $name)
                    .obiType(.body).submitLabel(.search).autocorrectionDisabled().onSubmit(search)
                Button("搜索", action: search).buttonStyle(ObiActionStyle(primary: false))
                    .disabled(ArtistPresentation.searchTerm(name) == nil || !page.canManageIdentity)
            }
        } header: {
            Text("名称不符？调整搜索名称（不写回本地记录）")
                .obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin(bottom: 8)
        }
    }

    private func search() {
        guard let term = ArtistPresentation.searchTerm(name), page.canManageIdentity else { return }
        submit = Search(name: term)
    }
}
