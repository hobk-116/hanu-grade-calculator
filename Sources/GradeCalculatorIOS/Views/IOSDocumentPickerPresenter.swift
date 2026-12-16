import UIKit
import UniformTypeIdentifiers
import OSLog
import GradeCalculatorCore

@MainActor
final class IOSDocumentPickerPresenter: NSObject, UIDocumentPickerDelegate {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.local.hanustudentdashboard",
        category: "DocumentPicker"
    )

    private var onPick: ((URL) -> Void)?
    private var onPickMultiple: (([URL]) -> Void)?
    private var onTrace: ((String) -> Void)?
    private var activePicker: UIDocumentPickerViewController?

    func present(
        contentTypes: [UTType],
        asCopy: Bool,
        onTrace: @escaping (String) -> Void,
        onPick: @escaping (URL) -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            let msg = AppLocalization.pick("Không tìm thấy màn hình gốc để mở trình chọn tệp.", "Could not find a root screen to open the file picker.")
            Self.logger.error("PICKER_NO_PRESENTER")
            onTrace(msg)
            return
        }

        self.onPick = onPick
        self.onPickMultiple = nil
        self.onTrace = onTrace

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.modalPresentationStyle = .fullScreen
        picker.delegate = self
        self.activePicker = picker

        let modeLabel = asCopy
            ? AppLocalization.pick("tệp JSON (bản sao)", "JSON file (copy)")
            : AppLocalization.pick("thư mục (tại chỗ)", "folder (in-place)")
        Self.logger.notice("PICKER_PRESENT mode=\(modeLabel, privacy: .public)")
        onTrace(AppLocalization.pick("Đã mở trình chọn \(modeLabel). Đang chờ hệ điều hành trả kết quả…", "Opened \(modeLabel) picker. Waiting for system response…"))

        presenter.present(picker, animated: true)
    }

    func presentMultiple(
        contentTypes: [UTType],
        asCopy: Bool,
        onTrace: @escaping (String) -> Void,
        onPick: @escaping ([URL]) -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            onTrace(AppLocalization.pick("Không tìm thấy màn hình gốc để mở trình chọn tệp.", "Could not find a root screen to open the file picker."))
            return
        }

        self.onPick = nil
        self.onPickMultiple = onPick
        self.onTrace = onTrace

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.modalPresentationStyle = .fullScreen
        picker.delegate = self
        self.activePicker = picker

        presenter.present(picker, animated: true)
    }

    func presentExport(
        fileURL: URL,
        onTrace: @escaping (String) -> Void,
        onComplete: @escaping () -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            onTrace(AppLocalization.pick("Không tìm thấy màn hình gốc để mở trình xuất tệp.", "Could not find a root screen to open the export sheet."))
            return
        }

        self.onPick = { _ in onComplete() }
        self.onTrace = onTrace

        let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
        picker.modalPresentationStyle = .fullScreen
        picker.delegate = self
        self.activePicker = picker

        Self.logger.notice("PICKER_PRESENT_EXPORT")
        onTrace(AppLocalization.pick(
            "Đã mở trình xuất tệp store.json. Hãy chọn nơi lưu.",
            "Opened store.json export sheet. Choose a destination."
        ))
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Self.logger.notice("PICKER_DID_PICK count=\(urls.count)")
        let callback = onPick
        let multiCallback = onPickMultiple
        let trace = onTrace
        onPick = nil
        onPickMultiple = nil
        onTrace = nil
        activePicker = nil

        guard !urls.isEmpty else {
            trace?(AppLocalization.pick("Hệ điều hành trả về danh sách chọn rỗng.", "System returned an empty selection."))
            return
        }
        if let multiCallback {
            trace?(AppLocalization.pick("Đã nhận \(urls.count) tệp.", "Received \(urls.count) files."))
            multiCallback(urls)
            return
        }
        if let pickedURL = urls.first {
            trace?(AppLocalization.pick("Hệ điều hành đã trả kết quả chọn (1 mục). Đang xử lý dữ liệu…", "System returned 1 selected item. Processing…"))
            callback?(pickedURL)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Self.logger.notice("PICKER_CANCELLED")
        onTrace?(AppLocalization.pick("Đã hủy trình chọn tệp (callback hủy hoạt động bình thường).", "File picker was cancelled."))
        onPick = nil
        onPickMultiple = nil
        onTrace = nil
        activePicker = nil
    }

    private static func topViewController() -> UIViewController? {
        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first

        let keyWindow = activeScene?.windows.first(where: \.isKeyWindow)
            ?? activeScene?.windows.first

        guard var top = keyWindow?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
