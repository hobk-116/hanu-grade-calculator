import SwiftUI
import GradeCalculatorCore

struct IOSUpdateSettingsForm: View {
    @Bindable var updateChecker: AppUpdateChecker
    var language: AppLanguage = AppLocalization.currentLanguage
    var isEmbedded: Bool = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        if isEmbedded {
            updateSections
        } else {
            Form {
                updateSections
            }
        }
    }

    @ViewBuilder
    private var updateSections: some View {
            Section(language.pick("Phiên bản", "Version")) {
                LabeledContent(language.pick("Phiên bản hiện tại", "Current Version"), value: updateChecker.currentVersion.displayString)
                    .monospacedDigit()
                Toggle(language.pick("Tự động kiểm tra cập nhật", "Automatically check for updates"), isOn: $updateChecker.autoCheckEnabled)
                Toggle(language.pick("Nhận bản thử nghiệm (Beta)", "Include beta updates"), isOn: $updateChecker.includeBetaUpdates)
                if let date = updateChecker.lastCheckedAt {
                    LabeledContent(language.pick("Kiểm tra gần nhất", "Last Checked")) {
                        Text(date.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(language.locale))).monospacedDigit()
                    }
                }
                Button {
                    Task { await updateChecker.checkForUpdates(manual: true) }
                } label: {
                    HStack {
                        Text(language.pick("Kiểm tra cập nhật ngay", "Check for Updates Now"))
                        if case .checking = updateChecker.state { ProgressView() }
                    }
                }
                .disabled(updateChecker.state == .checking)
            }
            if case .updateAvailable(let release) = updateChecker.state {
                Section(language.pick("Bản cập nhật", "Update Available")) {
                    Text(release.title)
                    Text(release.version.displayString).monospacedDigit()
                    if let date = release.publishedAt {
                        Text(date.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(language.locale))).monospacedDigit()
                    }
                    if !release.changelogEntries.isEmpty || !release.notes.isEmpty {
                        changelogContentView(for: release)
                    }
                    if let ipa = release.iosIPA {
                        Text("\(ipa.filename) (\(ByteCountFormatter.string(fromByteCount: ipa.size, countStyle: .file)))")
                            .monospacedDigit()
                    }
                    Button(language.pick("Mở trang Release trên GitHub", "Open GitHub Release Page")) { openURL(release.releasePageURL) }
                        .buttonStyle(.borderedProminent)
                    Button(language.pick("Bỏ qua bản này", "Skip This Version")) { updateChecker.skipVersion(release.version.releaseString) }
                }
            } else {
                if case .failed(let message) = updateChecker.state {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
                if case .upToDate = updateChecker.state {
                    Section { Text(language.pick("Bạn đang dùng phiên bản mới nhất.", "You are using the latest version.")) }
                }
            }
            Section {
                Link(language.pick("Mở trang Releases trên GitHub", "Open GitHub Releases Page"), destination: AppReleaseConfig.releasesPageURL)
            } footer: {
                let deviceName = IOSDeviceCopy.deviceLabel(for: language)
                Text(language.pick(
                    "Trên \(deviceName), tải tệp .ipa từ trang Release rồi ký và cài bằng Feather, ESign, Sideloadly, SideStore, AltStore hoặc Xcode để giữ dữ liệu.",
                    "On \(deviceName), download the .ipa from the Release page and sign/install it with Feather, ESign, Sideloadly, SideStore, AltStore, or Xcode to preserve your data."
                ))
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
                            Text(language.pick("Phiên bản \(entry.version.releaseString)", "Version \(entry.version.releaseString)"))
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
                                Text(publishedAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(language.locale)))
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
                    .font(.subheadline)
                case .paragraph(let text):
                    inlineMarkdownText(text)
                        .font(.subheadline)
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

struct IOSUpdateSheet: View {
    let updateChecker: AppUpdateChecker
    var language: AppLanguage = AppLocalization.currentLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IOSUpdateSettingsForm(updateChecker: updateChecker, language: language)
                .navigationTitle(language.pick("Cập nhật", "Updates"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.pick("Đóng", "Close")) { dismiss() }
                    }
                }
        }
    }
}
