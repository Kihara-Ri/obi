// 移植 web/src/forms/PhotoSlots.tsx 与 core/photos.ts 的占位、上限及后台压缩队列。
import Foundation
import ObiCore

extension RecordEntryModel {
    /// 加入待压缩照片，一次最多填满九个槽位。
    public func addPhotos(_ inputs: [Data]) {
        let room = max(9 - photos.count, 0)
        notice = inputs.count > room ? "一次最多再加 \(room) 张" : ""
        for input in inputs.prefix(room) {
            let photo = EntryPhoto(state: .processing)
            photos.append(photo)
            photoJobs.append((photo.id, input))
        }
        startPhotoJobs()
    }

    /// 移除照片槽，处理中的迟到结果会被丢弃。
    public func removePhoto(_ id: UUID) {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
        let kept = photos.indices.filter { $0 != index }
        draft.packaging = remapPackagingPhotos(draft.packaging, entries: kept)
        photos.remove(at: index)
        photoJobs.removeAll { $0.0 == id }
        failedPhotoInputs[id] = nil
    }

    /// 将照片移动到最终的零基索引。
    public func movePhoto(_ id: UUID, to index: Int) {
        guard photos.indices.contains(index), let old = photos.firstIndex(where: { $0.id == id }), old != index else { return }
        var order = Array(photos.indices)
        order.insert(order.remove(at: old), at: index)
        let photo = photos.remove(at: old)
        photos.insert(photo, at: index)
        draft.packaging = remapPackagingPhotos(draft.packaging, entries: order)
    }

    /// 清除照片数量提示。
    public func clearNotice() { notice = "" }

    /// 重新处理失败照片，保留槽位身份和顺序。
    public func retryFailedPhotos() {
        for index in photos.indices {
            let id = photos[index].id
            guard let input = failedPhotoInputs.removeValue(forKey: id) else { continue }
            photos[index].state = .processing
            photoJobs.append((id, input))
        }
        startPhotoJobs()
    }

    /// 设置包装照片角色，对应照片移除或换位时会自动更新。
    public func setPackagingPhoto(role: String, photoID: UUID?) {
        guard PACKAGING_PHOTO_ROLES.contains(where: { $0.value == role }) else { return }
        let spec = draft.packaging ?? .emptyObject
        var bindings = (spec["photos"]?.objectMembers ?? []).filter { $0.key != role }
        if let photoID, let index = photos.firstIndex(where: { $0.id == photoID }) {
            bindings.append(JSONMember(role, .number(String(index))))
        }
        var updated = spec.with("photos", .object(bindings))
        if let regions = spec["photoRegions"]?.objectMembers {
            updated = updated.with("photoRegions", .object(regions.filter { $0.key != role }))
        }
        draft.packaging = updated
    }

    private func startPhotoJobs() {
        while activePhotoJobs < 3 && !photoJobs.isEmpty {
            let (id, data) = photoJobs.removeFirst()
            activePhotoJobs += 1
            Task.detached { [weak self] in
                let state: EntryPhoto.State
                do { state = .ready(try PhotoEncoder.encode(data)) }
                catch { state = .failed(error.localizedDescription) }
                await self?.finishPhoto(id, state: state, input: data)
            }
        }
    }

    private func finishPhoto(_ id: UUID, state: EntryPhoto.State, input: Data) {
        activePhotoJobs -= 1
        if let index = photos.firstIndex(where: { $0.id == id }) {
            if case .failed = state { failedPhotoInputs[id] = input }
            photos[index].state = state
        }
        startPhotoJobs()
    }
}
