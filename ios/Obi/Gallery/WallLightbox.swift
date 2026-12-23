// 展示灯箱的封面、唱片与曲目翻面。换张时回到正面，减少动态效果时直接切换。
import ObiCore
import ObiSync
import SwiftUI

struct WallLightbox: View {
    let entries: [ShelfEntry]
    let first: ShelfEntry
    @Binding var selection: CopyLink?
    let model: LedgerModel
    let likes: [String: Bool]
    let dates: [String: String]
    let art: (ShelfEntry, CGFloat) -> ArtworkView
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var back = false
    @State private var extended = false
    @State private var current: CopyLink?

    private var active: ShelfEntry { entries.first { $0.id == current } ?? first }
    var body: some View {
        let item = active
        let record = item.record
        let facts = ShelfLabels(record)
        let detail = AlbumBackFacts(record)
        let vinyl = detail.vinyl
        let index = entries.firstIndex { $0.id == item.id } ?? 0
        VStack(spacing: 16) {
            HStack {
                Button("关闭", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                Spacer()
                if let id = record.id { CopyFavoriteButton(recordID: id, model: model).id(id) }
            }
            Spacer()
            GeometryReader { proxy in
                let side = min(proxy.size.width * (vinyl ? 0.74 : 0.94), proxy.size.height)
                ZStack {
                    if vinyl {
                        Circle().fill(Color.black).frame(width: side * 0.98)
                            .overlay { art(item, side * 0.32).clipShape(Circle()) }
                            .offset(x: extended && !back ? side * 0.20 : 0)
                    }
                    ZStack {
                        art(item, side).background(ObiInk.panel).modifier(FlipVisibility(angle: back ? 180 : 0, rear: false)).accessibilityHidden(back)
                        AlbumBack(record: record, facts: detail, size: side, liked: likes[record.id ?? ""] == true,
                                  date: dates[record.id ?? ""])
                            .rotation3DEffect(.degrees(180), axis: (0, 1, 0))
                            .modifier(FlipVisibility(angle: back ? 180 : 0, rear: true)).allowsHitTesting(back).accessibilityHidden(!back)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .shadow(radius: 10, y: 6)
                    .rotation3DEffect(.degrees(back ? 180 : 0), axis: (0, 1, 0), perspective: side / 1400)
                    .animation(reduced ? nil : .timingCurve(0.22, 0.8, 0.18, 1, duration: 0.69), value: back)
                    .offset(x: vinyl && extended && !back ? -side * 0.16 : 0)
                    .onTapGesture { flip() }
                }.frame(width: proxy.size.width, height: proxy.size.height)
            }
            .id(item.id).transition(.opacity)
            .ledgerAnimation(value: extended).ledgerAnimation(value: back)
            .task(id: item.id) {
                do { try await Task.sleep(for: .milliseconds(reduced ? 0 : 260)) } catch { return }
                extended = true
            }
            HStack {
                spec("地区", facts.region)
                if vinyl { spec("规格", facts.medium) }
                spec("包装", facts.packaging)
                spec("编号", detail.catalog)
            }.padding(10).obiPanel(12)
            Text(record.title ?? "").obiType(.page, .bold).multilineTextAlignment(.center)
            Text(record.artist ?? "").foregroundStyle(ObiInk.muted)
            Spacer()
            HStack {
                Button("上一张") { move(index - 1) }.disabled(index == 0)
                Spacer()
                Button(back ? "看封面" : "看封底") { flip() }
                Spacer()
                Button("下一张") { move(index + 1) }.disabled(index + 1 >= entries.count)
            }.buttonStyle(ObiActionStyle(primary: false))
        }.padding().background(ObiInk.page).foregroundStyle(ObiInk.text)
            .ledgerAnimation(value: item.id)
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                if abs(value.translation.width) > max(50, abs(value.translation.height)) {
                    move(index + (value.translation.width < 0 ? 1 : -1))
                }
            }).accessibilityAction(.escape) { dismiss() }
    }
    private func flip() {
        ObiHaptics.press()
        back.toggle()
    }
    private func move(_ i: Int) {
        guard entries.indices.contains(i) else { return }
        ObiHaptics.tick()
        back = false
        extended = false
        current = entries[i].id
        selection = current
    }
    private func spec(_ label: String, _ value: String) -> some View {
        VStack {
            Text(label).foregroundStyle(ObiInk.muted)
            Text(value.whenFilled ?? "—").bold().lineLimit(2)
        }.obiType(.caption).frame(maxWidth: .infinity)
    }
}

// CSS backface-visibility: hidden。翻到侧边才切换可见面，反向时使用当帧角度。
struct FlipVisibility: AnimatableModifier {
    nonisolated var angle: Double
    let rear: Bool
    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }
    var visible: Bool { (angle >= 90) == rear }
    func body(content: Content) -> some View {
        content.opacity(visible ? 1 : 0).transaction { $0.animation = nil }
    }
}
