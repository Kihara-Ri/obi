// 从实物照片读取经校验的条码，使用系统 Vision，避免覆盖已经输入的号码。
import Foundation
import ObiEntry
import Vision

enum EntryPhotoBarcode {
    static func read(_ images: [Data]) async -> String? {
        let work = Task.detached(priority: .userInitiated) { () -> String? in
            for jpeg in images {
                if Task.isCancelled { break }
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.ean8, .ean13, .upce, .itf14]
                let handler = VNImageRequestHandler(data: jpeg)
                do {
                    try handler.perform([request])
                    if let code = request.results?.compactMap(\.payloadStringValue).first(where: { barcodeError($0).isEmpty }) {
                        return code
                    }
                } catch {
                    // 这一张无法解码时，仍检查后面已就绪的照片。
                    continue
                }
            }
            return nil
        }
        return await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
    }
}
