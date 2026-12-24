// 存相册的状态与权限声明。缺少权限说明时系统会隐藏「存储图像」，直接写相册会闪退。
import Foundation
import Testing
@testable import Obi

@MainActor private func urls(_ count: Int) -> [URL] { (0..<count).map { URL(filePath: "/tmp/\($0).jpg") } }

@Test func appDeclaresWhyItAddsPhotos() {
    let reason = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String
    #expect(reason?.isEmpty == false)
}

@MainActor @Test func savingPhotosReportsHowManyWereWritten() async {
    var written: [URL] = []
    let saver = PhotoSaver { written = $0 }
    await saver.save { urls(3) }
    #expect(written.count == 3)
    #expect(saver.phase == .done(3))
    #expect(saver.phase.notice == "已保存 3 张到相册")
    #expect(PhotoSaver.Phase.done(1).notice == "已保存到相册")
}

@MainActor @Test func failedSavesReturnToIdleAndExplainWhy() async {
    let denied = PhotoSaver { _ in throw PhotoLibrary.Failure.denied }
    await denied.save { urls(1) }
    #expect(denied.denied && denied.error == nil && denied.phase == .idle)

    let failed = PhotoSaver { _ in throw CocoaError(.fileWriteUnknown) }
    await failed.save { urls(1) }
    #expect(!failed.denied && failed.error != nil && failed.phase == .idle)
}

@MainActor @Test func secondTapWhileSavingIsIgnored() async {
    var writes = 0
    let saver = PhotoSaver { _ in writes += 1 }
    await saver.save {
        await saver.save { urls(1) }
        return urls(1)
    }
    #expect(writes == 1)
}
