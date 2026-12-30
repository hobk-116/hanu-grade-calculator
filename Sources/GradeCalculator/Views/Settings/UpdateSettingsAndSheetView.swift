import SwiftUI
import GradeCalculatorCore

struct UpdateSettingsTab: View {
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    var isEmbedded: Bool = false
    @State private var installError: String?

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        if isEmbedded {
            updateContent
        } else {
            ScrollView {
                updateContent
                    .padding(16)
            }
        }
    }

    private var updateContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(store.L("Phiên bản \(updateChecker.currentVersion.displayString)", "Version \(updateChecker.currentVersion.displayString)"), systemImage: "app.badge")
                .font(.headline)
                .monospacedDigit()
            Toggle(store.L("Tự động kiểm tra cập nhật khi mở ứng dụng", "Automatically check for updates on launch"), isOn: $updateChecker.autoCheckEnabled)
            Toggle(store.L("Nhận bản cập nhật thử nghiệm (Beta)", "Include beta updates"), isOn: Binding(
                get: { updateChecker.includeBetaUpdates },
                set: { enabled in
                    guard enabled != updateChecker.includeBetaUpdates else { return }
                    updateCoordinator.reset()
                    updateChecker.includeBetaUpdates = enabled
                }
            ))
            if let date = updateChecker.lastCheckedAt {
                Text(store.L(
                    "Kiểm tra gần nhất: \(date.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(store.language.locale)))",
                    "Last checked: \(date.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(store.language.locale)))"
                ))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack {
                Button(store.L("Kiểm tra cập nhật ngay", "Check for Updates Now")) {
                    Task { await updateChecker.checkForUpdates(manual: true) }
                }
                if case .checking = updateChecker.state { ProgressView().controlSize(.small) }
                if case .upToDate = updateChecker.state {
                    Text(store.L("Ứng dụng đã cập nhật.", "You're up to date.")).foregroundStyle(.secondary)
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
    }

    private func releaseDetails(_ release: ReleaseUpdateInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.L("Phiên bản mới: \(release.version.displayString)", "New version: \(release.version.displayString)"))
                .font(.headline).monospacedDigit()
            if let date = release.publishedAt {
                Text(store.L(
                    "Phát hành: \(date.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(store.language.locale)))",
                    "Released: \(date.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(store.language.locale)))"
                ))
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            if let delta = updateChecker.preferredMacDelta(for: release) {
                Text(store.L("Bản vá: \(size(delta.size))", "Delta patch: \(size(delta.size))")
                     + (release.macFullArchive.map { store.L(" | Bản đầy đủ: \(size($0.size))", " | Full package: \(size($0.size))") } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else if let full = release.macFullArchive {
                Text(store.L("Bản đầy đủ: \(size(full.size))", "Full package: \(size(full.size))")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if case let .ineligible(reason) = updateCoordinator.eligibility {
                Label(reason, systemImage: "info.circle").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button(store.L("Bỏ qua bản này", "Skip This Version")) {
                        updateChecker.skipVersion(release.version.releaseString)
                    }
                    Spacer(minLength: 8)
                    Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                        .font(.callout)
                }
            } else {
                installControls(release)
            }
            if !release.changelogEntries.isEmpty || !release.notes.isEmpty {
                Divider()
                changelogContentView(for: release)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func installControls(_ release: ReleaseUpdateInfo) -> some View {
        switch updateCoordinator.matches(release: release, checker: updateChecker) ? updateCoordinator.phase : .idle {
        case .idle, .failed:
            HStack(spacing: 8) {
                Button(store.L("Tải & Cập nhật ngay", "Download & Update")) {
                    Task {
                        await updateCoordinator.downloadAndPrepare(
                            release: release,
                            preferredDelta: updateChecker.preferredMacDelta(for: release),
                            checker: updateChecker
                        )
                    }
                }
                .buttonStyle(.borderedProminent)

                Button(store.L("Bỏ qua bản này", "Skip This Version")) {
                    updateChecker.skipVersion(release.version.releaseString)
                }

                Spacer(minLength: 8)

                Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                    .font(.callout)
            }
            if case let .failed(message) = updateCoordinator.phase {
                Text(message).foregroundStyle(.red)
            }
        case let .downloading(progress, isDelta, downloaded, total):
            Text(isDelta ? store.L("Đang tải bản vá", "Downloading delta patch") : store.L("Đang tải bản đầy đủ", "Downloading full package"))
            ProgressView(value: progress)
            Text("\(size(downloaded)) / \(total > 0 ? size(total) : store.L("chưa rõ", "unknown"))")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            HStack(spacing: 8) {
                Button(store.L("Hủy", "Cancel")) { updateCoordinator.cancelDownload() }
                Spacer(minLength: 8)
                Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                    .font(.callout)
            }
        case let .verifying(isDelta):
            Label(isDelta ? store.L("Đang kiểm tra bản vá", "Verifying delta patch") : store.L("Đang kiểm tra bản đầy đủ", "Verifying full package"), systemImage: "checkmark.shield")
            ProgressView()
            HStack(spacing: 8) {
                Button(store.L("Hủy", "Cancel")) { updateCoordinator.cancelDownload() }
                Spacer(minLength: 8)
                Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                    .font(.callout)
            }
        case .patchingDelta, .extractingFull:
            Text(updateCoordinator.phase == .patchingDelta ? store.L("Đang áp dụng bản vá", "Applying delta patch") : store.L("Đang giải nén bản đầy đủ", "Extracting full package"))
            ProgressView()
            HStack(spacing: 8) {
                Button(store.L("Hủy", "Cancel")) { updateCoordinator.cancelDownload() }
                Spacer(minLength: 8)
                Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                    .font(.callout)
            }
        case let .readyToInstall(_, _, usedDelta, reason):
            if !usedDelta, let reason {
                Text(store.L("Đã chuyển sang bản đầy đủ: \(reason)", "Switched to full package: \(reason)")).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(store.L("Khởi động lại để hoàn tất cập nhật", "Restart to Finish Update")) {
                    do { try updateCoordinator.installPreparedUpdateAndRelaunch(store: store, checker: updateChecker) }
                    catch { installError = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
                Spacer(minLength: 8)
                Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                    .font(.callout)
            }
            if let installError { Text(installError).foregroundStyle(.red) }
        case .installing:
            Text(store.L("Đang cài đặt cập nhật…", "Installing update…"))
            Link(store.L("Mở trang Release", "Open Release Page"), destination: release.releasePageURL)
                .font(.callout)
        }
    }

    @ViewBuilder
    private func changelogContentView(for release: ReleaseUpdateInfo) -> some View {
        let entries = release.changelogEntries
        if entries.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Divider()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(store.L("Phiên bản \(entry.version.releaseString)", "Version \(entry.version.releaseString)"))
                                .font(.headline)
                                .monospacedDigit()
                            Text(entry.kind.rawValue)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(kindColor(entry.kind).opacity(0.16))
                                .foregroundStyle(kindColor(entry.kind))
                                .clipShape(Capsule())
                            Spacer()
                            if let publishedAt = entry.publishedAt {
                                Text(publishedAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(store.language.locale)))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !entry.notes.isEmpty {
                            markdownReleaseNotesView(entry.notes)
                        }
                    }
                }
            }
        } else {
            markdownReleaseNotesView(entries.first?.notes ?? release.notes)
        }
    }

    private func kindColor(_ kind: ReleaseKind) -> Color {
        switch kind {
        case .major: return .purple
        case .minor: return .blue
        case .patch: return .secondary
        }
    }

    private func markdownReleaseNotesView(_ markdown: String) -> some View {
        let blocks = ReleaseNotesMarkdownParser.parse(markdown)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .heading(let level, let text):
                    inlineMarkdownText(text)
                        .font(level <= 2 ? .headline : .subheadline.weight(.semibold))
                        .padding(.top, index == 0 ? 0 : 4)
                case .bullet(let text):
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        inlineMarkdownText(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.callout)
                case .paragraph(let text):
                    inlineMarkdownText(text)
                        .font(.callout)
                }
            }
        }
    }

    private func inlineMarkdownText(_ content: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: content,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(content)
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
                Text(store.L("Cập nhật ứng dụng", "Software Update")).font(.headline)
                Spacer()
                Button(store.L("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .top], 16)
            UpdateSettingsTab(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
        }
        .frame(width: 560, height: 440)
    }
}
