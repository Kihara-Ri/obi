// 只取上次编辑的新 JPEG，不将旧照片编号套用到新版副本。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct RejectedPhotos: View {
    let operation: PendingOperation
    let model: RecordEntryModel
    @State private var images = [Data]()
    @State private var added = false

    nonisolated static func uploads(_ body: Data) -> [Data] {
        guard let value = try? JSONValue(data: body) else { return [] }
        let prefix = "data:image/jpeg;base64,"
        return (value["photos"]?.arrayValues ?? []).compactMap {
            guard let text = $0.stringValue, text.hasPrefix(prefix) else { return nil }
            return Data(base64Encoded: String(text.dropFirst(prefix.count)))
        }
    }

    var body: some View {
        Group {
            if !images.isEmpty {
                let room = 9 - model.photos.count
                Button(added ? "已追加新照片" : "追加上次的新照片（\(images.count)）") {
                    added = model.appendRecoveredPhotos(images)
                }.disabled(added || room < images.count)
                .contentTransition(.opacity).entryTransition()
                if !added && room < images.count { Text("还需腾出 \(images.count - room) 个照片位").entryTransition() }
            }
        }.task(id: operation.id) {
            let data = operation.body
            images = await Task.detached { Self.uploads(data) }.value
        }.ledgerAnimation(value: images.count).ledgerAnimation(value: added).ledgerAnimation(value: model.photos.count)
    }
}
