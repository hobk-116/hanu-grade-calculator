import SwiftUI
import GradeCalculatorCore

struct EventFormSheet: View {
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
    @State private var newChecklistTitle: String = ""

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
        initialDate: Date = .now,
        initialEndDate: Date? = nil
    ) {
        self.store = store
        self.fixedCourseID = fixedCourseID
        self.editingEvent = editingEvent
        self.initialKind = initialKind
        self.initialDate = initialDate

        let fallbackCourseID = fixedCourseID
            ?? store.selectedCourseID
            ?? store.currentSemester()?.courses.first?.id
            ?? store.data.semesters.first?.courses.first?.id
        _selectedCourseID = State(initialValue: fallbackCourseID)
        _kind = State(initialValue: editingEvent?.kind ?? initialKind)
        _title = State(initialValue: editingEvent?.title ?? "")
        let start = editingEvent?.startDate ?? initialDate
        _startDate = State(initialValue: start)
        let resolvedInitialKind = editingEvent?.kind ?? initialKind
        let defaultEnd = initialEndDate.map { max($0, start) }
        _hasEndDate = State(initialValue: editingEvent?.endDate != nil || (resolvedInitialKind != .deadline && defaultEnd != nil))
        _endDate = State(initialValue: editingEvent?.endDate ?? defaultEnd ?? start.addingTimeInterval(3600))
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

    private var activeCourse: Course? {
        store.course(for: selectedCourseID)
    }

    private var canSave: Bool {
        selectedCourseID != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(editingEvent == nil
                     ? store.L("Sự kiện / Hạn nộp mới", "New Event / Deadline")
                     : store.L("Chỉnh sửa sự kiện", "Edit Event"))
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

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
                    Picker(store.L("Loại sự kiện", "Type"), selection: $kind) {
                        ForEach(AcademicEventKind.allCases) { item in
                            Label(item.localizedTitle(for: store.language), systemImage: item.sfSymbol)
                                .tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(
                        store.L("Tiêu đề", "Title"),
                        text: $title,
                        prompt: Text(placeholderForKind)
                    )

                    LabeledContent(
                        kind == .deadline
                            ? store.L("Hạn nộp", "Due Date")
                            : store.L("Bắt đầu", "Starts")
                    ) {
                        MacModernDatePicker(
                            selection: $startDate,
                            includesTime: true,
                            language: store.language
                        )
                    }

                    if kind != .deadline {
                        Toggle(store.L("Có giờ kết thúc", "Has End Time"), isOn: $hasEndDate)
                        if hasEndDate {
                            LabeledContent(store.L("Kết thúc", "Ends")) {
                                MacModernDatePicker(
                                    selection: $endDate,
                                    minimumDate: startDate,
                                    includesTime: true,
                                    language: store.language
                                )
                            }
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

                Section(store.L("Địa điểm & Liên kết (tùy chọn)", "Location & Link (Optional)")) {
                    if kind != .deadline {
                        HStack {
                            TextField(
                                store.L("Ca học (ghi đè)", "Shift Override"),
                                text: $shiftOverride,
                                prompt: Text("Ca 2, Ca 4-5")
                            )
                            Button(store.L("Áp giờ ca", "Apply Shift Time")) {
                                applyShiftTimeFromOverride()
                            }
                            .disabled(shiftOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        TextField(
                            store.L("Phòng học / Phòng thi", "Room / Exam Hall"),
                            text: $roomOverride,
                            prompt: Text("C402 / Online")
                        )
                    }
                    TextField(
                        store.L("Liên kết (LMS / Drive / Đề bài)", "Link (LMS / Drive / Brief)"),
                        text: $externalLink,
                        prompt: Text("https://...")
                    )
                    TextField(
                        store.L("Ghi chú", "Notes"),
                        text: $notes,
                        prompt: Text(store.L("Nội dung cần nhớ", "Notes")),
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                }

                if kind == .deadline || kind == .exam {
                    Section(store.L("Checklist công việc con", "Subtask Checklist")) {
                        ForEach($checklist) { $item in
                            HStack(spacing: DesignTokens.spaceS) {
                                Toggle(isOn: $item.isCompleted) {
                                    TextField("", text: $item.title)
                                }
                                .toggleStyle(.checkbox)

                                Button(role: .destructive) {
                                    checklist.removeAll { $0.id == item.id }
                                } label: {
                                    Label(store.L("Xóa mục", "Remove Item"), systemImage: "trash")
                                        .labelStyle(.iconOnly)
                                }
                                .buttonStyle(.borderless)
                            }
                        }

                        HStack(spacing: DesignTokens.spaceS) {
                            TextField(
                                store.L("Thêm mục checklist", "Add checklist item"),
                                text: $newChecklistTitle,
                                prompt: Text(store.L("Nhập việc cần làm rồi nhấn Thêm", "Enter task and press Add"))
                            )
                            .onSubmit(appendChecklistItem)

                            Button(store.L("Thêm", "Add"), action: appendChecklistItem)
                                .disabled(newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if let editingEvent, let courseID = selectedCourseID {
                    Button(store.L("Xóa sự kiện", "Delete Event"), role: .destructive) {
                        store.deleteEvent(courseID: courseID, eventID: editingEvent.id)
                        dismiss()
                    }
                }
                Spacer()
                Button(store.L("Hủy", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(editingEvent == nil ? store.L("Thêm", "Add") : store.L("Lưu", "Save")) {
                    saveEvent()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 540, height: 600)
    }

    private var placeholderForKind: String {
        switch kind {
        case .lecture: return store.L("VD: CAL - Lecture 01", "e.g. CAL - Lecture 01")
        case .tutorial: return store.L("VD: CAL - Tutorial 01", "e.g. CAL - Tutorial 01")
        case .deadline: return store.L("VD: Bài tập lớn giữa kỳ", "e.g. Midterm Assignment")
        case .exam: return store.L("VD: Thi cuối kỳ", "e.g. Final Exam")
        }
    }

    private func appendChecklistItem() {
        let trimmed = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        checklist.append(EventChecklistItem(title: trimmed, isCompleted: false, updatedAt: Date()))
        newChecklistTitle = ""
    }

    private func applyShiftTimeFromOverride() {
        let trackID = activeCourse?.departmentTrackID ?? store.data.studentProfile.defaultDepartmentTrackID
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
