// 记录服务端允许原样重发的账本写入路径及回执分类。
import Foundation
import ObiNetwork

enum IdempotentWrites {
    // 同 server/idempotency.py 的 SUPPORTED，由 ObiSyncTests 核对。
    static let supported: Set<String> = [
        "/api/records", "/api/records/metadata", "/api/records/correction", "/api/bulk",
        "/api/sales", "/api/sale-action", "/api/sale-update", "/api/shipments",
        "/api/shipment-action", "/api/shipment-update", "/api/listing/details",
        "/api/reservations", "/api/purchase-drafts/discard", "/api/album-favorites",
        "/api/showcase/groups", "/api/modules", "/api/restore", "/api/artists/bind",
        "/api/artists/work-link", "/api/artists/work-unlink", "/api/twins/disc-calibration",
    ]

    static func rejection(_ error: APIError) -> PendingState? {
        let response: APIResponse
        switch error {
        case .validationFailed(let value), .idempotencyMismatch(let value):
            response = value
        case .conflict(let value) where value.serverMessage != "同一操作正在处理":
            response = value
        case .httpError(let value) where (400..<500).contains(value.statusCode):
            response = value
        default:
            return nil
        }
        return .needsAttention(status: response.statusCode, message: error.localizedDescription)
    }

    static func needsFullPull(_ response: APIResponse) -> Bool {
        struct Receipt: Decodable {
            let ok: Bool
            let replayed: Bool
        }
        guard response.idempotentReplay,
              let receipt = try? JSONDecoder().decode(Receipt.self, from: response.body)
        else { return false }
        return receipt.ok && receipt.replayed
    }
}
