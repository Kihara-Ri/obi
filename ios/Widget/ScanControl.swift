// 控制中心、锁屏底部和操作按钮上的扫码入口。
import SwiftUI
import WidgetKit

struct ScanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ObiScan") {
            ControlWidgetButton(action: ScanAlbum()) {
                Label("唱片店查重", systemImage: "barcode.viewfinder")
            }
        }
        .displayName("唱片店查重")
        .description("打开相机，扫条码看有没有买过。")
    }
}
