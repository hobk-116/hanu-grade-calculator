@preconcurrency import AVFoundation
import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSQRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let store: GradeStore
    let onScan: (String) -> Void

    @State private var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var isTorchOn = false
    @State private var manualCode = ""
    @State private var torchError: String?
    @State private var scannerError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.spaceM) {
                cameraSection

                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    Text(store.L(
                        "Hoặc dán mã liên kết nhanh",
                        "Or paste a quick-link code"
                    ))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: DesignTokens.spaceS) {
                        TextField("hanugrade://link?...", text: $manualCode)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button(store.L("Kết nối", "Connect")) {
                            let code = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !code.isEmpty else { return }
                            onScan(code)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(manualCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal, DesignTokens.spaceM)
                .padding(.bottom, DesignTokens.spaceM)
            }
            .navigationTitle(store.L("Quét mã QR liên kết", "Scan Quick-Link QR"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.L("Đóng", "Close")) { dismiss() }
                }
                if authorizationStatus == .authorized && AVCaptureDevice.default(for: .video)?.hasTorch == true {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isTorchOn.toggle()
                        } label: {
                            Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        }
                        .accessibilityLabel(store.L("Đèn pin", "Flashlight"))
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
                    if authorizationStatus != .authorized {
                        isTorchOn = false
                    }
                }
            }
            .task {
                if authorizationStatus == .notDetermined {
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    authorizationStatus = granted ? .authorized : .denied
                }
            }
        }
    }

    @ViewBuilder
    private var cameraSection: some View {
        switch authorizationStatus {
        case .authorized:
            ZStack(alignment: .bottom) {
                QRCameraPreview(isTorchOn: $isTorchOn, torchError: $torchError) { code in
                    onScan(code)
                    dismiss()
                } onError: { errorText in
                    scannerError = errorText
                }
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))

                if let scannerError = scannerError ?? torchError {
                    Text(scannerError)
                        .font(.caption)
                        .padding(DesignTokens.spaceS)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusS))
                        .padding(DesignTokens.spaceSM)
                } else {
                    Text(store.L(
                        "Hướng camera vào mã QR trên thiết bị đã đăng nhập",
                        "Point the camera at the QR code on your signed-in device"
                    ))
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, DesignTokens.spaceSM)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .padding(DesignTokens.spaceSM)
                }
            }
            .padding(.horizontal, DesignTokens.spaceM)
            .padding(.top, DesignTokens.spaceS)

        case .denied, .restricted:
            ContentUnavailableView {
                Label(
                    store.L("Chưa có quyền truy cập Camera", "Camera Access Denied"),
                    systemImage: "camera.fill"
                )
            } description: {
                Text(store.L(
                    "Hãy cấp quyền Camera trong Cài đặt để quét mã QR, hoặc dán mã liên kết ở bên dưới.",
                    "Allow Camera access in Settings to scan a QR code, or paste the quick-link code below."
                ))
            } actions: {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Link(store.L("Mở Cài đặt", "Open Settings"), destination: settingsURL)
                        .buttonStyle(.borderedProminent)
                }
            }

        default:
            ProgressView(store.L("Đang kiểm tra quyền Camera…", "Checking Camera permission…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct QRCameraPreview: UIViewControllerRepresentable {
    @Binding var isTorchOn: Bool
    @Binding var torchError: String?
    let onDetected: @MainActor (String) -> Void
    let onError: @MainActor (String) -> Void

    func makeUIViewController(context: Context) -> QRCameraViewController {
        let controller = QRCameraViewController()
        controller.onDetected = onDetected
        controller.onError = onError
        controller.onTorchResult = { actual, error in
            isTorchOn = actual
            torchError = error
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: QRCameraViewController, context: Context) {
        uiViewController.setTorch(enabled: isTorchOn)
    }
}

private final class QRScannerSessionController: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.local.gradecalculator.qrscanner")
    private var isConfigured = false
    private var didFinish = false
    private let onDetected: @MainActor (String) -> Void
    private let onError: @MainActor (String) -> Void

    init(
        onDetected: @escaping @MainActor (String) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) {
        self.onDetected = onDetected
        self.onError = onError
        super.init()
    }

    func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self, !self.isConfigured else { return }
            guard let device = AVCaptureDevice.default(for: .video) else {
                let msg = AppLocalization.pick(
                    "Thiết bị này không có camera khả dụng.",
                    "No camera available on this device."
                )
                Task { @MainActor [onError = self.onError] in
                    onError(msg)
                }
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: self.sessionQueue)
                    if output.availableMetadataObjectTypes.contains(.qr) {
                        output.metadataObjectTypes = [.qr]
                    }
                }
                self.isConfigured = true
                self.session.startRunning()
            } catch {
                let msg = error.localizedDescription
                Task { @MainActor [onError = self.onError] in
                    onError(msg)
                }
            }
        }
    }

    func startIfConfigured() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func setTorch(enabled: Bool, completion: @escaping @MainActor @Sendable (Bool, String?) -> Void = { _, _ in }) {
        sessionQueue.async {
            guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else {
                Task { @MainActor in completion(false, nil) }
                return
            }
            let mode: AVCaptureDevice.TorchMode = enabled ? .on : .off
            var errorMessage: String?
            if device.torchMode != mode {
                if device.isTorchModeSupported(mode) {
                    do {
                        try device.lockForConfiguration()
                        defer { device.unlockForConfiguration() }
                        device.torchMode = mode
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                } else {
                    errorMessage = AppLocalization.pick("Không thể đổi trạng thái đèn pin.", "Cannot change the flashlight state.")
                }
            }
            let actual = device.torchMode == .on
            let message = errorMessage
            Task { @MainActor in completion(actual, message) }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didFinish,
              let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let stringValue = readable.stringValue,
              !stringValue.isEmpty else {
            return
        }
        didFinish = true
        session.stopRunning()
        Task { @MainActor [onDetected = self.onDetected] in
            onDetected(stringValue)
        }
    }
}

private final class QRCameraViewController: UIViewController {
    var onDetected: (@MainActor (String) -> Void)?
    var onError: (@MainActor (String) -> Void)?

    var onTorchResult: (@MainActor (Bool, String?) -> Void)?
    private var torchRequests = TorchRequestTracker()
    private var scannerController: QRScannerSessionController?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let controller = QRScannerSessionController(
            onDetected: { [weak self] code in
                self?.onDetected?(code)
            },
            onError: { [weak self] message in
                self?.onError?(message)
            }
        )
        scannerController = controller

        let layer = AVCaptureVideoPreviewLayer(session: controller.session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        controller.configureAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        scannerController?.startIfConfigured()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        torchRequests.invalidate()
        scannerController?.setTorch(enabled: false)
        scannerController?.stop()
    }

    func setTorch(enabled: Bool) {
        loadViewIfNeeded()
        guard let scannerController, let request = torchRequests.begin(enabled: enabled) else { return }
        scannerController.setTorch(enabled: enabled) { [weak self] actual, error in
            guard let self, self.torchRequests.complete(request, actual: actual) else { return }
            self.onTorchResult?(actual, error)
        }
    }
}
