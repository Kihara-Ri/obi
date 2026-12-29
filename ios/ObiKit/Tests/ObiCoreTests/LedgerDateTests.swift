// 界面日期写法，用例与 web/tests/date-text.test.mjs 对应。
import Foundation
import ObiCore
import Testing

private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

@Test func datesShowTheYearOnlyWhenItIsNotThisYear() {
    #expect(LedgerDate.day("2026-12-05", now: noon(2026, 12, 29)) == "12月5日")
    #expect(LedgerDate.day("2025-12-05", now: noon(2026, 1, 2)) == "2025年12月5日")
    #expect(LedgerDate.day("2026-12-05T09:30:00", now: noon(2026, 12, 29)) == "12月5日")
    #expect(LedgerDate.day("", now: noon(2026, 12, 29)).isEmpty)
    #expect(LedgerDate.day("待核对") == "待核对")
}

@Test func momentsDropSecondsAndReleaseDatesKeepTheirPrecision() {
    let now = noon(2026, 12, 29)
    #expect(LedgerDate.moment("2026-12-05T09:30:12", now: now) == "12月5日 09:30")
    #expect(LedgerDate.moment("2026-12-05", now: now) == "12月5日")
    #expect(LedgerDate.moment(noon(2025, 3, 4), now: now) == "2025年3月4日 12:00")
    #expect(LedgerDate.release("1999-11-20") == "1999年11月20日")
    #expect(LedgerDate.release("1999-11") == "1999年11月")
    #expect(LedgerDate.release("1999") == "1999年")
    #expect(LedgerDate.release("年份不详") == "年份不详")
}

@Test func dayFollowsTheGivenToday() {
    #expect(LedgerDate.day("2027-02-10", today: "2027-02-09") == "2月10日")
    #expect(LedgerDate.day("2027-02-10", today: "2026-12-29") == "2027年2月10日")
}
