// 选择新日期和重选原日期都要通知浮层，纯浏览不提交。
import Testing
import UIKit
@testable import Obi

@MainActor @Test func purchaseCalendarFinishesOnNewOrRepeatedDay() throws {
    let initial = try #require(EntryPurchaseDay.parse("2026-12-26"))
    var picked: [String] = []
    let delegate = PurchaseCalendar(initial: initial) { picked.append($0) }.makeCoordinator()
    let selection = UICalendarSelectionSingleDate(delegate: delegate)
    let other = DateComponents(year: 2027, month: 1, day: 2)
    #expect(delegate.dateSelection(selection, canSelectDate: other))
    #expect(delegate.dateSelection(selection, canSelectDate: nil))
    #expect(picked.isEmpty)
    delegate.dateSelection(selection, didSelectDate: nil)
    delegate.dateSelection(selection, didSelectDate: other)
    #expect(picked == ["2026-12-26", "2027-01-02"])
}
