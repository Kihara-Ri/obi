// 与网页及服务器共用仓库中的格式样例，不将测试文件编入客户端。
import Foundation
import ObiCore
@testable import ObiEntry
import Testing

private struct MediaCase: Decodable {
    let format: String
    let medium: String?
    let digital: Bool?
}

@Test func sharedMediaContract() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let url = folder.appendingPathComponent("../../../../contracts/media.json").standardizedFileURL
    let rows = try JSONDecoder().decode([MediaCase].self, from: Data(contentsOf: url))
    for row in rows {
        #expect(mediumOf(row.format)?.rawValue == row.medium)
        #expect(digitalFormat(row.format) == (row.digital ?? false))
    }
}

private struct LedgerCases: Decodable {
    struct Amount: Decodable {
        let wire: String?
        let CNY: String
        let JPY: String
    }
    let statuses: [String: String]
    let money: [Amount]
}

@Test func sharedLedgerContract() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let url = folder.appendingPathComponent("../../../../contracts/ledger.json").standardizedFileURL
    let cases = try JSONDecoder().decode(LedgerCases.self, from: Data(contentsOf: url))
    let expected: [String: RecordStatus] = [
        "overseas": .overseas, "transit": .transit, "domestic": .domestic,
        "shipping": .shipping, "sold": .sold, "trash": .trash,
    ]
    #expect(Set(cases.statuses.keys) == Set(expected.keys))
    for key in cases.statuses.keys { #expect(RecordStatus(key) == expected[key]) }
    for item in cases.money {
        let value = Money(item.wire)
        #expect((value?.formatted(as: .cny) ?? "—") == item.CNY)
        #expect((value?.formatted(as: .jpy) ?? "—") == (item.wire == nil ? "—" : item.JPY + " 円"))
    }
}
