// 日元参考汇率。读账本只用缓存，联网取数单独进行。对照 rates.py 与 rate_provider.py。
import Foundation
import ObiCore

/// 取一段日期的「100 日元兑人民币」，失败即抛错。
typealias RateFetch = @Sendable (_ start: String, _ end: String) async throws -> [String: String]

enum LocalRates {
    static let source = "ECB / Frankfurter"
    static let ttl = 300

    /// 能用来入账的报价：日期对得上，且取自当天或之前 14 天内。
    static func isBasis(_ quote: LocalRow, _ day: String) -> Bool {
        guard quote.text("requestedDate") == day, ["exact", "previous"].contains(quote.status),
              let age = LocalDay.between(quote.text("quoteDate"), day), 0...14 ~= age,
              let rate = LocalMoney.parse(quote.text("rate")) else { return false }
        return rate > 0
    }

    static func isPending(_ package: LocalRow) -> Bool {
        package["ratePending"].truthy && package.status != "cancelled"
            && ShipmentMoney.names.contains { package.text($0.1) == "JPY" }
    }

    static func fetch(_ start: String, _ end: String) async throws -> [String: String] {
        var request = URLRequest(url: URL(string: "https://api.frankfurter.dev/v1/\(start)..\(end)?base=JPY&symbols=CNY")!)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1 << 20 else { throw URLError(.badServerResponse) }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> [String: String] {
        let payload = try JSONValue(data: data)
        let one = LocalMoney.parse((payload["amount"] ?? .int(1)).numberText ?? "") == 1
        guard payload["base"]?.stringValue == "JPY", one, let days = payload["rates"]?.objectMembers else {
            throw URLError(.cannotParseResponse)
        }
        return Dictionary(try days.map { day in
            guard let raw = day.value["CNY"]?.numberText, let rate = LocalMoney.parse(raw) else { throw URLError(.cannotParseResponse) }
            // 与服务器的 Decimal 乘法一样保留原有小数位数。
            let digits = raw.contains(".") ? raw.split(separator: ".")[1].reversed().drop { $0 == "0" }.count : 0
            let places = max(digits, raw.contains(".") ? 1 : 0)
            return (day.key, text(rate * 100, places: places))
        }) { $1 }
    }

    private static func text(_ value: Decimal, places: Int) -> String {
        let plain = NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
        let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count > 1 ? String(parts[1]) : ""
        if places == 0 { return plain }
        return parts[0] + "." + fraction.padding(toLength: max(places, fraction.count), withPad: "0", startingAt: 0)
    }

    /// 相近的日期合成一次请求，每段从首日前 14 天起、不超过 60 天。
    static func windows(_ days: [String]) -> [(start: String, end: String, days: [String])] {
        var rest = Set(days).sorted(), result: [(String, String, [String])] = []
        while let first = rest.first {
            let start = LocalDay.adding(-14, to: first), end = LocalDay.adding(59, to: start)
            let chunk = rest.filter { $0 <= end }
            result.append((start, chunk.last!, chunk))
            rest.removeFirst(chunk.count)
        }
        return result
    }
}

extension JSONValue {
    var numberText: String? { if case .number(let raw) = self { raw } else { nil } }
}

extension LocalStore {
    private var seconds: Int { Int(clock.now().timeIntervalSince1970) }

    private func isFresh(_ check: LocalRow) -> Bool {
        let provisional = check["provisional"] == .bool(true)
        if provisional, check.text("checkedOn") != clock.today { return false }
        return !provisional && ["exact", "previous"].contains(check.status)
            || (check["checkedAt"]?.intValue ?? 0) + LocalRates.ttl > seconds
    }

    /// 只读缓存的报价，没有时状态为 pending，不联网。
    func quote(_ day: String) throws -> LocalRow {
        var quote: LocalRow = ["requestedDate": .string(day), "quoteDate": .null, "rate": .null, "source": .string(LocalRates.source),
                               "status": .string("pending"), "checkedAt": .null, "provisional": .bool(false)]
        guard LocalDay.isValid(day) else { quote["status"] = .string("invalid"); return quote }
        let today = clock.today
        if day > today { quote["status"] = .string("future"); return quote }
        let check = rates.checks[day], recent = (LocalDay.between(day, today) ?? 0) <= 2
        if let rate = rates.values[day], !recent, check?["provisional"] != .bool(true) {
            quote.merge(["quoteDate": .string(day), "rate": .string(rate), "status": .string("exact"),
                         "checkedAt": check?["checkedAt"] ?? .null])
            return quote
        }
        if let check, isFresh(check) {
            quote.merge(check)
            if let source = check["quoteDate"]?.stringValue, let rate = rates.values[source],
               let age = LocalDay.between(source, day), 0...14 ~= age { quote["rate"] = .string(rate) }
            return quote
        }
        if rates.retryAt > seconds {
            quote.merge(["status": .string("unavailable"), "checkedAt": .int(rates.retryAt - LocalRates.ttl),
                         "provisional": .bool(recent), "checkedOn": .string(today)])
        }
        return quote
    }

    func neededDates(_ days: some Sequence<String>) throws -> [String] {
        try Set(days).filter { try quote($0).status == "pending" }.sorted()
    }

    /// 记录一段取数结果。`found` 为 nil 表示没取到，稍后再试。
    func record(_ found: [String: String]?, window: (start: String, end: String, days: [String]), error: String = "") throws {
        guard let found, found.values.allSatisfy({ LocalMoney.parse($0).map { $0 > 0 && $0 < 100_000 } == true }) else {
            rates.retryAt = seconds + LocalRates.ttl
            rates.error = error
            rates.generation += 1
            return
        }
        let today = clock.today, last = min(window.end, today)
        let values = found.filter { LocalDay.isValid($0.key) && window.start <= $0.key && $0.key <= last }
        var checks: [String: LocalRow] = [:]
        for day in window.days {
            let source = values.keys.filter { $0 <= day }.max().flatMap { (LocalDay.between($0, day) ?? 99) <= 14 ? $0 : nil }
            checks[day] = ["quoteDate": source.map(JSONValue.string) ?? .null, "checkedAt": .int(seconds),
                           "status": .string(source == nil ? "unavailable" : source == day ? "exact" : "previous"),
                           "provisional": .bool((LocalDay.between(day, today) ?? 0) <= 2), "checkedOn": .string(today)]
        }
        try rates.save(values: values, checks: checks)
        rates.retryAt = 0
        rates.error = ""
    }

    func rateStatus(needed: [String]) -> JSONValue {
        var expiries = rates.checks.values.filter { $0["provisional"] == .bool(true) || $0.status == "unavailable" }
            .map { ($0["checkedAt"]?.intValue ?? 0) + LocalRates.ttl }
        expiries.append(rates.retryAt)
        let next = expiries.filter { $0 > seconds }.min()
        return LocalRow(dictionaryLiteral:
            ("days", .int(rates.values.count)), ("latest", rates.values.keys.max().map(JSONValue.string) ?? .null),
            ("neededDates", .strings(needed)), ("retryAt", next.map(JSONValue.int) ?? .null), ("error", .string(rates.error))).json
    }
}
