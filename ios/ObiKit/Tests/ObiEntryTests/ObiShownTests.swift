// 核对侧标只在会带侧标的地区写明有无。
import Foundation
@testable import ObiEntry
import Testing

@Test func obiIsShownOnlyWhereItMatters() {
    #expect(obiShown("日本", "原无侧标") == "原无侧标")
    #expect(obiShown("日本", "无侧标") == "无侧标")
    #expect(obiShown("中国台湾", "无侧标") == "无侧标")
    #expect(obiShown("美国", "无侧标") == "")
    #expect(obiShown("中国香港", "无侧标") == "无侧标")
    #expect(obiShown("韩国", "无侧标") == "无侧标")
    #expect(obiShown("中国澳门", "无侧标") == "")
    #expect(obiShown("欧洲", "带侧标") == "带侧标")
    #expect(obiShown("地区待核对", "无侧标") == "无侧标")
    #expect(copyObi("原无侧标", textFields(["country": "JP"])) == "原无侧标")
}
