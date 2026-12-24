// 本机账本支持的写接口，对照 server/http_endpoints.py。其余接口都要连接服务器。
import Foundation
import ObiCore

extension LocalStore {
    typealias Command = @Sendable (LocalStore, LocalRow) throws -> JSONValue

    static let commands: [String: Command] = [
        "/api/records": { try $0.saveRecords($1, metadataOnly: false) },
        "/api/records/metadata": { try $0.saveRecords($1, metadataOnly: true) },
        "/api/records/correction": { try $0.correctRecord($1) },
        "/api/bulk": { try $0.bulk($1) },
        "/api/listing/details": { try $0.saveListing($1) },
        "/api/sales": { try $0.sell($1) },
        "/api/sale-update": { try $0.updateSale($1) },
        "/api/sale-action": { try $0.saleAction($1) },
        "/api/shipments": { try $0.ship($1) },
        "/api/shipment-update": { try $0.updateShipment($1) },
        "/api/shipment-action": { try $0.shipmentAction($1) },
        "/api/reservations": { try $0.changeReservations($1) },
        "/api/purchase-drafts/discard": { try $0.discardDraft($1) },
        "/api/album-favorites": { try $0.setFavorite($1) },
        "/api/showcase/groups": { try $0.changeShowcase($1) },
        "/api/modules": { try $0.setModules($1) },
    ]

    /// 这次写入可能要折算的日元日期，写入前先备好汇率。
    func rateDays(path: String, body: LocalRow) throws -> [String] {
        let table: Table? = path == "/api/shipment-update" ? .shipments : path == "/api/sale-update" ? .sales : nil
        guard table != nil || ["/api/shipments", "/api/sales"].contains(path) else { return [] }
        let before = try table.flatMap { try find($0, body.text("id")) } ?? [:]
        let units = ["currency", "packingCurrency", "dutyCurrency"]
        guard units.contains(where: { body.text($0) == "JPY" || before.text($0) == "JPY" }) else { return [] }
        return [(body["date"] ?? before["date"]).pythonText].filter { !$0.isEmpty }
    }
}
