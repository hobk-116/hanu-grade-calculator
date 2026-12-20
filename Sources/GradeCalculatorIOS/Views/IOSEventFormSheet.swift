import SwiftUI
import GradeCalculatorCore

struct IOSEventFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore

    let fixedCourseID: UUID?
    let editingEvent: AcademicEvent?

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
    @State private var showBulkScopeDialog = false
    @State private var pendingUpdatedEvent: AcademicEvent?
    @State private var pendingFollowingCount = 0

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }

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
            .confirmationDialog(
                store.L("Áp dụng thay đổi lịch học", "Apply Schedule Change"),
                isPresented: $showBulkScopeDialog,
                titleVisibility: .visible
            ) {
                Button(store.L("Chỉ buổi này", "This Session Only")) {
                    if let pendingUpdatedEvent, let editingEvent, let courseID = selectedCourseID {
                        store.updateEventWithScope(
                            courseID: courseID,
                            original: editingEvent,
                            updated: pendingUpdatedEvent,
                            scope: .thisOnly,
                            calendar: calendar
                        )
                    }
                    pendingUpdatedEvent = nil
                    dismiss()
                }
                Button(store.L("Buổi này và \(pendingFollowingCount) buổi sau", "This & \(pendingFollowingCount) Following Sessions")) {
                    if let pendingUpdatedEvent, let editingEvent, let courseID = selectedCourseID {
                        store.updateEventWithScope(
                            courseID: courseID,
                            original: editingEvent,
                            updated: pendingUpdatedEvent,
                            scope: .thisAndFollowing,
                            calendar: calendar
                        )
                    }
                    pendingUpdatedEvent = nil
                    dismiss()
                }
                Button(store.L("Hủy", "Cancel"), role: .cancel) {
                    pendingUpdatedEvent = nil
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
        if let editingEvent {
            if editingEvent.kind.isAttendanceTracked,
               event.kind == editingEvent.kind,
               StudentDashboardEngine.hasScheduleChanges(from: editingEvent, to: event) {
                let followingCount = store.followingSameKindSessionCount(courseID: courseID, event: editingEvent)
                if followingCount > 0 {
                    pendingUpdatedEvent = event
                    pendingFollowingCount = followingCount
                    showBulkScopeDialog = true
                    return
                }
            }
            store.updateEvent(courseID: courseID, event: event, markManuallyEdited: true)
        } else {
            store.addEvent(toCourseID: courseID, event: event)
        }
        dismiss()
    }
}

struct IOSCalendarAllDayEventSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore

    let editingEvent: CalendarAllDayEvent?
    let onSavedHoliday: (CalendarAllDayEvent) -> Void

    @State private var title: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var colorHex: String
    @State private var isHoliday: Bool
    @State private var notes: String

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }

    init(
        store: GradeStore,
        editingEvent: CalendarAllDayEvent? = nil,
        initialStartDate: Date = .now,
        initialEndDate: Date? = nil,
        initialIsHoliday: Bool = false,
        onSavedHoliday: @escaping (CalendarAllDayEvent) -> Void = { _ in }
    ) {
        self.store = store
        self.editingEvent = editingEvent
        self.onSavedHoliday = onSavedHoliday
        let cal = StudentDashboardEngine.hanuCalendar
        let start = cal.startOfDay(for: editingEvent?.startDate ?? initialStartDate)
        let end = max(start, cal.startOfDay(for: editingEvent?.endDate ?? initialEndDate ?? start))
        let holiday = editingEvent?.isHoliday ?? initialIsHoliday
        _title = State(initialValue: editingEvent?.title ?? "")
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: end)
        _isHoliday = State(initialValue: holiday)
        _colorHex = State(initialValue: editingEvent?.colorHex ?? (holiday ? CalendarAllDayEvent.defaultHolidayColorHex : CalendarAllDayEvent.defaultEventColorHex))
        _notes = State(initialValue: editingEvent?.notes ?? "")
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(store.L("Thông tin sự kiện cả ngày", "All-day Event Details")) {
                    TextField(
                        isHoliday
                            ? store.L("Ví dụ: Nghỉ Tết Nguyên đán", "e.g. Lunar New Year Break")
                            : store.L("Tên sự kiện cả ngày", "All-day event title"),
                        text: $title
                    )

                    DatePicker(
                        store.L("Từ ngày", "From"),
                        selection: Binding(
                            get: { startDate },
                            set: { newStart in
                                let norm = calendar.startOfDay(for: newStart)
                                startDate = norm
                                if endDate < norm { endDate = norm }
                            }
                        ),
                        displayedComponents: [.date]
                    )

                    DatePicker(
                        store.L("Đến hết ngày", "Through"),
                        selection: $endDate,
                        in: startDate...,
                        displayedComponents: [.date]
                    )
                }

                Section(store.L("Phân loại & Màu nhãn", "Type & Color")) {
                    Toggle(store.L("Đánh dấu là Ngày nghỉ lễ / Tết", "Mark as Holiday / Break"), isOn: Binding(
                        get: { isHoliday },
                        set: { newValue in
                            isHoliday = newValue
                            if editingEvent == nil {
                                colorHex = newValue
                                    ? CalendarAllDayEvent.defaultHolidayColorHex
                                    : CalendarAllDayEvent.defaultEventColorHex
                            }
                        }
                    ))

                    Text(store.L(
                        "Tự động né các ngày này khi sinh hoặc dời lịch học.",
                        "Automatically skips these days when generating or shifting classes."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 10) {
                        ForEach(CalendarAllDayEvent.presetColors, id: \.hex) { preset in
                            let selected = colorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                            Button {
                                colorHex = preset.hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: preset.hex))
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if selected {
                                            Circle()
                                                .strokeBorder(Color.primary, lineWidth: 2)
                                                .padding(-3)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.language.pick(preset.nameVI, preset.nameEN))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section(store.L("Ghi chú", "Notes")) {
                    TextField(store.L("Ghi chú", "Notes"), text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let editingEvent {
                    Section {
                        Button(store.L("Xóa sự kiện cả ngày", "Delete All-day Event"), role: .destructive) {
                            store.deleteCalendarAllDayEvent(id: editingEvent.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(
                editingEvent == nil
                    ? store.L("Sự kiện cả ngày", "New All-day Event")
                    : store.L("Sửa sự kiện cả ngày", "Edit All-day Event")
            )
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

    private func saveEvent() {
        let saved = CalendarAllDayEvent(
            id: editingEvent?.id ?? UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: startDate,
            endDate: max(startDate, endDate),
            colorHex: colorHex,
            isHoliday: isHoliday,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date(),
            calendar: calendar
        )
        if editingEvent != nil {
            store.updateCalendarAllDayEvent(saved, calendar: calendar)
        } else {
            store.addCalendarAllDayEvent(saved, calendar: calendar)
        }
        dismiss()
        if saved.isHoliday {
            onSavedHoliday(saved)
        }
    }
}
