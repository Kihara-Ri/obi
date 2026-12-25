// 后台任务标识必须与当前签名包一致，冲突照片不复用旧序号及服务端引用。
import BackgroundTasks
import Foundation
@testable import Obi
import Testing

@MainActor @Test func backgroundUploadRegistrationMatchesBundle() {
    let ids = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
    let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
    #expect(ids?.contains(BackgroundUploads.identifier) == true)
    #expect(ids?.contains((Bundle.main.bundleIdentifier ?? "") + ".upload.*") == true)
    #expect(modes?.contains("processing") == true)
}

@MainActor @Test func systemAcceptsUploadProgressIdentifiersAfterLaunch() {
    let identifier = (Bundle.main.bundleIdentifier ?? "") + ".upload." + UUID().uuidString
    #expect(BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { _ in })
}

@Test func recoverOnlyLocallyAddedPhotoBytes() {
    let body = Data(#"{"photos":[1,"data:image/jpeg;base64,AQ==",0,{"upload":"temp"},"data:image/jpeg;base64,Ag=="]}"#.utf8)
    #expect(RejectedPhotos.uploads(body) == [Data([1]), Data([2])])
    #expect(RejectedPhotos.uploads(Data()).isEmpty)
}
