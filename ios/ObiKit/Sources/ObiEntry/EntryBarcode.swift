// 移植 web/src/forms/record/useBarcodeRecheck.ts 与 ReleaseLookupSection 的条码输入路径。
import Foundation
import ObiCore

/// 校验录入条码的长度与 GS1 校验位。
public func barcodeError(_ value: String, incomplete: String = "条码需 8、12、13 或 14 位数字") -> String {
    guard value.matches(#"\A(?:[0-9]{8}|[0-9]{12,14})\z"#) else { return incomplete }
    let digits = value.utf8.reversed().map { Int($0 - 48) }
    let sum = digits.dropFirst().enumerated().reduce(0) { $0 + $1.element * ($1.offset.isMultiple(of: 2) ? 3 : 1) }
    return (10 - sum % 10) % 10 == digits.first ? "" : "条码校验位不对，请核对是否输错了一位"
}

extension RecordEntryModel {
    /// 扫码后用条码查询；可与自动输入查询合并。
    @discardableResult public func scanBarcode(_ code: String) async -> Outcome? {
        setMode(.barcode)
        changeBarcode(code)
        return await search(kind: .barcode, value: barcode)
    }

    /// 为共用输入框识别查询方式，保留条码落空后输入的唱片编号。
    public func changeQuery(_ raw: String) {
        let kind: QueryKind = mode == .catalog && !barcode.isEmpty ? .catalog
            : raw.nfkc.matches(#"^[0-9\s-]*$"#) ? .barcode : .catalog
        setMode(kind)
        if kind == .barcode { changeBarcode(raw) } else { changeCatalogNumber(raw) }
    }

    func recheckBarcode(_ value: String) async {
        guard searching == nil, verification == .pending else { return }
        let error = value.isEmpty ? "条码已清空，可改用编号确认版本"
            : barcodeError(value, incomplete: "请输入完整条码（8、12、13 或 14 位）")
        if !error.isEmpty {
            verification = .failed
            flow = flowStep(flow, .result(kind: .barcode, outcome: .invalid(message: error)))
            return
        }
        let stamp = sequence
        if !verifiedID.isEmpty && !isOffline {
            busy = true
            let check = try? await catalog.verifyBarcode(value, releaseID: verifiedID)
            guard sequence == stamp && !Task.isCancelled else { return }
            if let check {
                var info = draft.releaseInfo.overlay(identityFromId(verifiedID)).overlay(keptIdentity)
                info = info.withText("barcodeConfirmedByUser", check.text("barcodeConfirmedByUser"))
                draft.releaseInfo = info
                verification = .verified
                busy = false
                return
            }
        }
        recheck = nil
        _ = await search(kind: .barcode, value: value)
    }
}
