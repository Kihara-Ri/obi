// 登录两步的状态：连通才进动态码、错码留在原处、网络故障可用原码重试、授权过期不能换服务器。
import Foundation
import ObiNetwork
import ObiSync
import Testing
@testable import Obi

@MainActor
struct SignInFlowTests {
    private let home = URL(string: "https://obi.example.com")!

    private func flow(_ server: URL? = nil, locked: Bool = false, error: (any Error)? = nil,
                      sent: @escaping @MainActor (String) -> Void = { _ in }) -> SignInFlow {
        let home = home
        return SignInFlow(server: server, locked: locked, connect: { address in
            guard address == "obi.example.com" else { throw APIError.networkUnavailable(.cannotConnectToHost) }
            return home
        }, authorize: { _, code in
            sent(code)
            if let error { throw error }
        })
    }

    @Test func serverMustAnswerBeforeCode() async {
        let flow = flow()
        #expect(flow.step == .server)
        flow.address = "wrong.example.com"
        await flow.checkServer()
        #expect(flow.step == .server && flow.problem == "无法连接服务器" && flow.address == "wrong.example.com")
        flow.address = "obi.example.com"
        #expect(flow.problem == nil)
        await flow.checkServer()
        #expect(flow.step == .code && flow.origin == home)
    }

    @Test func rememberedServerStartsAtCode() {
        let flow = flow(home)
        #expect(flow.step == .code && flow.address == "obi.example.com")
        flow.changeServer()
        #expect(flow.step == .server && flow.address == "obi.example.com")
    }

    @Test func sixDigitsSubmitOnce() async {
        var sent: [String] = []
        let flow = flow(home) { sent.append($0) }
        await flow.enter("12345")
        #expect(sent.isEmpty)
        await flow.enter("１２３ 456")
        await flow.enter("123457")
        #expect(sent == ["123456"] && flow.finished)
    }

    @Test func rejectedCodeStaysUntilNextDigit() async {
        let flow = flow(home, error: SignInError.failed("动态码不正确"))
        await flow.enter("123456")
        #expect(flow.shown == "123456" && flow.code.isEmpty && flow.problem != nil && !flow.canRetry)
        await flow.enter("7")
        #expect(flow.shown == "7" && flow.problem == nil)
    }

    @Test func networkFailureKeepsCodeForRetry() async {
        var count = 0
        let flow = flow(home, error: APIError.timedOut) { _ in count += 1 }
        await flow.enter("123456")
        #expect(flow.canRetry && flow.code == "123456")
        await flow.verify()
        #expect(count == 2)
    }

    @Test func expiredSessionKeepsItsServer() {
        let flow = flow(home, locked: true)
        flow.changeServer()
        #expect(flow.step == .code)
    }

    @Test func startingLocallyReportsFailureInPlace() async {
        let flow = flow()
        await flow.start { throw SignInError.failed("空间不足") }
        #expect(flow.problem == "空间不足" && !flow.busy)
        var started = 0
        await flow.start { started += 1 }
        #expect(started == 1 && flow.problem == nil)
    }
}
