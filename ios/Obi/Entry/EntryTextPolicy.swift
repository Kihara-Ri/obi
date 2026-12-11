// 外部回填必须避开正在编辑的文本框，避免覆盖原文、选区和组字。
enum EntryTextPolicy {
    static func mayApplyExternalText(isFocused: Bool) -> Bool { !isFocused }
}
