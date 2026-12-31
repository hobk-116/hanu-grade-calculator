import SwiftUI
import UIKit
import GradeCalculatorCore
import GradeCalculatorSymbols

enum IOSRoute: Hashable {
    case semesterOverview(UUID)
    case courseDetail(UUID)
}

enum IOSRootDestination: Hashable, Sendable {
    case dashboard
    case schedule
    case semesters
    case settings
}

@MainActor
final class IOSAppCommandBridge {
    var selectDestination: ((IOSRootDestination) -> Void)?
    var triggerNewAction: (() -> Void)?
    var triggerJumpToToday: (() -> Void)?
    var triggerFocusSearch: (() -> Void)?
    var canJumpToToday: (() -> Bool)?
    var canFocusSearch: (() -> Bool)?
}

@MainActor
enum IOSDeviceCopy {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    static func thisDevice(for language: AppLanguage) -> String {
        language.pick("thiết bị này", "this device")
    }

    static func deviceLabel(for language: AppLanguage) -> String {
        isPad ? "iPad" : "iPhone"
    }
}

@MainActor
private func activeIOSFirstResponder() -> UIResponder? {
    let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
    guard let keyWindow = windows.first(where: \.isKeyWindow) ?? windows.first else {
        return nil
    }
    return findFirstResponder(in: keyWindow)
}

@MainActor
private func findFirstResponder(in view: UIView) -> UIResponder? {
    if view.isFirstResponder {
        return view
    }
    for subview in view.subviews {
        if let found = findFirstResponder(in: subview) {
            return found
        }
    }
    return nil
}

@MainActor
func canPerformSmartIOSUndo(store: GradeStore) -> Bool {
    if let responder = activeIOSFirstResponder(), responder.undoManager?.canUndo == true {
        return true
    }
    return store.canUndo
}

@MainActor
func performSmartIOSUndo(store: GradeStore) {
    if let responder = activeIOSFirstResponder(),
       let textUndo = responder.undoManager,
       textUndo.canUndo {
        textUndo.undo()
    } else if store.canUndo {
        store.undo()
    }
}

extension View {
    @ViewBuilder
    func iosHoverHighlight(cornerRadius: CGFloat = DesignTokens.radiusL) -> some View {
        self
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .hoverEffect(.highlight)
    }

    func iosReadableFrame(maxWidth: CGFloat, alignment: Alignment = .topLeading) -> some View {
        self
            .frame(maxWidth: maxWidth, alignment: alignment)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

@main
struct GradeCalculatorIOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = GradeStore()
    @State private var updateChecker = AppUpdateChecker()
    @State private var commandBridge = IOSAppCommandBridge()

    var body: some Scene {
        WindowGroup {
            IOSRootTabView(store: store, updateChecker: updateChecker, commandBridge: commandBridge)
                .onChange(of: scenePhase) { _, newPhase in
                    let isActive = newPhase == .active
                    store.setForegroundSyncActive(isActive)
                    updateChecker.setPeriodicAutoCheckActive(isActive)
                    if isActive {
                        Task { await updateChecker.checkForUpdates(manual: false) }
                        Task {
                            if store.isCloudSyncConfigured {
                                _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                            }
                        }
                    } else if newPhase == .background {
                        _ = store.save()
                    }
                }
                .onAppear {
                    AppSymbols.register()
                    updateChecker.setPeriodicAutoCheckActive(scenePhase == .active)
                    Task { await updateChecker.checkForUpdates(manual: false, minInterval: 60) }
                    Task {
                        await store.refreshCloudSyncStatus()
                        store.setForegroundSyncActive(scenePhase == .active)
                        if store.isCloudSyncConfigured {
                            _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                        }
                    }
                }
        }
        .commands {
            CommandMenu(store.L("Điều hướng", "Navigation")) {
                Button(store.L("Tổng quan", "Dashboard")) {
                    commandBridge.selectDestination?(.dashboard)
                }
                .keyboardShortcut("1", modifiers: .command)

                Button(store.L("Lịch biểu", "Schedule")) {
                    commandBridge.selectDestination?(.schedule)
                }
                .keyboardShortcut("2", modifiers: .command)

                Button(store.L("Học kỳ", "Semesters")) {
                    commandBridge.selectDestination?(.semesters)
                }
                .keyboardShortcut("3", modifiers: .command)

                Button(store.L("Cài đặt", "Settings")) {
                    commandBridge.selectDestination?(.settings)
                }
                .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button(store.L("Tạo mới", "New Item")) {
                    commandBridge.triggerNewAction?()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(store.L("Hôm nay", "Today")) {
                    commandBridge.triggerJumpToToday?()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!(commandBridge.canJumpToToday?() ?? false))

                Button(store.L("Tìm kiếm", "Search")) {
                    commandBridge.triggerFocusSearch?()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!(commandBridge.canFocusSearch?() ?? false))
            }

            CommandGroup(replacing: .undoRedo) {
                Button(store.L("Hoàn tác", "Undo")) {
                    performSmartIOSUndo(store: store)
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!canPerformSmartIOSUndo(store: store))
            }
        }
    }
}
