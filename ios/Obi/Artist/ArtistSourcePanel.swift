// 「⋯」里的来源与资料管理：更新时间、更新资料、更换艺人、按另一个名称搜索。
// 对照 web/src/components/ArtistHero/ArtistSource.tsx。
import ObiArtist
import SwiftUI

struct ArtistSourcePanel: View {
    let page: ArtistPageState
    let changeArtist: () -> Void
    let searchArtist: (String) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        let library = page.library
        VStack(alignment: .leading, spacing: 6) {
            Text("来源与资料管理").obiType(.control, .semibold).foregroundStyle(ObiInk.text).accessibilityAddTraits(.isHeader)
            note(ArtistPresentation.source(library.profile?.source))
            if let source = library.catalogSource, source.fetchedAt != nil {
                note("作品目录 " + ArtistPresentation.source(source)).entryTransition()
            }
            if let error = library.profile?.source.error, library.profile?.identityInvalid == false {
                note(error).entryTransition()
            }
            if library.profile?.isBound == true {
                HStack(spacing: 8) {
                    Button("更新资料", action: page.refresh)
                        .disabled(library.profileLoading || library.progress != nil || page.bindingBusy)
                    Button("更换艺人", action: changeArtist).disabled(!page.canManageIdentity)
                }
                .buttonStyle(DrawerButton()).padding(.top, 6)
                note("调整资料搜索名称").padding(.top, 6).accessibilityHidden(true)
                HStack(spacing: 8) {
                    TextField("搜索另一位艺人", text: $name, prompt: Text("搜索另一位艺人").foregroundColor(ObiInk.faint))
                        .obiType(.body).foregroundStyle(ObiInk.text).focused($focused)
                        .submitLabel(.search).autocorrectionDisabled().onSubmit(search)
                        .padding(.horizontal, 12).frame(minHeight: 42).obiPanel()
                        .accessibilityLabel("调整资料搜索名称")
                    Button("搜索", action: search).buttonStyle(ObiActionStyle(primary: false))
                        .disabled(ArtistPresentation.searchTerm(name) == nil || !page.canManageIdentity)
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(ObiInk.track, in: .rect(cornerRadius: WebMetric.smallRadius))
        .ledgerAnimation(value: library.catalogSource)
        .ledgerAnimation(value: library.profile)
    }

    private func note(_ text: String) -> some View {
        Text(text).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func search() {
        guard let term = ArtistPresentation.searchTerm(name), page.canManageIdentity else { return }
        focused = false
        searchArtist(term)
    }
}
