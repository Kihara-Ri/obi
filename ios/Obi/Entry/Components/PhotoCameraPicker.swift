// 相机系统界面交回原始尺寸 JPEG，取消时不产生照片。
import SwiftUI
import UIKit

struct PhotoCameraPicker: UIViewControllerRepresentable {
    enum Result { case cancelled, failed, captured(Data) }

    let onFinish: (Result) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIViewController {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            // 可用性可能在请求权限与实际呈现之间改变。
            Task { @MainActor in onFinish(.failed) }
            return UIViewController()
        }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIViewController, context: Context) {
        context.coordinator.onFinish = onFinish
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onFinish: (Result) -> Void

        init(onFinish: @escaping (Result) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(.cancelled)
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            let bytes = image?.jpegData(compressionQuality: 0.95)
            onFinish(bytes.map(Result.captured) ?? .failed)
        }
    }
}
