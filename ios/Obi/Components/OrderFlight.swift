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

private struct FlightPoint: Equatable {
    let record: String?
    let dock: LedgerPage?
    let page: LedgerPage?
    let frame: CGRect
}

private struct OrderPositions: PreferenceKey {
    static var defaultValue: [FlightPoint] { [] }
    static func reduce(value: inout [FlightPoint], nextValue: () -> [FlightPoint]) { value += nextValue() }
}

extension View {
    func orderPosition(record: String? = nil, dock: LedgerPage? = nil, page: LedgerPage? = nil) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: OrderPositions.self, value: [
                    FlightPoint(record: record, dock: dock, page: page, frame: proxy.frame(in: .global))
                ])
            }
        }
    }
}

struct OrderFlightLayer: ViewModifier {
    let model: LedgerModel
    let covers: CoverLoader?
    let page: LedgerPage
    let history: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var positions: [FlightPoint] = []
    @State private var flights: [OrderFlight] = []
    @State private var arrivals: [LedgerPage: UUID] = [:]

    func body(content: Content) -> some View {
        content
            .environment(\.orderArrivals, arrivals)
            .onPreferenceChange(OrderPositions.self) { positions = $0 }
            .onChange(of: model.snapshot.records) { previous, current in
                guard !reduced, page == .trade || page == .transit || (page == .more && history) else { return }
                let points = positions.filter { $0.page == page && $0.record != nil }
                guard !points.isEmpty else { return }
                let before = index(previous), after = index(current)
                var next: [OrderFlight] = []
                for point in points {
                    guard let id = point.record, let old = before[id], let new = after[id],
                          let destination = OrderFlight.destination(from: old.status, to: new.status, page: page),
                          let target = positions.first(where: { $0.dock == destination })?.frame,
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
