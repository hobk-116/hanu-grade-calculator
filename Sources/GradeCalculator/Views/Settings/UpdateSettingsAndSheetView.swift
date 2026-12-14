import SwiftUI
import GradeCalculatorCore

struct UpdateSettingsTab: View {
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    @State private var installError: String?

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Phiên bản \(updateChecker.currentVersion.displayString)", systemImage: "app.badge")
                    .font(.headline)
                    .monospacedDigit()
                Toggle("Tự động kiểm tra cập nhật khi mở ứng dụng", isOn: $updateChecker.autoCheckEnabled)
                if let date = updateChecker.lastCheckedAt {
                    Text("Kiểm tra gần nhất: \(date.formatted(date: .numeric, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack {
                    Button("Kiểm tra cập nhật ngay") {
                        Task { await updateChecker.checkForUpdates(manual: true) }
                    }
                    if case .checking = updateChecker.state { ProgressView().controlSize(.small) }
                    if case .upToDate = updateChecker.state {
                        Text("Ứng dụng đã cập nhật.").foregroundStyle(.secondary)
                    }
                }
                if case let .failed(message) = updateChecker.state {
                    Text(message).foregroundStyle(.red)
                }
                if let release = updateChecker.availableRelease {
                    releaseDetails(release)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    private func releaseDetails(_ release: ReleaseUpdateInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Phiên bản mới: \(release.version.displayString)")
                .font(.headline).monospacedDigit()
            if let date = release.publishedAt {
                Text("Phát hành: \(date.formatted(date: .numeric, time: .omitted))")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            if !release.notes.isEmpty {
                ScrollView {
                    Text(release.notes).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .frame(maxHeight: 110)
            }
            if let delta = updateChecker.preferredMacDelta(for: release) {
                Text("Bản vá: \(size(delta.size))" + (release.macFullArchive.map { " | Bản đầy đủ: \(size($0.size))" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else if let full = release.macFullArchive {
                Text("Bản đầy đủ: \(size(full.size))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if case let .ineligible(reason) = updateCoordinator.eligibility {
                Label(reason, systemImage: "info.circle").foregroundStyle(.secondary)
            } else {
                installControls(release)
            }
            HStack {
                Link("Mở trang Release", destination: release.releasePageURL)
                Spacer()
                Button("Bỏ qua bản này") { updateChecker.skipVersion(release.version.shortString) }
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func installControls(_ release: ReleaseUpdateInfo) -> some View {
        switch updateCoordinator.phase {
        case .idle, .failed:
            Button("Tải & Cập nhật ngay") {
                Task {
                    await updateCoordinator.downloadAndPrepare(release: release, preferredDelta: updateChecker.preferredMacDelta(for: release))
                }
            }
            .buttonStyle(.borderedProminent)
            if case let .failed(message) = updateCoordinator.phase {
                Text(message).foregroundStyle(.red)
            }
        case let .downloading(progress, isDelta, downloaded, total):
            Text(isDelta ? "Đang tải bản vá" : "Đang tải bản đầy đủ")
            ProgressView(value: progress)
            Text("\(size(downloaded)) / \(total > 0 ? size(total) : "chưa rõ")")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Button("Hủy") { updateCoordinator.cancelDownload() }
        case let .verifying(isDelta):
            Label(isDelta ? "Đang kiểm tra bản vá" : "Đang kiểm tra bản đầy đủ", systemImage: "checkmark.shield")
            ProgressView()
            Button("Hủy") { updateCoordinator.cancelDownload() }
        case .patchingDelta, .extractingFull:
            Text(updateCoordinator.phase == .patchingDelta ? "Đang áp dụng bản vá" : "Đang giải nén bản đầy đủ")
            ProgressView()
            Button("Hủy") { updateCoordinator.cancelDownload() }
        case let .readyToInstall(_, _, usedDelta, reason):
            if !usedDelta, let reason {
                Text("Đã chuyển sang bản đầy đủ: \(reason)").font(.caption).foregroundStyle(.secondary)
            }
            Button("Khởi động lại để hoàn tất cập nhật") {
                do { try updateCoordinator.installPreparedUpdateAndRelaunch(store: store) }
                catch { installError = error.localizedDescription }
            }.buttonStyle(.borderedProminent)
            if let installError { Text(installError).foregroundStyle(.red) }
        case .installing:
            Text("Đang cài đặt cập nhật…")
        }
    }
}

struct UpdateAvailableSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Cập nhật ứng dụng").font(.headline)
                Spacer()
                Button("Đóng") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .top], 16)
            UpdateSettingsTab(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
        }
        .frame(width: 560, height: 440)
    }
}
