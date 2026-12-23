// 售出日汇率报价，供交易表单估算到手，对照 web/src/forms/shared.ts 的 useRate。
import Network
import ObiSync
import ObiTrade
import SwiftUI

/// 报价任务随当前连接、原售出日及网络状态取消或替换。
struct TradeRatePreview<Content: View>: View {
    let ledger: LedgerModel
    let quoteDate: (Bool) -> String?
    @ViewBuilder let content: (Bool, TradeRateQuote?) -> Content

    @State private var pathAvailable: Bool?
    @State private var response: Response?

    private struct Key: Equatable {
        let date: String
        let client: ObjectIdentifier
    }

    private struct Response {
        let key: Key
        let quote: TradeRateQuote?
    }

    var body: some View {
        let client = ledger.apiClient
        let online = client != nil && ledger.phase != .offline && ledger.phase != .needsLogin && pathAvailable != false
        let key = client.flatMap { client in quoteDate(online).map { Key(date: $0, client: ObjectIdentifier(client)) } }
        content(online, response?.key == key ? response?.quote : nil)
            .task(id: key) {
                response = nil
                guard let key, let client else { return }
                let quote = await TradeRateClient(client: client).quote(for: key.date, isOnline: true)
                guard !Task.isCancelled else { return }
                response = Response(key: key, quote: quote)
            }
            .task { await monitorPath() }
    }

    private func monitorPath() async {
        let monitor = NWPathMonitor()
        let (paths, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
        monitor.start(queue: DispatchQueue(label: "obi.trade.reachability"))
        defer { monitor.cancel(); continuation.finish() }
        for await available in paths { pathAvailable = available }
    }
}
