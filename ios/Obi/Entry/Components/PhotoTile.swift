// 稳定的缩略图标识把处理状态与顺序交给录入表单管理。
import SwiftUI
import UIKit

/// 照片条中的一个位置，状态更换时应保留同一个 ID。
struct PhotoTile: Identifiable {
    /// 缩略图可呈现的状态。
    enum State {
        /// 正在处理原图。
        case processing
        /// 由调用方生成的缩略图。
        case complete(UIImage)
        /// 可删除的处理失败项，带原因。
        case failed(String)

        /// 菜单缩略图的读屏状态。
        var accessibilityValue: String {
            switch self {
            case .processing: "处理照片中"
            case .complete: ""
            case .failed(let reason): reason
            }
        }

        fileprivate var kind: Int {
            switch self {
            case .processing: 0
            case .complete: 1
            case .failed: 2
            }
        }
    }

    /// 缩略图的稳定标识。
    let id: UUID
    /// 当前处理状态。
    var state: State
}

struct PhotoTileView: View {
    let tile: PhotoTile
    let size: CGFloat

    var body: some View {
        Color.secondary.opacity(0.1)
            .frame(width: size, height: size)
            .overlay {
                ZStack {
                    switch tile.state {
                    case .processing:
                        ProgressView()
                    case .complete(let image):
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                    case .failed(let reason):
                        VStack(spacing: 4) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(Color(uiColor: .systemRed))
                            Text(reason)
                                .font(.caption2)
                                .lineLimit(2)
                                .padding(.horizontal, 4)
                        }
                    }
                }
                .transition(.opacity)
                .animation(LedgerMotion.fade, value: tile.state.kind)
            }
            .clipShape(.rect(cornerRadius: 12))
    }
}
