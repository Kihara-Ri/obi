// 将已确认的入库回执转换为独立的委托关联请求，对照 web/src/forms/record/ReserveLink.tsx。
import Foundation
import ObiCore

public enum PendingReservationLink: Codable, Equatable, Sendable {
    /// 正文由委托模块生成。副本 ID 留空，由服务器的入库回执填入。
    case selected(body: Data, summary: String)
    /// 普通入库匹配到想要或委托，等人确认后才关联。
    case suggestion

    func operation(for recordID: String?, after source: PendingOperation) -> PendingOperation {
        func notice(_ state: PendingState) -> PendingOperation {
            // 入库已经提交，留存接续信息即可释放原照片字节。
            PendingOperation(id: source.id, path: source.path, body: Data(), summary: source.summary,
                             createdAt: source.createdAt, state: state, reservationLink: self)
        }
        guard let recordID else { return notice(.missingRecordID) }
        guard case .selected(let body, let summary) = self else { return notice(.awaitingReservationMatch(recordID)) }
        guard let fields = (try? JSONValue(data: body))?.objectMembers,
              fields.contains(where: { $0.key == "recordId" && $0.value == .null }),
              let encoded = try? JSONValue.object(fields.map { field in
                  field.key == "recordId" ? JSONMember(field.key, .string(recordID)) : field
              }).encoded() else {
            return notice(.missingRecordID)
        }
        return PendingOperation(path: "/api/reservations", body: encoded, summary: summary)
    }
}
