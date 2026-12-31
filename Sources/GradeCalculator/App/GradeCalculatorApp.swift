import SwiftUI
import AppKit
import GradeCalculatorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var store: GradeStore?
    var updateChecker: AppUpdateChecker?
    private var wakeObserver: NSObjectProtocol?
    private var wakeCheckTask: Task<Void, Never>?

    private var textUndo: UndoManager? {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(performUndo(_:)) else { return true }
        return textUndo?.canUndo == true || store?.canUndo == true
    }

    @objc func performUndo(_ sender: Any?) {
        if let textUndo, textUndo.canUndo {
            textUndo.undo()
        } else {
            store?.undo()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.wakeCheckTask?.cancel()
                self?.wakeCheckTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    await self?.updateChecker?.checkForUpdates(manual: false)
                }
            }
        }
        Task { @MainActor in
            if let store {
                localizeMainMenu(for: store.language)
            }
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }

    func localizeMainMenu(for language: AppLanguage) {
        guard let mainMenu = NSApp.mainMenu else { return }
        let titleMap: [(vi: String, en: String)] = [
            ("Tệp", "File"),
            ("Sửa", "Edit"),
            ("Xem", "View"),
            ("Lớp học", "Course"),
            ("Cửa sổ", "Window"),
            ("Trợ giúp", "Help")
        ]
        for item in mainMenu.items {
            // AppKit kiểm tra lại trạng thái khi mở menu hoặc dùng phím tắt.
            if let undo = item.submenu?.items.first(where: {
                $0.keyEquivalent == "z" && $0.keyEquivalentModifierMask == .command &&
                ($0.title == "Hoàn tác" || $0.title == "Undo")
            }) {
                undo.target = self
                undo.action = #selector(performUndo(_:))
            }
            for pair in titleMap where item.title == pair.vi || item.title == pair.en {
                let target = language.pick(pair.vi, pair.en)
                item.title = target
                item.submenu?.title = target
                break
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if let updateChecker {
            Task { @MainActor in
                await updateChecker.checkForUpdates(manual: false)
            }
        }
        guard let store else { return }
        Task { @MainActor in
            await store.refreshCloudSyncStatus()
            store.setForegroundSyncActive(true)
            if store.isCloudSyncConfigured {
                _ = await store.syncWithCloudNow(silentIfUnchanged: true)
            }
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        store?.setForegroundSyncActive(false)
    }

    func applicationWillTerminate(_ notification: Notification) {
        wakeCheckTask?.cancel()
        wakeCheckTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        updateChecker?.setPeriodicAutoCheckActive(false)
        store?.setForegroundSyncActive(false)
        store?.save()
    }
}

@main
struct GradeCalculatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = GradeStore()
    @State private var updateChecker = AppUpdateChecker()
    @State private var updateCoordinator = MacUpdateCoordinator()
    @State private var showUpdateSheet = false
    @State private var showNewSemesterSheet = false
    @State private var showNewCourseSheet = false
    @State private var showPresetSettingsSheet = false

    init() {
        let initialLanguage = AppLocalization.loadLanguage()
        UserDefaults.standard.set([initialLanguage.rawValue], forKey: "AppleLanguages")
    }

    var body: some Scene {
        WindowGroup {
            MainSplitView(
                store: store,
                updateChecker: updateChecker,
                updateCoordinator: updateCoordinator,
                showUpdateSheet: $showUpdateSheet,
                showNewSemesterSheet: $showNewSemesterSheet,
                showNewCourseSheet: $showNewCourseSheet,
                showPresetSettingsSheet: $showPresetSettingsSheet
            )
            .frame(minWidth: 860, minHeight: 560)
            .onAppear {
                appDelegate.store = store
                appDelegate.updateChecker = updateChecker
                UserDefaults.standard.set([store.language.rawValue], forKey: "AppleLanguages")
                appDelegate.localizeMainMenu(for: store.language)
                updateChecker.setPeriodicAutoCheckActive(true)
                Task { await updateChecker.checkForUpdates(manual: false, minInterval: 60) }
                Task {
                    await store.refreshCloudSyncStatus()
                    store.setForegroundSyncActive(true)
                    if store.isCloudSyncConfigured {
                        _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                    }
                }
            }
            .onChange(of: updateChecker.includeBetaUpdates) { _, _ in
                updateCoordinator.reconcile(with: updateChecker)
            }
            .onChange(of: updateChecker.state) { _, _ in
                updateCoordinator.reconcile(with: updateChecker)
            }
            .onChange(of: store.language) { _, newLanguage in
                UserDefaults.standard.set([newLanguage.rawValue], forKey: "AppleLanguages")
                appDelegate.localizeMainMenu(for: newLanguage)
            }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(store.L("Kiểm tra cập nhật…", "Check for Updates…")) {
                    showUpdateSheet = true
                    Task { await updateChecker.checkForUpdates(manual: true) }
                }
            }
            CommandGroup(replacing: .newItem) {
                Button(store.L("Lớp học mới", "New Course")) {
                    NotificationCenter.default.post(name: .requestNewCourse, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(store.L("Kỳ học mới", "New Semester")) {
                    showNewSemesterSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button(store.L("Sự kiện / Hạn nộp mới", "New Event / Deadline")) {
                    NotificationCenter.default.post(name: .requestNewEvent, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .undoRedo) {
                Button(store.L("Hoàn tác", "Undo")) {
                    appDelegate.performUndo(nil)
                }
                .keyboardShortcut("z", modifiers: .command)
            }
            CommandGroup(after: .textEditing) {
                Button(store.L("Tìm kiếm môn học", "Search Courses")) {
                    NotificationCenter.default.post(name: .requestSearchCourses, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandMenu(store.L("Lớp học", "Course")) {
                Button(store.L("Chỉnh sửa lớp đang xem", "Edit Current Course")) {
                    NotificationCenter.default.post(name: .requestToggleEditCourse, object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(store.selectedCourseID == nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button(store.L("Cài đặt…", "Settings…")) { showPresetSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

extension Notification.Name {
    static let requestNewCourse = Notification.Name("requestNewCourse")
    static let requestNewEvent = Notification.Name("requestNewEvent")
    static let requestToggleEditCourse = Notification.Name("requestToggleEditCourse")
    static let requestSearchCourses = Notification.Name("requestSearchCourses")
}
