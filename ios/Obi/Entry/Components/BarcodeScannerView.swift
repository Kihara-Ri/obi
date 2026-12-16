// 扫码组件管理相机授权、数字载荷、触感反馈和设备手电筒。
import AVFoundation
import SwiftUI
import UIKit
import VisionKit

/// 识别单枚条码，或将输入交给调用方。
struct BarcodeScannerView: View {
    /// 扫码窗口已经收到结果时暂停交付，保留摄像头高亮。
    var acceptsScans = true
    var providesFeedback = true
    /// 提交带前导零的纯数字字符串。
    let onScan: (String) -> Void
    /// 由宿主决定如何提供手动输入。
    let onManualEntry: () -> Void
    /// 取景可用状态变化时通知宿主。
    var onReadinessChange: (Bool) -> Void = { _ in }

    private enum Availability { case checking, ready, unsupported, denied, unavailable }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var availability: Availability = .checking
    @State private var gate = BarcodeScanGate()
    @State private var started = ContinuousClock.now
    @State private var torchDevice: AVCaptureDevice?
    @State private var showTorchError = false

    var body: some View {
        ZStack {
            Group {
                switch availability {
                case .checking:
                    ProgressView("正在打开相机")
                case .ready:
                    VisionBarcodeScanner(onPayload: deliver, onUnavailable: scannerUnavailable)
                case .unsupported:
                    fallback("这台设备不支持扫码")
                case .denied:
                    fallback("没有相机权限", settings: true)
                case .unavailable:
                    fallback("相机暂不可用")
                }
            }
            .id(availability)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(LedgerMotion.fade, value: availability)
        .task(id: scenePhase) {
            if scenePhase == .active { await checkAvailability() }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { turnTorchOff() } }
        .onChange(of: availability == .ready, initial: true) { _, ready in
            if !ready { turnTorchOff() }
            onReadinessChange(ready)
        }
        .onDisappear(perform: turnTorchOff)
        .toolbar {
            if availability == .ready, let torch = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                                            for: .video, position: .back),
               torch.hasTorch {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(torchDevice == nil ? "打开手电筒" : "关闭手电筒",
                           systemImage: torchDevice == nil ? "flashlight.off.fill" : "flashlight.on.fill") {
                        if torchDevice != nil {
                            turnTorchOff()
                        } else if configureTorch(torch, mode: .on) {
                            torchDevice = torch
                        } else {
                            showTorchError = true
                        }
                    }
                    .labelStyle(.iconOnly)
                }
            }
        }
        .alert("手电筒暂不可用", isPresented: $showTorchError) {
            Button("好", role: .cancel) {}
        }
    }

    private func fallback(_ title: String, settings: Bool = false) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "barcode.viewfinder")
        } actions: {
            if settings {
                Button("去设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("手动输入", action: onManualEntry)
        }
    }

    private func checkAvailability() async {
        guard DataScannerViewController.isSupported else {
            availability = .unsupported
            return
        }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        guard !Task.isCancelled else { return }
        if AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
            availability = .denied
        } else {
            availability = DataScannerViewController.isAvailable ? .ready : .unavailable
        }
    }

    private func scannerUnavailable(_ error: DataScannerViewController.ScanningUnavailable?) {
        if error == .unsupported {
            availability = .unsupported
        } else if AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
            availability = .denied
        } else {
            availability = .unavailable
        }
    }

    private func deliver(_ payload: String?) {
        guard acceptsScans, let code = gate.accept(payload, at: started.duration(to: .now)) else { return }
        if providesFeedback { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        onScan(code)
    }

    private func turnTorchOff() {
        guard let torchDevice else { return }
        if configureTorch(torchDevice, mode: .off) { self.torchDevice = nil }
    }

    private func configureTorch(_ device: AVCaptureDevice, mode: AVCaptureDevice.TorchMode) -> Bool {
        guard device.isTorchModeSupported(mode), mode == .off || device.isTorchAvailable else { return false }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.torchMode = mode
            return true
        } catch {
            return false
        }
    }
}
