// 点一次只打开一页，以及封面飞行只认自己那张专辑。
import SwiftUI
import Testing
@testable import Obi

@MainActor @Test func oneTapOpensOnePage() {
    let now = ContinuousClock.now.advanced(by: .seconds(60))
    #expect(RouteGate.open(at: now))
    // 同一次点击触发了同一行的其他入口。
    #expect(!RouteGate.open(at: now))
    #expect(!RouteGate.open(at: now.advanced(by: .milliseconds(300))))
    #expect(RouteGate.open(at: now.advanced(by: .milliseconds(600))))
}

@MainActor @Test func coverStaysPutWithoutImageOrTrip() {
    let flight = CoverFlight(), copy = CopyLink("a"), frame = LastFrame()
    frame.value = CGRect(x: 10, y: 10, width: 60, height: 60)
    flight.add(CoverPlace(copy: copy, place: ShelfZoom.shelf), frame)
    flight.takeOff(CoverPlace(copy: copy, place: ShelfZoom.shelf), cover: "/api/cover/a.png")
    #expect(flight.trip == nil)
    #expect(!flight.land(copy, at: CGRect(x: 0, y: 0, width: 88, height: 88)))
}

@Test func samePlaceIsNeededToReturnToTheRightCover() {
    let copy = CopyLink("a")
    #expect(ShelfZoom(copy: copy, order: []) != ShelfZoom(copy: copy, order: [], place: "sale"))
}

// Nested history destinations must be on the same typed path; a pop reveals
// the history page, not another shipment or an implicit view destination.
@MainActor @Test func historyShipmentAndSaleUseSinglePath() {
    let copy = CopyLink("test-copy")
    var path = NavigationPath()
    path.append(copy)
    path.append(LedgerRoute.history(copy))
    #expect(path.count == 2)
    for route in [LedgerRoute.shipment("test-shipment"), LedgerRoute.sale("test-sale")] {
        path.append(route)
        #expect(path.count == 3)
        path.removeLast()
        #expect(path.count == 2)
    }
    path.removeLast()
    #expect(path.count == 1)
}

// One shipment can be opened from several copies; their targets must not collapse.
@Test func shipmentRouteRetainsExactCopyFocus() {
    let first = CopyLink("copy-a")
    let second = CopyLink("copy-b")
    #expect(LedgerRoute.shipment("batch", focus: first) != LedgerRoute.shipment("batch", focus: second))
    #expect(LedgerRoute.shipment("batch", focus: first) != LedgerRoute.shipment("batch"))
    #expect(LedgerRoute.shipment("batch", focus: first) == LedgerRoute.shipment("batch", focus: first))
}
