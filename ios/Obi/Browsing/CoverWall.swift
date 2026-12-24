// 对照 GalleryPage.tsx，沉浸与普通浏览共用舞台、偏好、筛选和位置。
import ObiCore
import ObiSync
import SwiftUI

struct CoverWall: View {
    let model: LedgerModel
    let covers: CoverLoader?
    @Binding var gallery: Bool
    let standalone: Bool
    @State private var controls = true
    @State private var wake = 0
    @State private var paceOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var query = ""
    @State private var focus: ShelfEntry?
    @State private var selection: CopyLink?
    @State private var playing = false
    @State private var immersive = false
    @State private var panel: GalleryPanel?
    @State private var dates = [String: String]()
    @State private var likes = [String: Bool]()
    @State private var options = GalleryOptions()
    @Environment(\.ledgerSlot) private var slot
    private var key: String {
        "obi.gallery." + (model.account.map { $0.origin.absoluteString + "/" + $0.clientID } ?? "sample")
    }

    var body: some View {
        let records = model.snapshot.records.map(Record.init).filter(\.collected)
        let groups = GalleryGroup.all(model.snapshot.settings)
        let entries = options.results(records, query: query, groups: groups, likes: likes)
        VStack(spacing: 8) {
            HStack {
                Button { panel = .scope } label: {
                    Text("\(options.scope.label(groups)) · \(entries.count)").lineLimit(1).frame(maxWidth: 120)
                }.buttonStyle(ObiActionStyle(primary: false))
                TextField("搜索专辑或艺人", text: $query).padding(.horizontal, 12).frame(height: 44).obiPanel()
            }
            HStack(spacing: 5) {
                Button(options.mode.rawValue) { panel = .mode }.buttonStyle(ObiActionStyle(primary: false))
                    .accessibilityLabel("展示方式")
                Spacer(minLength: 0)
                Button { panel = .settings } label: {
                    Image(systemName: "gearshape.fill").frame(width: 44, height: 44).obiPanel(10, fill: ObiInk.track)
                }.accessibilityLabel("展示设置")
                playback(entries.count)
            }.ledgerAnimation(value: playing).ledgerAnimation(value: options.mode)
            if playing && reduced {
                Text("减少动态效果已开启，巡游暂时暂停").obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
            }
            stage(entries, active: !immersive)
        }
        .ledgerAnimation(value: playing).ledgerAnimation(value: reduced)
        .padding(.horizontal, 16).foregroundStyle(ObiInk.text).background(ObiInk.page).ledgerPageMotion()
        .safeAreaInset(edge: .top, spacing: 0) {
            CollectionHeader(gallery: $gallery, switchable: !standalone, title: "展示") {
                Spacer()
                Button("沉浸展示") { immersive = true }
                    .padding(.horizontal, 14).frame(height: 40).obiFloating().disabled(entries.isEmpty)
            }
        }.toolbar(.hidden, for: .navigationBar)
        .sheet(item: $panel) { page in
            GalleryDrawer(page: page, options: $options, records: records, entries: entries, groups: groups,
                          model: model, art: art).presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $immersive) {
            stage(entries, active: true)
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 8) {
                        playback(entries.count)
                        Divider().frame(height: 22)
                        Button("退出沉浸") { immersive = false }.obiType(.control, .semibold)
                    }.padding(8).padding(.horizontal, 6).obiFloating().padding(10)
                        .opacity(controls || voiceOver ? 1 : 0).allowsHitTesting(controls || voiceOver)
                        .ledgerAnimation(value: controls)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
                    if !controls { controls = true }
                }.onEnded { _ in wake += 1 })
                .onAppear { controls = true; wake += 1 }
                .task(id: "\(wake)-\(paceOpen)-\(focus != nil)") {
                    guard !paceOpen, focus == nil else { return }
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    controls = false
                }
                .foregroundStyle(ObiInk.text).background(ObiInk.page).statusBarHidden()
                .fullScreenCover(item: $focus) { lightbox($0, entries) }
        }
        .fullScreenCover(item: Binding(get: { immersive ? nil : focus }, set: { focus = $0 })) { lightbox($0, entries) }
        .onAppear {
            if let data = UserDefaults.standard.data(forKey: key),
               let saved = try? JSONDecoder().decode(GalleryOptions.self, from: data) { options = saved }
            if let id = UserDefaults.standard.string(forKey: key + ".id") { selection = CopyLink(id) }
        }
        .onChange(of: selection) { _, id in
            if let id { UserDefaults.standard.set(String(decoding: id.id, as: UTF8.self), forKey: key + ".id") }
        }
        .onChange(of: options) { _, value in
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
        }
        .onChange(of: groups) { _, value in
            if let id = options.scope.groupID, !value.contains(where: { $0.id == id }) { options.scope = .all }
        }
        .task(id: model.lastSynced) { await refreshLikes() }
    }

    private func playback(_ count: Int) -> some View {
        HStack(spacing: 4) {
            Button { ObiHaptics.tick(); playing.toggle(); paceOpen = false } label: {
                Label("巡游", systemImage: playing ? "pause.fill" : "play.fill")
            }.buttonStyle(ObiActionStyle(primary: playing)).disabled(count == 0 && !playing)
                .accessibilityValue(playing ? "已开启" : "已关闭")
            if playing {
                Button { paceOpen.toggle() } label: {
                    HStack(spacing: 3) {
                        Text(["0.5×", "0.75×", "1×", "1.5×", "2×"][options.pace]).monospacedDigit()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(paceOpen ? 180 : 0))
                    }.obiType(.caption, .semibold).padding(10).obiFloating()
                }.accessibilityLabel("巡游速度 " + GalleryOptions.speeds[options.pace])
                .popover(isPresented: $paceOpen, arrowEdge: .top) {
                    ObiSegments(values: Array(0..<5), selection: $options.pace) { Text(GalleryOptions.speeds[$0]) }
                        .frame(width: 270).padding(8).presentationCompactAdaptation(.popover)
                        .presentationBackgroundInteraction(.enabled)
                }.entryTransition()
            }
        }.ledgerAnimation(value: playing).ledgerAnimation(value: options.pace).ledgerAnimation(value: paceOpen)
    }
    private func stage(_ entries: [ShelfEntry], active: Bool) -> some View {
        GalleryStage(entries: entries, options: $options, selection: $selection,
                     playing: playing, blocked: !active || panel != nil || slot?.layer.active == false || focus != nil,
                     art: art, show: { focus = $0 })
    }
    private func lightbox(_ start: ShelfEntry, _ entries: [ShelfEntry]) -> some View {
        WallLightbox(entries: entries, first: start, selection: $selection, model: model, likes: likes, dates: dates, art: art)
    }
    private func art(_ item: ShelfEntry, _ side: CGFloat) -> ArtworkView {
        ArtworkView(source: item.record.cover.map(ArtworkReference.cover), label: item.record.title ?? "封面",
                    loader: covers, lastSynced: model.lastSynced, side: side, radius: 2)
    }
    private func refreshLikes() async {
        guard let account = model.account, let client = model.apiClient else { return }
        let cache = "obi.favorite." + account.origin.absoluteString + "/" + account.clientID
        if let data = UserDefaults.standard.data(forKey: cache),
           let saved = try? JSONDecoder().decode(CopyFavoriteState.self, from: data) { likes = saved.favorites; dates = saved.collectedAt ?? [:] }
        guard let response = try? await client.get("/api/album-favorites"), !Task.isCancelled,
              model.apiClient === client, let json = try? JSONValue(data: response.body),
              let state = CopyFavoriteState(json) else { return }
        likes = state.favorites
        dates = state.collectedAt ?? [:]
        UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: cache)
    }
}
