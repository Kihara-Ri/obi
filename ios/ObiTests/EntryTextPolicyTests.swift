// 回归外部回填不覆盖正在编辑的录入原文。
import Testing
@testable import Obi

@Test func externalTextCanOnlyReplaceAnUnfocusedDraft() {
    #expect(!EntryTextPolicy.mayApplyExternalText(isFocused: true))
    #expect(EntryTextPolicy.mayApplyExternalText(isFocused: false))
}
