// 复核交易界面与网页 ConfirmForm、SaleCard、ShippingPage 的展示分支。
import Foundation
import ObiCore
import ObiSync
import ObiTrade
import Testing
@testable import Obi

@Test func tradeConfirmationCopyDistinguishesRefundScenariosAndModules() {
    let unshipped = Sale(.object([JSONMember("status", .string("refunded")), JSONMember("unshipped", .bool(true))]))
    let returned = Sale(.object([JSONMember("status", .string("returned")), JSONMember("returnPostage", .string("4.12"))]))
    let restore = TradePresentation.confirmationNote(.undoRefund, sale: unshipped, acquisition: false)
    #expect(restore.contains("清零的平台扣费与寄出运费恢复"))
    #expect(restore.contains("专辑已再次售出或移动时不能撤销"))
    #expect(!restore.contains("寄回运费清空"))
    let undoReturn = TradePresentation.confirmationNote(.undoRefund, sale: returned, acquisition: true)
    #expect(undoReturn.contains("寄回运费清空"))
    #expect(!undoReturn.contains("清零的平台扣费"))
    #expect(TradePresentation.confirmationNote(.receive, sale: unshipped, acquisition: false).contains("到账金额计入统计"))
    #expect(TradePresentation.confirmationNote(.receive, sale: unshipped, acquisition: true).contains("利润计入统计"))
    let open = Sale(.object([JSONMember("status", .string("shipping"))]))
    let done = Sale(.object([JSONMember("status", .string("complete")), JSONMember("receivedDate", .string("2026-12-03"))]))
    let all = LedgerModules(modules: nil), plain = LedgerModules(modules: .object([JSONMember("enabled", .object([JSONMember("circulation", .bool(false))]))]))
    #expect(TradePresentation.refundNote(.returned, sale: open, modules: plain).contains("我的收藏"))
    #expect(TradePresentation.refundNote(.returned, sale: open, modules: all).contains("国内库存"))
    #expect(!TradePresentation.refundNote(.returned, sale: open, modules: all).contains("到账时"))
    #expect(TradePresentation.refundNote(.kept, sale: done, modules: all).contains("\(LedgerDate.day("2026-12-03"))到账时已经算进去的利润"))
    let late = Sale(.object([JSONMember("status", .string("returned")), JSONMember("receivedDate", .string("2026-12-03"))]))
    #expect(TradePresentation.confirmationNote(.undoRefund, sale: late, acquisition: true).contains("回到「已售出」"))
}

@Test func pendingTradeRowsIdentifyTargetsAndHideOnlyAffectedActions() throws {
    let create = PendingOperation(path: "/api/sales", body: Data(#"{"ids":["copy"],"gross":"250.00"}"#.utf8),
                                  summary: "卖出")
    let update = PendingOperation(path: "/api/sale-update", body: Data(#"{"id":"sale","fees":"5.00"}"#.utf8),
                                  summary: "修改费用", state: .needsAttention(status: 409, message: "冲突"))
    let action = PendingOperation(path: "/api/sale-action", body: Data(#"{"id":"sale","action":"cancel"}"#.utf8),
                                  summary: "撤销售出")
    let other = PendingOperation(path: "/api/shipment-action", body: action.body, summary: "签收")
    let queue = TradeQueuePresentation([create, action, update, other])
    #expect(queue.saleIDs == [Array("sale".utf8)])
    #expect(queue.newSales.map(\.label) == ["已排队"])
    #expect(queue.entry(forCopy: "copy")?.id == create.id)
    #expect(queue.entry(forSale: "sale")?.label == "待处理")
    #expect(queue.entry(forSale: "other") == nil)
    let sale = Sale(.object([JSONMember("id", .string("sale")), JSONMember("status", .string("shipping"))]))
    let card = TradeLedger.card(for: sale, in: LedgerSnapshot(), today: "2026-12-12")
    #expect(TradePresentation.visibleActions(card, hasPendingWrite: false) == [.editCosts, .receive, .terms, .refund, .cancel])
    #expect(TradePresentation.visibleActions(card, hasPendingWrite: true).isEmpty)
    let summary = TradeLedger.shippingSummary(LedgerSnapshot(), today: "2026-12-12")
    #expect(!TradePresentation.showsShippingAmounts(summary, hasQueuedSales: true))
    #expect(TradePresentation.showsShippingAmounts(summary, hasQueuedSales: false))
}

@Test func tradeAgentSourceTracksServerSettlementAndLocksOnlyPrice() throws {
    let facts = JSONMember("xianyuSettlement", .object([
        JSONMember("buyerReceived", .bool(true)), JSONMember("settledDate", .string("2026-12-12"))
    ]))
    let paid = [
        JSONMember("id", .string("sale")), JSONMember("xianyuOrder", .object([])),
        JSONMember("items", .array([.object([]), .object([])]))
    ]
    let shipping = Sale(.object(paid + [JSONMember("status", .string("shipping")), facts]))
    let complete = Sale(.object(paid + [JSONMember("status", .string("complete")), facts,
                                       JSONMember("receivedDate", .string("2026-12-12"))]))
    #expect(TradePresentation.agentLabel(try #require(SaleAgentFacts(shipping))) == "闲鱼同步")
    #expect(TradePresentation.agentLabel(try #require(SaleAgentFacts(complete))) == "闲鱼同步 · 已结算")
    #expect(!complete.canEditPrices)
    #expect(complete.allowedActions == [.refund, .editCosts])
}

@Test func tradeRateCopyHidesOfflineEstimatesAndKeepsCurrencyFacts() {
    let quote = TradeRateQuote(.object([
        JSONMember("requestedDate", .string("2026-12-12")), JSONMember("quoteDate", .string("2026-12-11")),
        JSONMember("rate", .string("4.50"))
    ]))
    #expect(TradePresentation.rateLine(online: false, hasPrice: true, quoteRequested: true, quote: quote, gross: 45)
            == "联网后由服务器折算")
    #expect(TradePresentation.rateLine(online: true, hasPrice: true, quoteRequested: true, quote: quote, gross: 45)
            == "折合 ¥45.00 · \(LedgerDate.day("2026-12-11"))报价 · 100 円 = ¥4.50")
    #expect(TradePresentation.originalAmount(yen: Money("100"), cny: nil) == "100 円（—）")
}

@Test func orderArtworkFollowsAcknowledgedTransitionsOnly() {
    #expect(OrderFlight.destination(from: .shipping, to: .sold, page: .trade) == .more)
    #expect(OrderFlight.destination(from: .shipping, to: .overseas, page: .trade) == .stock)
    #expect(OrderFlight.destination(from: .shipping, to: .domestic, page: .trade) == .stock)
    #expect(OrderFlight.destination(from: .domestic, to: .shipping, page: .more) == .trade)
    #expect(OrderFlight.destination(from: .transit, to: .domestic, page: .transit) == .stock)
    #expect(OrderFlight.destination(from: .transit, to: .overseas, page: .transit) == .stock)
    #expect(OrderFlight.destination(from: .shipping, to: .shipping, page: .trade) == nil)
    #expect(OrderFlight.destination(from: .shipping, to: .sold, page: .transit) == nil)
    #expect(OrderFlight.destination(from: .domestic, to: .transit, page: .transit) == nil)
}

@MainActor @Test func tradeBrandAliasesLoadWebMarks() {
    for name in ["Amazon", "楽天", "雅虎", "メルカリ", "BOOKOFF", "闲鱼", "paypay", "Disk Union",
                 "駿河屋", "Meditations", "レコファン", "タワレコ", "淘宝", "丸善"] {
        #expect(OrderChannel.icon(name) != nil)
    }
    #expect(OrderChannel.icon(TradeRules.privateChannel) == nil)
    #expect(OrderChannel.icon("示例二手平台") == nil)
}

@Test func csvNameKeepsServerDateWithoutAcceptingPaths() {
    #expect(CSVFilename.parse("attachment; filename=\"sales-20261213.csv\"", sales: true) == "sales-20261213.csv")
    #expect(CSVFilename.parse("attachment; FILENAME=albums-20261213.csv", sales: false) == "albums-20261213.csv")
    for name in ["../sales-20261213.csv", "albums-20261213.csv", "sales-20261213.csv.html", "sales-123.csv"] {
        #expect(CSVFilename.parse("attachment; filename=\"\(name)\"", sales: true) == "sales.csv")
    }
    #expect(CSVFilename.parse(nil, sales: false) == "albums.csv")
}

@MainActor @Test func saleFormShowsAlbumFactsAndShortDateLikeWeb() throws {
    let json = #"{"id":"a","title":"唱片","artist":"艺人","pressing":"日版","obi":"带侧标","cost":"51.70"}"#
    let known = Record(try JSONValue(data: Data(json.utf8)))
    let line = TradePresentation.albumLine(known, showsCost: true)
    #expect(line.hasPrefix("艺人 · 日本（待核对）·带侧标"))
    #expect(line.hasSuffix("成本 ¥51.70"))
    #expect(!TradePresentation.albumLine(known, showsCost: false).contains("成本"))
    let unknown = Record(try JSONValue(data: Data(#"{"id":"b","title":"唱片"}"#.utf8)))
    #expect(TradePresentation.albumLine(unknown, showsCost: true) == "成本待补")
    #expect(ObiDateChips.short("2026-09-05") == "9月5日")
}
