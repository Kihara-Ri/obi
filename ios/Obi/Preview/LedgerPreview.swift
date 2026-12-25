// Xcode 预览使用虚构的只读账本，覆盖库存、包裹、月份和待处理状态。
#if DEBUG
import Foundation
import ObiCore
import ObiSync
import SwiftUI

@MainActor
private enum LedgerPreview {
    static func model() -> LedgerModel {
        do {
            var snapshot = LedgerSnapshot()
            try snapshot.apply(SyncChanges(data: Data(source.utf8)))
            return LedgerModel(preview: snapshot, pending: [
                PendingOperation(path: "/api/records", body: Data(), summary: "新增 · 海边的留声机"),
                PendingOperation(path: "/api/records/metadata", body: Data(), summary: "更正 · 雨后的纸船",
                                 state: .needsAttention(status: 409, message: "服务器上的副本已更新"))
            ], phase: .offline)
        } catch {
            preconditionFailure("内置预览样例不符合账本协议：\(error)")
        }
    }

    private static let source = """
    {
      "cursor":"preview:1:sample", "epoch":"preview", "version":1, "reset":true,
      "settings":{}, "modules":{"enabled":{"circulation":true,"acquisition":true,"trading":true}},
      "audit":[], "service":{},
      "drop":{"records":[],"sales":[],"shipments":[]},
      "put":{
        "records":[
          {"id":"preview-stock-1","status":"domestic","title":"雨后的纸船","artist":"北窗乐队",
           "cost":"42.80","price":"41.00","buyPostage":"1.80","currency":"CNY","date":"2026-10-10",
           "location":"旧唱片铺","obi":"有侧标","packaging":{"structure":"jewel","thickness":"standard"},
           "releaseInfo":{"catalogNumber":"EX-001","barcode":"0123456789012","country":"JP","format":"CD",
                          "releaseDate":"2024-10-01","label":"河岸唱片","edition":"首版"},
           "note":"内页完整"},
          {"id":"preview-stock-2","status":"domestic","title":"走廊尽头的灯","artist":"午后电台","cost":null,
           "releaseInfo":{"catalogNumber":"EX-002","country":"TW","format":"CD"}},
          {"id":"preview-overseas","status":"overseas","title":"海边的留声机","artist":"北窗乐队",
           "cost":"30.16","price":"600","currency":"JPY","date":"2026-11-10",
           "releaseInfo":{"catalogNumber":"EX-003","country":"JP","format":"CD"}},
          {"id":"preview-transit","status":"transit","title":"候鸟的地图","artist":"白桦三重奏",
           "cost":"58.00","price":"500","currency":"JPY","shipmentId":"preview-shipment","label":"261208-01"},
          {"id":"preview-sold","status":"sold","title":"静止的云","artist":"北窗乐队","cost":"20.00","date":"2026-09-10"}
        ],
        "sales":[
          {"id":"preview-sale","status":"complete","date":"2026-10-29","receivedDate":"2026-11-02",
           "items":[{"recordId":"preview-sold","net":"36.70","profit":"16.70"}]}
        ],
        "shipments":[
          {"id":"preview-shipment","status":"transit","date":"2026-12-08","batch":"261208","method":"空运",
           "currency":"JPY","items":[{"recordId":"preview-transit","fee":"17.00","feeOriginal":"340"}]}
        ]
      }
    }
    """
}

#Preview("账本") {
    LedgerTabs(model: LedgerPreview.model(), covers: nil, reauthorize: {}, signOut: LedgerSignOut())
}

#Preview("同步队列") {
    NavigationStack { PendingOperationsView(model: LedgerPreview.model()) }
}
#endif
