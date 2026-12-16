// 库存横滑不能抢左缘或纵向滚动，展示缩放和胶片吸附只在有效范围内变化。
import SwiftUI
import Testing
@testable import Obi

@MainActor @Test func shelfSwipeDirectionAndEdge() {
    #expect(!ShelfSwipeHeader.horizontal(start: 8, movement: CGSize(width: 92, height: 0)))
    #expect(!ShelfSwipeHeader.horizontal(start: 90, movement: CGSize(width: 76, height: 98)))
    #expect(ShelfSwipeHeader.horizontal(start: 90, movement: CGSize(width: -80, height: 8)))
}

@MainActor @Test func galleryPinchStopsAtSizeBounds() {
    #expect(GallerySizing.density(1, scale: 1.1) == 1)
    #expect(GallerySizing.density(1, scale: 0.7) == 0)
    #expect(GallerySizing.density(1, scale: 1.3) == 2)
    #expect(GallerySizing.density(0, scale: 0.4) == 0)
    #expect(GallerySizing.density(2, scale: 1.9) == 2)
}

@MainActor @Test func filmCentersFirstAndLastAtEveryDensity() {
    for size: CGFloat in [220, 320, 380] {
        #expect(ManualFilm.margin(width: 400, size: size) + size / 2 == 200)
    }
    #expect(ManualFilm.margin(width: 0, size: 220) == 0)
}
