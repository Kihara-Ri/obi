// 将 VisionKit 控制器挂在 UIKit 的可见周期内，保留识别高亮直到退场。
import SwiftUI
import Vision
import VisionKit

struct VisionBarcodeScanner: UIViewControllerRepresentable {
    let onPayload: (String?) -> Void
    let onUnavailable: (DataScannerViewController.ScanningUnavailable?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> Host {
        let host = Host()
        host.scanner.delegate = context.coordinator
        return host
    }

    func updateUIViewController(_ host: Host, context: Context) {
        context.coordinator.onPayload = onPayload
        context.coordinator.onUnavailable = onUnavailable
        host.onUnavailable = onUnavailable
    }

    static func dismantleUIViewController(_ host: Host, coordinator: Coordinator) {
        host.scanner.delegate = nil
        host.onUnavailable = nil
        host.scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onPayload: ((String?) -> Void)?
        var onUnavailable: ((DataScannerViewController.ScanningUnavailable?) -> Void)?

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            if case let .barcode(barcode) = addedItems.first {
                onPayload?(barcode.payloadStringValue)
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onUnavailable?(error)
        }
    }

    final class Host: UIViewController {
        // Vision 把 UPC-A 纳入 EAN-13，载荷可能带前导零。
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced, recognizesMultipleItems: false, isHighlightingEnabled: true
        )
        var onUnavailable: ((DataScannerViewController.ScanningUnavailable?) -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            addChild(scanner)
            let cameraView = scanner.view!
            view.addSubview(cameraView)
            cameraView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                cameraView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                cameraView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                cameraView.topAnchor.constraint(equalTo: view.topAnchor),
                cameraView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            scanner.didMove(toParent: self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            do {
                try scanner.startScanning()
            } catch {
                onUnavailable?(error as? DataScannerViewController.ScanningUnavailable)
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            scanner.stopScanning()
        }
    }
}
