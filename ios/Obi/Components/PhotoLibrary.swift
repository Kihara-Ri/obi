// 把图片原文件存进系统相册，只申请「添加」权限，不读取用户的照片。
// Info.plist 必须有 NSPhotoLibraryAddUsageDescription：缺了它，系统分享面板也不会出现「存储图像」。
import Foundation
import Photos

enum PhotoLibrary {
    enum Failure: Error { case denied }

    /// 一次全部写入，任何一张失败就都不写。
    static func save(_ files: [URL]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            for file in files {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
            }
        }
    }
}
