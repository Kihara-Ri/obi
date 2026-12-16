// 恢复时不重启网络查版，不跨模块套用买入资料。
import Foundation
@testable import ObiEntry
import Testing

@MainActor @Test func restoreRecordInputAndPhotoOrder() throws {
    let catalog = CatalogService(clientProvider: { nil })
    let modules = EntryModules(acquisition: true, circulation: true)
    let input = RecordEntryModel(catalog: catalog, modules: modules)
    input.setTitle("未完成")
    input.setPrice("15")
    let photos = [Data([1]), Data([2])]
    #expect(input.appendRecoveredPhotos(photos))
    let saved = try JSONDecoder().decode(EntryCheckpoint.self, from: JSONEncoder().encode(EntryCheckpoint(input)))
    let restored = RecordEntryModel(catalog: catalog, modules: modules)
    #expect(restored.restoreCheckpoint(saved))
    #expect(restored.photos == input.photos)
    #expect(restored.draft == input.draft)
    #expect(!restored.appendRecoveredPhotos(Array(repeating: Data([1]), count: 8)))
    let changed = RecordEntryModel(catalog: catalog, modules: .init(acquisition: false, circulation: false))
    #expect(!changed.restoreCheckpoint(saved))
}
