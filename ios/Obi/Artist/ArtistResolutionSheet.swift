// 艺人候选搜索与绑定确认，对照 web/src/components/{ArtistResolution,ArtistHero/ArtistSource}.tsx。
import ObiArtist
import SwiftUI

struct ArtistResolutionEntry: View {
    let library: ArtistLibrary
    let open: () -> Void

    var body: some View {
        if library.searchBusy {
            ProgressView("正在查找艺人资料…")
        } else if library.searchError != nil || library.resolution?.status == "unavailable" {
            Label(library.searchError ?? "暂时无法连接资料库。", systemImage: "exclamationmark.circle")
            Button("重试", action: open)
        } else if library.resolution?.status == "not_found" {
            Text("资料库暂未找到该艺人。")
            Button("调整搜索名称", action: open)
        } else {
            Button("确认艺人", action: open)
        }
    }
}

struct ArtistResolutionSheet: View {
    enum Mode: String, Identifiable {
        case initial, change, search
        var id: Self { self }
    }

    let page: ArtistPageState
    let mode: Mode
    @Environment(\.dismiss) private var dismiss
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
        NavigationStack {
            ObiForm {
                if library.searchBusy {
                    ProgressView("正在查找艺人资料…").entryTransition()
                } else if let error = showsResponse ? library.searchError ?? response?.error : nil {
                    Label(error, systemImage: "exclamationmark.circle").contentTransition(.opacity).entryTransition()
                    Button("重试") { submit = Search(name: submit?.name) }.entryTransition()
                }
                if let response {
                    result(response, candidates: candidates).entryTransition()
                }
                searchField
                if let selected {
                    Section {
                        Text(ArtistPresentation.confirmation(local: library.name, candidate: selected))
                            .contentTransition(.opacity)
                        Text(ArtistPresentation.bindingExplanation).obiType(.control).foregroundStyle(.secondary)
                        Button("确认艺人") {
                            awaitingBind = true
                            page.bind(selected)
                        }
                        .disabled(!page.canManageIdentity)
                        .buttonStyle(.glassProminent)
                    }
                    .entryTransition()
                }
                if awaitingBind, let error = page.feedback?.message {
                    Label(error, systemImage: "exclamationmark.circle").entryTransition()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode == .initial ? "确认艺人" : "更换艺人")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .ledgerAnimation(value: selectedID)
            .ledgerAnimation(value: library.searchBusy)
            .ledgerAnimation(value: library.searchError)
            .ledgerAnimation(value: response)
            .ledgerAnimation(value: page.feedback)
        }
        .task {
            if mode == .change || (mode == .initial && library.searchError != nil) {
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
            dismiss()
        }
        .onChange(of: page.feedback) { _, feedback in
            if awaitingBind, feedback?.success == true { dismiss() }
        }
        .sensoryFeedback(.error, trigger: library.searchError) { _, new in new != nil }
    }

    private var showsResponse: Bool { mode == .initial || submit != nil }

    private var searchField: some View {
        Section {
            TextField("输入要搜索的名称", text: $name, prompt: Text(mode == .initial ? "输入要搜索的名称" : "搜索另一位艺人"))
                .submitLabel(.search)
                .onSubmit(search)
            Button("搜索", action: search)
                .disabled(ArtistPresentation.searchTerm(name) == nil || !page.canManageIdentity)
        } footer: {
            Text("名称不符？调整搜索名称（不写回本地记录）")
        }
    }

    private func search() {
        guard let term = ArtistPresentation.searchTerm(name), page.canManageIdentity else { return }
        submit = Search(name: term)
    }

    @ViewBuilder private func result(_ result: ArtistResolveResponse, candidates: [ArtistCandidate]) -> some View {
        switch result.status {
        case "not_found":
            Section {
                Text("资料库暂未找到该艺人。")
                Text("本地收藏不受影响；可调整名称重新搜索。").obiType(.control)
            }
        case "unavailable":
            Section {
                Text("暂时无法连接资料库。")
                Text("本地收藏仍可使用。").obiType(.control)
                if result.error == nil { Button("重试") { submit = Search(name: submit?.name) } }
            }
        default:
            Section {
                ForEach(candidates) { candidate in
                    VStack(alignment: .leading, spacing: 4) {
                        Button { selectedID = candidate.id } label: {
                            VStack(alignment: .leading) {
                                Label(candidate.name, systemImage: selectedID == candidate.id ? "checkmark.circle.fill" : "circle")
                                    .obiType(.body, .semibold)
                                Text(ArtistPresentation.candidateFacts(candidate)).obiType(.control)
                                Text(ArtistPresentation.evidence(candidate)).obiType(.control)
                            }
                        }
                        .buttonStyle(.borderless)
                        .accessibilityAddTraits(selectedID == candidate.id ? .isSelected : [])
                        if let url = candidate.sourceURL {
                            Link(destination: url) { Label("核对来源", systemImage: "arrow.up.right") }
                                .accessibilityLabel("核对 \(candidate.name) 的 MusicBrainz 资料")
                                .buttonStyle(.borderless)
                        }
                    }
                    .entryTransition()
                }
            } header: {
                Text("找到 \(candidates.count) 位候选").obiSectionTitle()
            } footer: {
                VStack(alignment: .leading) {
                    ForEach(ArtistPresentation.homonyms(candidates), id: \.self) { Text($0) }
                    Text(candidates.count == 1 ? "唯一候选将自动采用。" : "本地专辑暂时无法确定唯一艺人，请选择对应的资料。")
                    if let count = result.searchCount, count > candidates.count {
                        Text("来源共返回 \(count) 个结果，当前显示前 \(candidates.count) 位。")
                    }
                    if !result.evidenceComplete { Text("专辑核对或来源结果尚不完整。") }
                }
            }
        }
    }
}
