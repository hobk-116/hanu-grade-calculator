import SwiftUI
import AppKit
import GradeCalculatorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: GradeStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        _ = store?.reloadFromDiskIfChanged()
        if let store, store.isGistSyncConfigured {
            Task { @MainActor in
                _ = await store.syncWithGistNow()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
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
            .frame(minWidth: 780, minHeight: 520)
            .onAppear {
                appDelegate.store = store
                Task { await updateChecker.checkForUpdates(manual: false) }
                if store.isGistSyncConfigured {
                    Task {
                        _ = await store.syncWithGistNow()
                    }
                }
            }
        }
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Kiểm tra cập nhật…") {
                    showUpdateSheet = true
                    Task { await updateChecker.checkForUpdates(manual: true) }
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Lớp học mới") {
                    NotificationCenter.default.post(name: .requestNewCourse, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Kỳ học mới") {
                    showNewSemesterSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Hoàn tác") {
                    if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
                       let textUndo = textView.undoManager,
                       textUndo.canUndo {
                        textUndo.undo()
                    } else {
                        store.undo()
                    }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!store.canUndo)
            }
            CommandGroup(after: .textEditing) {
                Button("Tìm kiếm môn học") {
                    NotificationCenter.default.post(name: .requestSearchCourses, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandMenu("Lớp học") {
                Button("Chỉnh sửa lớp đang xem") {
                    NotificationCenter.default.post(name: .requestToggleEditCourse, object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(store.selectedCourseID == nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Cài đặt…") { showPresetSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

extension Notification.Name {
    static let requestNewCourse = Notification.Name("requestNewCourse")
    static let requestToggleEditCourse = Notification.Name("requestToggleEditCourse")
    static let requestSearchCourses = Notification.Name("requestSearchCourses")
}
