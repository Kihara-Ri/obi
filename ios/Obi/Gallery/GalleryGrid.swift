// 原生滚动窗口，巡游时按完整布局周期补足视口，瀑布各列独立推进。
import SwiftUI

struct GalleryGrid: View {
    let stage: GalleryStage
    private var options: GalleryOptions { stage.options }
    private var mode: GalleryMode { options.mode }
    private var horizontal: Bool { mode == .film || mode.wall && options.horizontal }
    private var table: Bool { mode == .table }
    private var waterfall: Bool { mode == .waterfall }
    private var gap: CGFloat { table ? 23 : mode == .film ? 12 : options.gap }
    @State private var userScrolling = Set<Int>()
    @State private var positioned = Set<Int>()
    @State private var retaining = false
    @State private var local: CopyLink?

    var body: some View {
        GeometryReader { area in
            let minimum = [90.0, 126.0, 174.0][options.density]
            let count = waterfall && !horizontal ? max(1, min(6, Int((area.size.width + gap) / (minimum + gap)))) : [4, 3, 2][options.density]
            let side = max(40, (area.size.width - gap * CGFloat(count - 1) - (table ? 36 : 0)) / CGFloat(count))
            let size = mode == .film ? min(area.size.height * 0.85, area.size.width * [0.55, 0.8, 0.95][options.density]) : side
            let rows = max(1, Int(area.size.height / (size + gap + (waterfall || options.titles ? 42 : 0))))
            if mode == .film && !stage.playing {
                ManualFilm(stage: stage, size: size, gap: gap)
            } else if waterfall && !horizontal {
                HStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { col in
                        lane(col, columns: count, size: size, viewport: area.size.height)
                    }
                }
            } else {
                let cols = horizontal ? (mode == .film ? 1 : rows) : count
                lane(0, columns: cols, size: size, viewport: horizontal ? area.size.width : area.size.height)
            }
        }.background(table ? ObiInk.wood.gradient : ObiInk.panel.gradient)
        .onChange(of: stage.playing, initial: true) { if stage.playing { retaining = true } else if stage.suspended { retaining = false } }
        .ledgerAnimation(value: options)
    }

    private func lane(_ col: Int, columns: Int, size: CGFloat, viewport: CGFloat) -> some View {
        let split = waterfall && !horizontal
        let ids = Array(stride(from: col, to: stage.entries.count, by: split ? columns : 1))
        let lines = split ? ids.count : (ids.count + columns - 1) / columns
        let repeatCount = (stage.playing || retaining) && !ids.isEmpty && stage.entries.count > 1 && size * CGFloat(lines) > viewport ? 2 + Int(ceil(viewport / max(1, size * CGFloat(lines)))) : 1
        let copies = ids.isEmpty ? 1 : repeatCount
        let pitch = size + (table ? 36 : mode == .film ? gap : 24)
        let stagger: CGFloat = split ? [1, 1.18, 0.92, 1.08, 0.96, 1.12][col] : 1
        let stack = horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return ScrollViewReader { reader in
            ScrollView(horizontal ? .horizontal : .vertical) {
                stack {
                    ForEach(0..<copies, id: \.self) { cycle in
                        block(ids, size: size, columns: columns, cycle: cycle)
                            .padding(horizontal ? .trailing : .bottom, gap)
                    }
                }
                .background(GalleryScroll(horizontal: horizontal, copies: copies,
                    pitch: mode == .film ? pitch : size + gap, speed: stage.playing ? pitch * stagger / options.interval : 0,
                    suspended: stage.suspended || !positioned.contains(col), onPosition: { offset in
                        guard col == 0, !ids.isEmpty else { return }
                        let line = max(0, Int((offset / (mode == .film ? pitch : size + gap)).rounded()))
                        let i = ids[min(ids.count - 1, line * (split ? 1 : columns))]
                        local = stage.entries[i].id
                        stage.pick(i)
                    }, onStop: { if col == 0 { retaining = false } }))
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { userScrolling.insert(col); stage.interact() }
                if phase == .idle, userScrolling.remove(col) != nil, !ids.isEmpty {
                    let offset = context.geometry.contentOffset
                    let visible = context.geometry.containerSize
                    let center = mode == .film ? (visible.width - size) / 2 : 0
                    let line = max(0, Int((((horizontal ? offset.x : offset.y) + center) / (size + gap)).rounded()))
                    let i = ids[min(ids.count - 1, line * (split ? 1 : columns))]
                    if mode == .film { ObiHaptics.selection(from: stage.index, to: i, emit: ObiHaptics.scrub) }
                    local = stage.entries[i].id
                    stage.pick(i)
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.width > 0 && geometry.contentSize.height > 0
            } action: { _, ready in
                // 首次布局完成才可定位后段的懒加载格子。各列恢复位置后再启动巡游。
                guard ready, !positioned.contains(col) else { return }
                let target = split ? (stage.index / columns) * columns + col : stage.index
                if stage.entries.indices.contains(target) {
                    reader.scrollTo(target, anchor: mode == .film ? .center : nil)
                }
                positioned.insert(col)
            }
            .onChange(of: stage.selection) { _, value in
                guard let value, local != value, let i = stage.entries.firstIndex(where: { $0.id == value }) else { return }
                if split && col != i % columns { return }
                local = nil
                reader.scrollTo(i, anchor: mode == .film ? .center : .topLeading)
            }
        }.frame(width: split ? size : nil)
    }

    @ViewBuilder private func block(_ ids: [Int], size: CGFloat, columns: Int, cycle: Int) -> some View {
        if horizontal {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(size + (mode != .film && (waterfall || options.titles) ? 42 : 0)),
                                                      spacing: gap), count: columns), spacing: gap) {
                cells(ids, size, cycle)
            }.frame(maxHeight: .infinity)
        } else if waterfall {
            LazyVStack(spacing: gap) { cells(ids, size, cycle) }
                .padding(.top, (ids.first ?? 0).isMultiple(of: 2) ? 0 : size * 0.32)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: gap), count: columns), spacing: gap) {
                cells(ids, size, cycle)
            }.padding(table ? 18 : 0)
        }
    }

    private func cells(_ ids: [Int], _ size: CGFloat, _ cycle: Int) -> some View {
        ForEach(ids, id: \.self) { i in
            let item = stage.entries[i]
            let hash = (item.record.id ?? "").utf16.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) }
            let variant = waterfall && !horizontal ? Int(hash % 7) : 0
            let side = size * (variant == 6 ? 0.74 : variant >= 2 ? 0.84 : 1.0)
            let placement = tabletop[Int(hash % 9)]
            let alignment: Alignment = variant == 6 ? .center : variant >= 4 ? .trailing : .leading
            Button { stage.open(i) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    stage.art(item, side).shadow(color: .black.opacity(table ? 0.4 : 0), radius: table ? 6 : 0, y: 4)
                        .rotationEffect(.degrees(table ? placement.angle : 0))
                        .offset(x: table ? placement.x * size / 100 : 0, y: table ? placement.y * size / 100 : 0)
                    if waterfall || options.titles && mode != .film {
                        Text(item.record.title ?? "").obiType(.caption, .semibold).lineLimit(waterfall && !horizontal ? 2 : 1)
                        Text(item.record.artist ?? "").obiType(.detail).lineLimit(1)
                    }
                }.frame(width: side, alignment: .leading).foregroundStyle(table ? Color.white : ObiInk.text)
                    .frame(width: size, alignment: alignment)
            }.buttonStyle(.plain).id(cycle * stage.entries.count + i).accessibilityHidden(cycle != 0)
        }
    }
}

// web/src/styles/gallery-continuous.css 的九组偏移百分比及角度。
private let tabletop: [(x: Double, y: Double, angle: Double)] = [
    (-6, 4, -7), (5, 10, 5), (-3, -4, -3), (7, 2, 8), (-8, 12, -5),
    (4, -6, 6), (-5, 8, -8), (8, -2, 3), (2, 6, -2)
]
