// 移植 web/src/core/regions.ts 的地区代码、顺序和中文显示。
import Foundation

private let regionCodes = """
AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR
GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP
KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT
MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW
SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG
UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW XE XU XW
""".split(whereSeparator: \.isWhitespace).map(String.init)
private let codes = Set(regionCodes)
private let priority = ["JP", "US", "GB", "XE", "CN", "HK", "TW", "XW"]
private let special = ["HK": "中国香港", "TW": "中国台湾", "MO": "中国澳门",
                       "XE": "欧洲", "XW": "全球", "XU": "地区待核对"]

/// 规范化可识别的地区代码，兼容 UK。
public func regionCode(_ raw: String?) -> String {
    let code = (raw ?? "").trimmed.uppercased()
    return code == "UK" ? "GB" : codes.contains(code) ? code : ""
}

/// 简体中文地区名。
public func regionName(_ raw: String?) -> String {
    let code = regionCode(raw)
    if code.isEmpty { return (raw ?? "").trimmed }
    return special[code] ?? Locale(identifier: "zh-Hans").localizedString(forRegionCode: code) ?? code
}

/// 地区选择器的显示名。
public func regionOption(_ code: String) -> String {
    code == "XU" ? "地区待核对" : "\(regionName(code))（\(code)）"
}

/// 具体地区选项，常用地区排前，不含 XU。
public let REGION_CHOICES = (priority + regionCodes.filter { $0 != "XU" && !priority.contains($0) })
    .map { EntryOption(value: $0, label: regionOption($0)) }

/// 绑定版本的地区更正选项。
public let REGION_OPTIONS = [EntryOption(value: "", label: "沿用原地区")] + REGION_CHOICES
