import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GradeCalculatorCore

struct MacStudentProfileSettingsView: View {
    @Bindable var store: GradeStore
    var includeLanguageSection: Bool = false
    @State private var fullName: String
    @State private var studentID: String
    @State private var className: String
    @State private var defaultTrackID: String?
    @State private var savedBanner = false

    init(store: GradeStore, includeLanguageSection: Bool = false) {
        self.store = store
        self.includeLanguageSection = includeLanguageSection
        let profile = store.data.studentProfile
        _fullName = State(initialValue: profile.fullName)
        _studentID = State(initialValue: profile.studentID)
        _className = State(initialValue: profile.className)
        _defaultTrackID = State(initialValue: profile.defaultDepartmentTrackID)
    }

    var body: some View {
        Form {
            if includeLanguageSection {
                Section(store.L("Ngôn ngữ giao diện", "Interface Language")) {
                    Picker(selection: $store.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.nativeName).tag(lang)
                        }
                    } label: {
                        Label(store.L("Ngôn ngữ", "Language"), systemImage: "globe")
                    }
                    .pickerStyle(.menu)
                }
            }

            Section(store.L("Thông tin sinh viên", "Student Information")) {
                TextField(store.L("Họ và tên", "Full Name"), text: $fullName)
                TextField(store.L("Mã sinh viên", "Student ID"), text: $studentID)
                TextField(store.L("Lớp hành chính", "Class"), text: $className)
            }

            Section(store.L("Hệ thời gian biểu mặc định", "Default Shift Track")) {
                Picker(store.L("Khoa / Hệ ca học", "Department Track"), selection: $defaultTrackID) {
                    Text(store.L("Chưa chọn", "Not Set")).tag(Optional<String>.none)
                    ForEach(store.data.shiftSchedules) { track in
                        Text(track.name).tag(Optional(track.id))
                    }
                }
            }

            Section {
                HStack {
                    if savedBanner {
                        Label(store.L("Đã lưu hồ sơ.", "Profile saved."), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button(store.L("Lưu hồ sơ", "Save Profile")) {
                        store.updateStudentProfile(StudentProfile(
                            fullName: fullName,
                            studentID: studentID,
                            className: className,
                            defaultDepartmentTrackID: defaultTrackID,
                            updatedAt: Date()
                        ))
                        savedBanner = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct MacShiftScheduleSettingsView: View {
    @Bindable var store: GradeStore
    @State private var draftTracks: [DepartmentShiftTrack]
    @State private var selectedTrackID: String
    @State private var savedBanner = false

    init(store: GradeStore) {
        self.store = store
        let tracks = store.data.shiftSchedules
        _draftTracks = State(initialValue: tracks)
        _selectedTrackID = State(initialValue: tracks.first?.id ?? DepartmentShiftTrack.fit25ID)
    }

    private var selectedTrackIndex: Int? {
        draftTracks.firstIndex(where: { $0.id == selectedTrackID })
    }

    var body: some View {
        Form {
            Section(store.L("Chọn hệ đào tạo", "Department Track")) {
                Picker(store.L("Hệ ca học", "Track"), selection: $selectedTrackID) {
                    ForEach(draftTracks) { track in
                        Text(track.name).tag(track.id)
                    }
                }
                .pickerStyle(.menu)
            }

            if let trackIdx = selectedTrackIndex {
                Section(store.L("Khung giờ Ca 1 đến Ca 7 (hỗ trợ cả ca ghép như Ca 4-5)", "Shifts 1 to 7 (Combo shifts like Ca 4-5 resolved automatically)")) {
                    ForEach(1...7, id: \.self) { shiftNum in
                        shiftRow(trackIndex: trackIdx, shiftNumber: shiftNum)
                    }
                }
            }

            Section {
                HStack {
                    Button(store.L("Khôi phục bảng HANU gốc", "Reset HANU Defaults")) {
                        draftTracks = DepartmentShiftTrack.defaultTracks
                        store.resetShiftSchedules()
                        savedBanner = true
                    }

                    Spacer()

                    if savedBanner {
                        Label(store.L("Đã lưu", "Saved"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }

                    Button(store.L("Lưu bảng ca học", "Save Shift Schedule")) {
                        store.updateShiftSchedules(draftTracks)
                        savedBanner = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func shiftRow(trackIndex: Int, shiftNumber: Int) -> some View {
        let existingSlot = draftTracks[trackIndex].slots.first(where: { $0.shiftNumber == shiftNumber })
        HStack(spacing: DesignTokens.spaceSM) {
            Toggle("Ca \(shiftNumber)", isOn: Binding(
                get: { existingSlot != nil },
                set: { enabled in
                    if enabled {
                        let fallback = ShiftSlotTime(shiftNumber: shiftNumber, startHour: 7, startMinute: 0, endHour: 9, endMinute: 0)
                        draftTracks[trackIndex].slots.append(fallback)
                        draftTracks[trackIndex].slots.sort { $0.shiftNumber < $1.shiftNumber }
                    } else {
                        draftTracks[trackIndex].slots.removeAll { $0.shiftNumber == shiftNumber }
                    }
                    savedBanner = false
                }
            ))
            .toggleStyle(.checkbox)
            .frame(width: 72, alignment: .leading)

            if let slotIdx = draftTracks[trackIndex].slots.firstIndex(where: { $0.shiftNumber == shiftNumber }) {
                MacModernTimePicker(
                    selection: timeBinding(trackIndex: trackIndex, slotIndex: slotIdx, isStart: true),
                    language: store.language,
                    accessibilityContext: store.L("Ca \(shiftNumber) bắt đầu", "Shift \(shiftNumber) start")
                )

                Text("–")
                    .foregroundStyle(.secondary)

                MacModernTimePicker(
                    selection: timeBinding(trackIndex: trackIndex, slotIndex: slotIdx, isStart: false),
                    language: store.language,
                    accessibilityContext: store.L("Ca \(shiftNumber) kết thúc", "Shift \(shiftNumber) end")
                )

                Spacer()

                Text(draftTracks[trackIndex].slots[slotIdx].formattedRange)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text(store.L("Không có ca này", "Not offered"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
            }
        }
    }

    private func timeBinding(trackIndex: Int, slotIndex: Int, isStart: Bool) -> Binding<Date> {
        Binding(
            get: {
                let slot = draftTracks[trackIndex].slots[slotIndex]
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = isStart ? slot.startHour : slot.endHour
                comps.minute = isStart ? slot.startMinute : slot.endMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                if isStart {
                    draftTracks[trackIndex].slots[slotIndex].startHour = comps.hour ?? 7
                    draftTracks[trackIndex].slots[slotIndex].startMinute = comps.minute ?? 0
                } else {
                    draftTracks[trackIndex].slots[slotIndex].endHour = comps.hour ?? 9
                    draftTracks[trackIndex].slots[slotIndex].endMinute = comps.minute ?? 0
                }
                savedBanner = false
            }
        )
    }
}

struct MacNotionImportSettingsView: View {
    @Bindable var store: GradeStore
    @State private var preview: NotionImportPreview?
    @State private var errorMessage: String?
    @State private var resultMessage: String?

    var body: some View {
        Form {
            Section(store.L("Nhập dữ liệu từ Notion (CSV / JSON)", "Import from Notion (CSV / JSON)")) {
                Text(store.L(
                    "Chọn thư mục xuất từ Notion hoặc chọn trực tiếp tệp CSV/JSON của Main Database và Nhật ký điểm danh & deadlines. Dữ liệu trùng lặp và bản ghi tạm sẽ được tự động bỏ qua.",
                    "Select a Notion export folder or CSV/JSON files for Main Database and Attendance/Deadlines. Duplicate events and temp trash rows are skipped automatically."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)

                Button {
                    pickNotionFiles()
                } label: {
                    Label(store.L("Chọn tệp hoặc thư mục Notion…", "Choose Notion Files or Folder…"), systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            if let resultMessage {
                Section {
                    Label(resultMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            if let preview {
                Section(store.L("Xem trước trước khi nhập", "Import Preview")) {
                    LabeledContent(store.L("Học kỳ mới", "New Semesters"), value: "\(preview.newSemesterCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Môn học mới", "New Courses"), value: "\(preview.newCourseCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Môn học bổ sung thông tin", "Courses Enriched"), value: "\(preview.updatedCourseCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Sự kiện / Buổi điểm danh mới", "New Events / Sessions"), value: "\(preview.newEventCount)")
                        .monospacedDigit()
                    if preview.skippedDuplicateEventCount > 0 {
                        LabeledContent(store.L("Bỏ qua sự kiện trùng", "Duplicate Events Skipped"), value: "\(preview.skippedDuplicateEventCount)")
                            .monospacedDigit()
                    }
                    if preview.skippedTempRecords > 0 {
                        LabeledContent(store.L("Bỏ qua bản ghi tạm", "Temp Records Skipped"), value: "\(preview.skippedTempRecords)")
                            .monospacedDigit()
                    }

                    ForEach(preview.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button(store.L("Hủy xem trước", "Clear Preview")) {
                            self.preview = nil
                        }
                        Spacer()
                        Button(store.L("Xác nhận nhập vào ứng dụng", "Confirm & Import")) {
                            let res = store.applyNotionImport(preview)
                            resultMessage = store.L(
                                "Đã nhập thành công: \(res.createdSemesters) kỳ, \(res.createdCourses) môn mới, \(res.updatedCourses) môn cập nhật, \(res.createdEvents) sự kiện.",
                                "Imported successfully: \(res.createdSemesters) semesters, \(res.createdCourses) new courses, \(res.updatedCourses) updated courses, \(res.createdEvents) events."
                            )
                            self.preview = nil
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pickNotionFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.commaSeparatedText, .json, .folder]
        panel.prompt = store.L("Phân tích", "Inspect")

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        errorMessage = nil
        resultMessage = nil
        do {
            preview = try store.previewNotionImport(from: panel.urls)
        } catch {
            preview = nil
            errorMessage = error.localizedDescription
        }
    }
}
