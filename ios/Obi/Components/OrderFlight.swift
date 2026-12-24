// 对照 pages/cardFly.ts。只响应服务器快照中的状态迁移，筛选、滚动、排队不触发飞出。
import ObiCore
import ObiSync
import SwiftUI

struct OrderFlight: Identifiable {
    let id = UUID()
    let source: CGRect
    let destination: LedgerPage
    let target: CGPoint
    let cover: String?
    let delay: Double

    static func destination(from: RecordStatus?, to: RecordStatus?, page: LedgerPage) -> LedgerPage? {
        guard from != to else { return nil }
        switch (page, from, to) {
        case (.transit, .transit, .domestic), (.transit, .transit, .overseas),
             (.trade, .shipping, .domestic), (.trade, .shipping, .overseas): return .stock
        case (.trade, .shipping, .sold): return .more
        case (.more, _, .shipping): return .trade
        default: return nil
        }
    }
}

private struct FlightPoint {
    let record: String?
    let dock: LedgerPage?
    let page: LedgerPage?
    let frame: CGRect
}

/// 封面和底栏图标的位置表。展开、滚动时位置每帧都变，只记下来，不触发界面更新，起飞时才读取。
@MainActor final class OrderPositions {
    fileprivate private(set) var points: [UUID: FlightPoint] = [:]

    private var leaving: Set<UUID> = []

    fileprivate func put(_ id: UUID, _ point: FlightPoint) {
        points[id] = point
        leaving.remove(id)
    }

    /// 等本轮更新结束再删，起飞时还能读到刚离开的封面。
    fileprivate func remove(_ id: UUID) {
        leaving.insert(id)
        Task { if leaving.remove(id) != nil { points[id] = nil } }
    }
}

extension EnvironmentValues {
    @Entry var orderPositions: OrderPositions? = nil
}

/// 封面自己最近一次的位置，改动不触发界面更新。
@MainActor final class LastFrame {
    var value: CGRect?
}

private struct OrderPosition: ViewModifier {
    let record: String?
    let dock: LedgerPage?
    let page: LedgerPage?
    @State private var id = UUID()
    @State private var last = LastFrame()
    @Environment(\.orderPositions) private var positions

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                last.value = frame
                put(frame)
            }
            // 从详情返回时位置没变，不会再触发上面的记录。
            .onAppear { if let frame = last.value { put(frame) } }
            .onDisappear { positions?.remove(id) }
    }

    private func put(_ frame: CGRect) {
        positions?.put(id, FlightPoint(record: record, dock: dock, page: page, frame: frame))
    }
}

extension View {
    /// 没有所属页面的封面不会起飞，不必记录。
    @ViewBuilder func orderPosition(record: String? = nil, dock: LedgerPage? = nil, page: LedgerPage? = nil) -> some View {
        if dock == nil && page == nil { self } else { modifier(OrderPosition(record: record, dock: dock, page: page)) }
    }
}

struct OrderFlightLayer: ViewModifier {
    let model: LedgerModel
    let covers: CoverLoader?
    let page: LedgerPage
    let history: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var positions = OrderPositions()
    @State private var opening = CoverFlight()
    @State private var flights: [OrderFlight] = []
    @State private var arrivals: [LedgerPage: UUID] = [:]

    func body(content: Content) -> some View {
        content
            .environment(\.orderArrivals, arrivals)
            .environment(\.orderPositions, positions)
            .environment(\.coverFlight, opening)
            .overlay { CoverFlightLayer(flight: opening).ignoresSafeArea() }
            .onChange(of: covers.map(ObjectIdentifier.init), initial: true) { opening.covers = covers }
            .onChange(of: model.snapshot.records) { previous, current in
                guard !reduced, page == .trade || page == .transit || (page == .more && history) else { return }
                let all = Array(positions.points.values)
                let points = all.filter { $0.page == page && $0.record != nil }
                    .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
                guard !points.isEmpty else { return }
                let before = index(previous), after = index(current)
                var next: [OrderFlight] = []
                for point in points {
                    guard let id = point.record, let old = before[id], let new = after[id],
                          let destination = OrderFlight.destination(from: old.status, to: new.status, page: page),
                          let target = all.first(where: { $0.dock == destination })?.frame,
                          point.frame.midY > 0, point.frame.midY < target.minY else { continue }
                    next.append(OrderFlight(source: point.frame, destination: destination, target: CGPoint(x: target.midX, y: target.midY),
                                            cover: old.cover, delay: 0.07 * Double(next.count)))
                    if next.count == 5 { break }
                }
                flights += next
            }
            .onChange(of: page) { flights = [] }
            .onChange(of: reduced) { flights = [] }
            .overlay {
                GeometryReader { proxy in
                    ForEach(reduced ? [] : flights) { flight in
                        FlyingArtwork(flight: flight, origin: proxy.frame(in: .global).origin,
                                      covers: covers, lastSynced: model.lastSynced) {
                            guard !reduced, flights.contains(where: { $0.id == flight.id }) else { return }
                            flights.removeAll { $0.id == flight.id }
                            if !flights.contains(where: { $0.destination == flight.destination }) {
                                arrivals[flight.destination] = flight.id
                            }
                        }
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
    }

    private func index(_ rows: [JSONValue]) -> [String: Record] {
        Dictionary(rows.compactMap { row -> (String, Record)? in
            let r = Record(row)
            return r.id.map { ($0, r) }
        }, uniquingKeysWith: { first, _ in first })
    }
}

private struct FlyingArtwork: View {
    let flight: OrderFlight
    let origin: CGPoint
    let covers: CoverLoader?
    let lastSynced: Date?
    let finish: () -> Void
    @State private var raised = false
    @State private var landed = false

    var body: some View {
        let frame = flight.source
        let side = max(1, frame.width)
        ArtworkView(source: flight.cover.map(ArtworkReference.cover), label: "封面",
                    loader: covers, lastSynced: lastSynced, side: side)
            .scaleEffect(landed ? min(1, 32 / side) : raised ? 1.05 : 1)
            .opacity(landed ? 0.35 : 1)
            .position(x: (landed ? flight.target.x : frame.midX) - origin.x,
                      y: (landed ? flight.target.y : frame.midY) - origin.y)
            .task {
                do {
                    try await Task.sleep(for: .seconds(flight.delay))
                    withAnimation(.timingCurve(0.3, 0, 0.4, 1, duration: 0.112), completionCriteria: .removed) {
                        raised = true
                    } completion: {
                        withAnimation(.timingCurve(0.55, 0, 0.75, 0.2, duration: 0.508), completionCriteria: .removed) {
                            landed = true
                        } completion: {
                            finish()
                        }
                    }
                } catch { return }
            }
    }
}
