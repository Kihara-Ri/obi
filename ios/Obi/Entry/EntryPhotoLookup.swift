// 协调照片条码与手动输入；识别期间输入过号码时只给选择提示。
import ObiEntry
import SwiftUI

@MainActor @Observable
final class EntryPhotoLookup {
    private var read = Set<UUID>()
    private var generation = 0
    @ObservationIgnored private var work: Task<Void, Never>?
    private(set) var code: String?
    private var isSuggested = false

    func edited() { generation += 1 }

    func start(_ model: RecordEntryModel, isInputEmpty: @escaping () -> Bool, onScan: @escaping (String) -> Void) {
        guard work == nil, model.queryText.isEmpty, !model.busy, model.verification != .pending else { return }
        work = Task { [weak self] in await self?.inspect(model, isInputEmpty: isInputEmpty, onScan: onScan) }
    }

    func cancel() { work?.cancel() }

    private func inspect(_ model: RecordEntryModel, isInputEmpty: () -> Bool, onScan: (String) -> Void) async {
        defer { work = nil }
        while !Task.isCancelled {
            let batch = model.photos.compactMap { photo -> (UUID, Data)? in
                guard !read.contains(photo.id), case .ready(let bytes) = photo.state else { return nil }
                return (photo.id, bytes)
            }
            guard !batch.isEmpty else { return }
            let started = generation
            let match = await EntryPhotoBarcode.read(batch.map(\.1))
            guard !Task.isCancelled else { return }
            read.formUnion(batch.map(\.0))
            let live = Set(model.photos.map(\.id))
            guard batch.allSatisfy({ live.contains($0.0) }) else { continue }
            if let match {
                code = match
                isSuggested = generation != started || !isInputEmpty() || model.busy
                if !isSuggested { onScan(match) }
                return
            }
        }
    }

    @ViewBuilder func row(onPick: @escaping (String) -> Void) -> some View {
        if let code {
            VStack(alignment: .leading) {
                Text("照片条码 · \(code)").contentTransition(.opacity)
                if isSuggested {
                    Button("使用照片条码") {
                        onPick(code)
                        self.code = nil
                    }
                    .buttonStyle(.borderless)
                }
            }
            .obiType(.control)
            .entryTransition()
        }
    }
}
