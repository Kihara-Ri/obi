// 回滚跳转的退款说明，对照 web/src/forms/ConfirmForm.tsx；校验与正文由 ObiTrade 生成。
import ObiTrade

enum RefundCopy {
    static func hint(mode: SaleRefundMode?, circulation: Bool) -> String {
        switch mode {
        case .unshipped: "专辑没离手，回到售出前的库存；平台扣费与寄出运费清零，不计损失。"
        case .returned:
            "买家收到后退回，专辑回到\(circulation ? "国内库存" : "我的收藏")；平台扣费、寄出运费与自己承担的寄回运费记为损失。"
        case nil: "先选场景：还没发货就退款，还是买家收到后退货。"
        }
    }
}
