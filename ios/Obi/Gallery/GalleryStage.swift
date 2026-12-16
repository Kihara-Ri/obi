// 展示舞台与导航。巡游意图独立于灯箱、后台和减少动态效果引起的暂停。
import SwiftUI

struct GalleryStage: View {
    let entries: [ShelfEntry]
    @Binding var options: GalleryOptions
    @Binding var selection: CopyLink?
    let playing: Bool
    let blocked: Bool
    let art: (ShelfEntry, CGFloat) -> ArtworkView
    let show: (ShelfEntry) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @GestureState private var touched = false
    @State var interaction = 0
    @State private var delaying = false

    var suspended: Bool { reduced || blocked || phase != .active || touched || delaying || entries.count < 2 }
    var index: Int { entries.firstIndex { $0.id == selection } ?? 0 }
    var mode: GalleryMode { options.mode }
    func pick(_ i: Int) {
        guard entries.indices.contains(i) else { return }
        selection = entries[i].id
    }
    func interact() {
        guard playing else { return }
        delaying = !mode.focus
        interaction += 1
    }
    func open(_ i: Int) {
        guard entries.indices.contains(i) else { return }
        pick(i)
        show(entries[i])
    }

    var body: some View {
        VStack(spacing: 6) {
            if entries.isEmpty {
                Text("没有符合条件的专辑").frame(maxWidth: .infinity, maxHeight: .infinity).entryTransition()
            } else {
                Group {
                    if mode.focus || mode == .isometric { GalleryRail(stage: self) }
                    else { GalleryGrid(stage: self).modifier(GallerySizing(stage: self)) }
                }.id(mode).transition(.opacity)
                if mode == .film { filmstrip.entryTransition() }
                if mode.focus || mode == .film || mode == .isometric {
                    HStack(spacing: 0) {
                        arrow(-1)
                        Text("\(index + 1) / \(entries.count)").font(.caption.monospacedDigit().bold())
                            .contentTransition(.numericText())
                        arrow(1)
                    }.foregroundStyle(ObiInk.text).obiFloating().entryTransition()
                }
            }
        }
        .clipShape(.rect(cornerRadius: 14))
        .ledgerAnimation(value: mode).ledgerAnimation(value: entries.map(\.id))
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touched) { _, state, _ in
            state = playing
        })
        .onChange(of: touched) { if !touched && !blocked { interact() } }
        .onChange(of: blocked) { delaying = false }
        .onChange(of: playing) { delaying = false }
        .onChange(of: mode) { delaying = false }
        .task(id: interaction) {
            guard delaying else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            delaying = false
        }
    }

    private var filmstrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 5) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, item in
                        Button {
                            ObiHaptics.selection(from: index, to: i)
                            interact()
                            withAnimation(reduced ? nil : LedgerMotion.slide) { pick(i) }
                        } label: {
                            art(item, 34).opacity(i == index ? 1 : 0.55)
                                .overlay { if i == index { Rectangle().strokeBorder(ObiInk.yellow, lineWidth: 2) } }
                        }.buttonStyle(.plain).id(i)
                    }
                }
            }.scrollIndicators(.hidden).frame(height: 40)
            .onChange(of: index, initial: true) { _, i in
                withAnimation(reduced ? nil : LedgerMotion.slide) { reader.scrollTo(i, anchor: .center) }
            }
        }
    }

    private func arrow(_ step: Int) -> some View {
        let loop = (mode == .isometric || playing) && entries.count > 1
        return Button {
            interact()
            let next = (index + step + entries.count) % max(1, entries.count)
            ObiHaptics.selection(from: index, to: next)
            withAnimation(reduced ? nil : LedgerMotion.slide) { pick(next) }
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 44)
        }.disabled(!loop && !entries.indices.contains(index + step)).accessibilityLabel(step < 0 ? "上一张" : "下一张")
    }
}
