import SwiftUI
import GradeCalculatorCore

struct IOSUpdateSettingsForm: View {
    @Bindable var updateChecker: AppUpdateChecker
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section("Phiên bản") {
                LabeledContent("Phiên bản hiện tại", value: updateChecker.currentVersion.displayString)
                    .monospacedDigit()
                Toggle("Tự động kiểm tra cập nhật", isOn: $updateChecker.autoCheckEnabled)
                if let date = updateChecker.lastCheckedAt {
                    LabeledContent("Kiểm tra gần nhất") {
                        Text(date, format: .dateTime.day().month().year().hour().minute()).monospacedDigit()
                    }
                }
                Button {
                    Task { await updateChecker.checkForUpdates(manual: true) }
                } label: {
                    HStack {
                        Text("Kiểm tra cập nhật ngay")
                        if case .checking = updateChecker.state { ProgressView() }
                    }
                }
                .disabled(updateChecker.state == .checking)
            }
            if case .updateAvailable(let release) = updateChecker.state {
                Section("Bản cập nhật") {
                    Text(release.title)
                    Text(release.version.displayString).monospacedDigit()
                    if let date = release.publishedAt {
                        Text(date, format: .dateTime.day().month().year()).monospacedDigit()
                    }
                    if !release.notes.isEmpty { Text(release.notes) }
                    if let ipa = release.iosIPA {
                        Text("\(ipa.filename) (\(ByteCountFormatter.string(fromByteCount: ipa.size, countStyle: .file)))")
                            .monospacedDigit()
                    }
                    Button("Mở trang Release trên GitHub") { openURL(release.releasePageURL) }
                        .buttonStyle(.borderedProminent)
                    Button("Bỏ qua bản này") { updateChecker.skipVersion(release.version.shortString) }
                }
            } else {
                if case .failed(let message) = updateChecker.state {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
                if case .upToDate = updateChecker.state {
                    Section { Text("Bạn đang dùng phiên bản mới nhất.") }
                }
            }
            Section {
                Link("Mở trang Releases trên GitHub", destination: AppReleaseConfig.releasesPageURL)
            } footer: {
                Text("Trên iPhone, tải tệp .ipa từ trang Release rồi ký và cài bằng Feather, ESign, Sideloadly, SideStore, AltStore hoặc Xcode để giữ dữ liệu.")
            }
        }
    }
}

struct IOSUpdateSheet: View {
    let updateChecker: AppUpdateChecker
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IOSUpdateSettingsForm(updateChecker: updateChecker)
                .navigationTitle("Cập nhật")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Đóng") { dismiss() }
                    }
                }
        }
    }
}
