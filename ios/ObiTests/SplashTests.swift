// 核对开屏退场的起止画面、封面请求校验和库存结果复用。
import Foundation
import QuartzCore
import ObiCore
import ObiShelf
import Testing
@testable import Obi

@Test func splashLeavesFromStillDiscToEmptyScreen() {
    let start = SplashPose.leaving(0, reduced: false), end = SplashPose.leaving(SplashPose.exit, reduced: false)
    #expect(start == SplashPose(hole: 1))
    #expect(max(end.discOpacity, end.veil, end.text) < 0.001)
    #expect(abs(end.split - 0.52) < 0.001)
    let calm = SplashPose.leaving(200, reduced: true)
    #expect(calm.split == 0 && calm.hole == 0 && calm.veil == 0)
}

@Test func artworkRequestAcceptsOnlyLedgerCovers() {
    func path(_ value: String) -> String? { ArtworkReference.cover(value).request?.path }
    #expect(path("/api/cover/0123456789abcdef.jpg") != nil)
    #expect(path("/api/cover/0123456789abcdef.webp") != nil)
    for bad in ["/api/cover/0123456789abcde.jpg", "/api/cover/0123456789abcdeff.jpg", "/api/cover/0123456789ABCDEF.jpg",
                "/api/cover/0123456789abcdef.gif", "/api/cover/0123456789abcdef.jpg/x", "/api/cover/../../secret.jpg", ""] {
        #expect(path(bad) == nil)
    }
    #expect(ArtworkReference.photo(recordID: String(repeating: "a", count: 32), index: 0, revision: 0).request != nil)
    #expect(ArtworkReference.photo(recordID: String(repeating: "g", count: 32), index: 0, revision: 0).request == nil)
}

@MainActor @Test func shelfPositionsPairOnlyAfterSwitchingDisplay() {
    let positions = ShelfPositions()
    positions.viewport = CGRect(x: 0, y: 0, width: 402, height: 778)
    func item(_ mode: ShelfDisplay) -> ShelfFrame {
        ShelfFrame(id: "a", cover: "a", display: mode, frame: CGRect(x: 10, y: 100, width: 76, height: 76))
    }
    positions.turn(to: .list)
    positions.put(item(.list))
    #expect(positions.takeMoves().isEmpty)
    positions.turn(to: .cards)
    positions.put(item(.list))
    #expect(positions.takeMoves().isEmpty)
    positions.turn(to: .list)
    positions.put(item(.list))
    positions.turn(to: .cards)
    positions.remove("a", .list)
    positions.put(item(.cards))
    #expect(positions.takeMoves().map(\.id) == ["a"])
}

@MainActor @Test func vinylRotorUsesOneContinuousCompositorAnimation() throws {
    let rotor = VinylRotorView()
    rotor.frame = CGRect(x: 0, y: 0, width: 76, height: 76)
    rotor.layoutIfNeeded()
    rotor.configure(spinning: true, dark: false)
    let animation = try #require(rotor.rotor.animation(forKey: VinylRotorView.rotationKey) as? CABasicAnimation)
    #expect(animation.keyPath == "transform.rotation.z")
    #expect(animation.repeatCount == .infinity)
    #expect(animation.duration == VinylRotorView.duration)
    rotor.configure(spinning: true, dark: true)
    let unchanged = try #require(rotor.rotor.animation(forKey: VinylRotorView.rotationKey) as? CABasicAnimation)
    #expect(unchanged.beginTime == animation.beginTime)
    rotor.configure(spinning: false, dark: true)
    #expect(rotor.rotor.animation(forKey: VinylRotorView.rotationKey) == nil)
}
