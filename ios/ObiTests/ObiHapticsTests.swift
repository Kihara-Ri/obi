// 模拟器只检查回调次数，触感由 iPhone 实测。
import Testing
@testable import Obi

@MainActor @Test func selectionFeedbackOnlyOnChangedChoice() {
    var ticks = 0
    ObiHaptics.selection(from: GalleryMode.film, to: .film) { ticks += 1 }
    ObiHaptics.selection(from: 22, to: 22) { ticks += 1 }
    #expect(ticks == 0)
    ObiHaptics.selection(from: GalleryMode.film, to: .table) { ticks += 1 }
    #expect(ticks == 1)
    ObiHaptics.selection(from: 22, to: 23) { ticks += 1 }
    ObiHaptics.selection(from: 23, to: 22) { ticks += 1 }
    #expect(ticks == 3)
}
