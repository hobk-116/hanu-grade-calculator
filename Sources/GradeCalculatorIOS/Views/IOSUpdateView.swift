import SwiftUI
import GradeCalculatorCore

struct IOSUpdateSettingsForm: View {
    @Bindable var updateChecker: AppUpdateChecker
    var language: AppLanguage = AppLocalization.currentLanguage
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section(language.pick("Phiên bản", "Version")) {
                LabeledContent(language.pick("Phiên bản hiện tại", "Current Version"), value: updateChecker.currentVersion.displayString)
                    .monospacedDigit()
                Toggle(language.pick("Tự động kiểm tra cập nhật", "Automatically check for updates"), isOn: $updateChecker.autoCheckEnabled)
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
                    if !release.notes.isEmpty { Text(release.notes) }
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
                Text(language.pick(
                    "Trên iPhone, tải tệp .ipa từ trang Release rồi ký và cài bằng Feather, ESign, Sideloadly, SideStore, AltStore hoặc Xcode để giữ dữ liệu.",
                    "On iPhone, download the .ipa from the Release page and sign/install it with Feather, ESign, Sideloadly, SideStore, AltStore, or Xcode to preserve your data."
                ))
            }
        }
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
