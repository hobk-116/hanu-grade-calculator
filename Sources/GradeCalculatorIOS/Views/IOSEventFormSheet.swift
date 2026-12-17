import SwiftUI
import GradeCalculatorCore

struct IOSEventFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore

    let fixedCourseID: UUID?
    let editingEvent: AcademicEvent?
    let initialKind: AcademicEventKind
    let initialDate: Date

    @State private var selectedCourseID: UUID?
    @State private var kind: AcademicEventKind
    @State private var title: String
    @State private var startDate: Date
    @State private var hasEndDate: Bool
    @State private var endDate: Date
    @State private var shiftOverride: String
    @State private var roomOverride: String
    @State private var attendanceStatus: AttendanceStatus
    @State private var exemptFromAttendancePenalty: Bool
    @State private var submissionStatus: SubmissionStatus
    @State private var submissionPlatform: SubmissionPlatform?
    @State private var examStatus: ExamStatus
    @State private var externalLink: String
    @State private var notes: String
    @State private var checklist: [EventChecklistItem]
    @State private var newChecklistTitle = ""

    private var allCourses: [(semester: Semester, course: Course)] {
        store.data.semesters.flatMap { sem in
            sem.courses.map { (sem, $0) }
        }
    }

    init(
        store: GradeStore,
        fixedCourseID: UUID? = nil,
        editingEvent: AcademicEvent? = nil,
        initialKind: AcademicEventKind = .deadline,
        initialDate: Date = .now
    ) {
        self.store = store
        self.fixedCourseID = fixedCourseID
        self.editingEvent = editingEvent
        self.initialKind = initialKind
        self.initialDate = initialDate

        let fallbackCourseID = fixedCourseID
            ?? store.currentSemester()?.courses.first?.id
            ?? store.data.semesters.first?.courses.first?.id
        _selectedCourseID = State(initialValue: fallbackCourseID)
        _kind = State(initialValue: editingEvent?.kind ?? initialKind)
        _title = State(initialValue: editingEvent?.title ?? "")
        let start = editingEvent?.startDate ?? initialDate
        _startDate = State(initialValue: start)
        _hasEndDate = State(initialValue: editingEvent?.endDate != nil)
        _endDate = State(initialValue: editingEvent?.endDate ?? start.addingTimeInterval(7200))
        _shiftOverride = State(initialValue: editingEvent?.shiftOverride ?? "")
        _roomOverride = State(initialValue: editingEvent?.roomOverride ?? "")
        _attendanceStatus = State(initialValue: editingEvent?.attendanceStatus ?? .unmarked)
        _exemptFromAttendancePenalty = State(initialValue: editingEvent?.exemptFromAttendancePenalty ?? false)
        _submissionStatus = State(initialValue: editingEvent?.submissionStatus ?? .pending)
        _submissionPlatform = State(initialValue: editingEvent?.submissionPlatform)
        _examStatus = State(initialValue: editingEvent?.examStatus ?? .upcoming)
        _externalLink = State(initialValue: editingEvent?.externalLink ?? "")
        _notes = State(initialValue: editingEvent?.notes ?? "")
        _checklist = State(initialValue: editingEvent?.checklist ?? [])
    }

    private var canSave: Bool {
        selectedCourseID != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if fixedCourseID == nil {
                    Section(store.L("Môn học", "Course")) {
                        Picker(store.L("Thuộc môn", "Course"), selection: $selectedCourseID) {
                            ForEach(allCourses, id: \.course.id) { item in
                                Text("\(item.course.name) (\(item.semester.name))")
                                    .tag(Optional(item.course.id))
                            }
                        }
                    }
                }

                Section(store.L("Thông tin chính", "Details")) {
                    Picker(store.L("Loại", "Type"), selection: $kind) {
                        ForEach(AcademicEventKind.allCases) { item in
                            Text(item.localizedTitle(for: store.language)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(store.L("Tiêu đề", "Title"), text: $title)

                    DatePicker(
                        kind == .deadline ? store.L("Hạn nộp", "Due") : store.L("Bắt đầu", "Starts"),
                        selection: $startDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    if kind != .deadline {
                        Toggle(store.L("Có giờ kết thúc", "Has End Time"), isOn: $hasEndDate)
                        if hasEndDate {
                            DatePicker(
                                store.L("Kết thúc", "Ends"),
                                selection: $endDate,
                                in: startDate...,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                        }
                    }
                }

                Section(store.L("Trạng thái", "Status")) {
                    switch kind {
                    case .lecture, .tutorial:
                        Picker(store.L("Điểm danh", "Attendance"), selection: $attendanceStatus) {
                            ForEach(AttendanceStatus.allCases) { item in
                                Text(item.localizedTitle(for: store.language)).tag(item)
                            }
                        }
                        if attendanceStatus == .excusedAbsent || attendanceStatus == .unexcusedAbsent {
                            Toggle(
                                store.L("Không trừ chuyên cần buổi này", "Do not deduct attendance for this session"),
                                isOn: $exemptFromAttendancePenalty
                            )
                        }
                    case .deadline:
                        Picker(store.L("Trạng thái nộp", "Submission"), selection: $submissionStatus) {
                            ForEach(SubmissionStatus.allCases) { item in
                                Text(item.localizedTitle(for: store.language)).tag(item)
                            }
                        }
                        Picker(store.L("Nộp trên", "Platform"), selection: $submissionPlatform) {
                            Text(store.L("Không chọn", "None")).tag(Optional<SubmissionPlatform>.none)
                            ForEach(SubmissionPlatform.allCases) { platform in
                                Text(platform.localizedTitle(for: store.language)).tag(Optional(platform))
                            }
                        }
                    case .exam:
                        Picker(store.L("Trạng thái thi", "Exam Status"), selection: $examStatus) {
                            ForEach(ExamStatus.allCases) { item in
                                Text(item.localizedTitle(for: store.language)).tag(item)
                            }
                        }
                    }
                }

                Section(store.L("Địa điểm & Liên kết", "Location & Link")) {
                    if kind != .deadline {
                        HStack {
                            TextField(store.L("Ca học (VD: Ca 2, Ca 4-5)", "Shift (e.g. Ca 2, Ca 4-5)"), text: $shiftOverride)
                            Button(store.L("Áp giờ", "Apply")) {
                                applyShiftTime()
                            }
                            .buttonStyle(.bordered)
                            .disabled(shiftOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        TextField(store.L("Phòng học / Phòng thi", "Room / Exam Hall"), text: $roomOverride)
                    }
                    TextField(store.L("Liên kết (https://...)", "Link (https://...)"), text: $externalLink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(store.L("Ghi chú", "Notes"), text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if kind == .deadline || kind == .exam {
                    Section(store.L("Checklist công việc con", "Subtask Checklist")) {
                        ForEach($checklist) { $item in
                            HStack {
                                Button {
                                    item.isCompleted.toggle()
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(item.isCompleted ? .green : .secondary)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.title)
                                .accessibilityValue(item.isCompleted ? store.L("Đã hoàn thành", "Completed") : store.L("Chưa hoàn thành", "Incomplete"))

                                TextField(store.L("Nội dung công việc", "Subtask title"), text: $item.title)
                                    .accessibilityLabel(store.L("Nội dung công việc", "Subtask title"))
                            }
                        }
                        .onDelete { offsets in
                            checklist.remove(atOffsets: offsets)
                        }

                        HStack {
                            TextField(store.L("Thêm việc cần làm", "Add subtask"), text: $newChecklistTitle)
                                .onSubmit(addChecklistItem)
                            Button(store.L("Thêm", "Add"), action: addChecklistItem)
                                .disabled(newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                if let editingEvent, let courseID = selectedCourseID {
                    Section {
                        Button(store.L("Xóa sự kiện", "Delete Event"), role: .destructive) {
                            store.deleteEvent(courseID: courseID, eventID: editingEvent.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(editingEvent == nil
                             ? store.L("Sự kiện mới", "New Event")
                             : store.L("Sửa sự kiện", "Edit Event"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.L("Hủy", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingEvent == nil ? store.L("Thêm", "Add") : store.L("Lưu", "Save")) {
                        saveEvent()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private func addChecklistItem() {
        let trimmed = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        checklist.append(EventChecklistItem(title: trimmed, isCompleted: false, updatedAt: Date()))
        newChecklistTitle = ""
    }

    private func applyShiftTime() {
        let trackID = store.course(for: selectedCourseID)?.departmentTrackID ?? store.data.studentProfile.defaultDepartmentTrackID
        guard let interval = StudentDashboardEngine.resolveShiftInterval(
            shiftCode: shiftOverride,
            trackID: trackID,
            tracks: store.data.shiftSchedules,
            on: startDate
        ) else { return }
        startDate = interval.startDate
        endDate = interval.endDate
        hasEndDate = true
    }

    private func saveEvent() {
        guard let courseID = selectedCourseID else { return }
        let resolvedEnd: Date? = (kind != .deadline && hasEndDate) ? max(endDate, startDate) : nil
        let event = AcademicEvent(
            id: editingEvent?.id ?? UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            startDate: startDate,
            endDate: resolvedEnd,
            roomOverride: roomOverride.trimmingCharacters(in: .whitespacesAndNewlines),
            shiftOverride: shiftOverride.trimmingCharacters(in: .whitespacesAndNewlines),
            attendanceStatus: kind.isAttendanceTracked ? attendanceStatus : .unmarked,
            exemptFromAttendancePenalty: (kind.isAttendanceTracked && (attendanceStatus == .excusedAbsent || attendanceStatus == .unexcusedAbsent)) ? exemptFromAttendancePenalty : false,
            submissionStatus: kind == .deadline ? submissionStatus : .pending,
            submissionPlatform: kind == .deadline ? submissionPlatform : nil,
            examStatus: kind == .exam ? examStatus : .upcoming,
            externalLink: externalLink.trimmingCharacters(in: .whitespacesAndNewlines),
            checklist: (kind == .deadline || kind == .exam) ? checklist : [],
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            occurrenceKey: editingEvent?.occurrenceKey,
            isManuallyEdited: true,
            updatedAt: Date()
        )
        if editingEvent != nil {
            store.updateEvent(courseID: courseID, event: event, markManuallyEdited: true)
        } else {
            store.addEvent(toCourseID: courseID, event: event)
        }
        dismiss()
    }
}
