// 调试包的固定样本入口。
#if DEBUG
import Foundation

extension LedgerModel {
    /// 仅供调试包从已准备好的样本目录打开。不会使用钥匙串或网络。
    public static func openLocalSample(directory: URL) async throws -> LedgerModel? {
        let disk = LedgerDisk(directory: directory)
        guard let local = try await disk.open() else { return nil }
        return LedgerModel(local, disk: disk, connection: nil)
    }
}
#endif
