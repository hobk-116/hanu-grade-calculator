import SwiftUI
import GradeCalculatorCore

struct MacEventQuickPopover: View {
    @Bindable var store: GradeStore

    let fixedCourseID: UUID?
    let editingEvent: AcademicEvent?
    let calendar: Calendar
    let onClose: () -> Void
    let onExpandFullEditor: (UUID?, AcademicEvent) -> Void

    @State private var selectedCourseID: UUID?
    @State private var kind: AcademicEventKind
    @State private var title: String
    @State private var startDate: Date
    @State private var hasEndDate: Bool
    @State private var endDate: Date
    @State private var roomOverride: String
    @State private var submissionPlatform: SubmissionPlatform?
    @State private var attendanceStatus: AttendanceStatus
    @State private var exemptFromAttendancePenalty: Bool
    @State private var submissionStatus: SubmissionStatus
    @State private var examStatus: ExamStatus
    @State private var externalLink: String
    @State private var notes: String
    @State private var showBulkScopeDialog = false
    @State private var pendingUpdatedEvent: AcademicEvent?
    @State private var pendingFollowingCount = 0
    @FocusState private var isTitleFocused: Bool

    init(
        store: GradeStore,
        fixedCourseID: UUID? = nil,
        editingEvent: AcademicEvent? = nil,
        initialKind: AcademicEventKind = .lecture,
        initialStartDate: Date,
        initialEndDate: Date? = nil,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar,
        onClose: @escaping () -> Void,
        onExpandFullEditor: @escaping (UUID?, AcademicEvent) -> Void
    ) {
        self.store = store
        self.fixedCourseID = fixedCourseID
        self.editingEvent = editingEvent
        self.calendar = calendar
        self.onClose = onClose
        self.onExpandFullEditor = onExpandFullEditor

        let fallbackCourseID = fixedCourseID
            ?? store.selectedCourseID
            ?? store.currentSemester()?.courses.first?.id
            ?? store.data.semesters.first?.courses.first?.id
        _selectedCourseID = State(initialValue: fallbackCourseID)
        let resolvedKind = editingEvent?.kind ?? initialKind
        _kind = State(initialValue: resolvedKind)
        _title = State(initialValue: editingEvent?.title ?? "")

        let start = editingEvent?.startDate ?? initialStartDate
        _startDate = State(initialValue: start)
        let computedEnd = editingEvent?.endDate ?? initialEndDate
        _hasEndDate = State(initialValue: resolvedKind != .deadline && computedEnd != nil)
        _endDate = State(initialValue: computedEnd.map { max($0, start) } ?? start.addingTimeInterval(3600))
        _roomOverride = State(initialValue: editingEvent?.roomOverride ?? "")
        _submissionPlatform = State(initialValue: editingEvent?.submissionPlatform)
        _attendanceStatus = State(initialValue: editingEvent?.attendanceStatus ?? .unmarked)
        _exemptFromAttendancePenalty = State(initialValue: editingEvent?.exemptFromAttendancePenalty ?? false)
        _submissionStatus = State(initialValue: editingEvent?.submissionStatus ?? .pending)
        _examStatus = State(initialValue: editingEvent?.examStatus ?? .upcoming)
        _externalLink = State(initialValue: editingEvent?.externalLink ?? "")
        _notes = State(initialValue: editingEvent?.notes ?? "")
    }

    private var allCourses: [(semester: Semester, course: Course)] {
        store.data.semesters.flatMap { sem in
            sem.courses.map { (sem, $0) }
        }
    }

    private var kindColor: Color {
        DashboardUI.color(for: kind)
    }

    private var canSave: Bool {
        selectedCourseID != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var durationText: String? {
        guard kind != .deadline, hasEndDate else { return nil }
        let minutes = max(0, Int((endDate.timeIntervalSince(startDate) / 60).rounded()))
        guard minutes > 0 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 && mins > 0 {
            return store.language.pick("\(hours)g \(mins)p", "\(hours)h \(mins)m")
        } else if hours > 0 {
            return store.language.pick("\(hours)g", "\(hours)h")
        }
        return store.language.pick("\(mins)p", "\(mins)m")
    }

    private var dateOnlyBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { newDay in
                let oldDuration = max(900, endDate.timeIntervalSince(startDate))
                let timeComps = calendar.dateComponents([.hour, .minute], from: startDate)
                var targetComps = calendar.dateComponents([.year, .month, .day], from: newDay)
                targetComps.hour = timeComps.hour
                targetComps.minute = timeComps.minute
                if let updatedStart = calendar.date(from: targetComps) {
                    startDate = updatedStart
                    endDate = updatedStart.addingTimeInterval(oldDuration)
                }
            }
        )
    }

    private var startTimeBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { newTime in
                let previousDuration = max(900, endDate.timeIntervalSince(startDate))
                let timeComps = calendar.dateComponents([.hour, .minute], from: newTime)
                var targetComps = calendar.dateComponents([.year, .month, .day], from: startDate)
                targetComps.hour = timeComps.hour
                targetComps.minute = timeComps.minute
                if let updatedStart = calendar.date(from: targetComps) {
                    startDate = updatedStart
                    if hasEndDate {
                        endDate = max(updatedStart.addingTimeInterval(900), updatedStart.addingTimeInterval(previousDuration))
                    }
                }
            }
        )
    }

    private var endTimeBinding: Binding<Date> {
        Binding(
            get: { max(endDate, startDate) },
            set: { newTime in
                let timeComps = calendar.dateComponents([.hour, .minute], from: newTime)
                var targetComps = calendar.dateComponents([.year, .month, .day], from: startDate)
                targetComps.hour = timeComps.hour
                targetComps.minute = timeComps.minute
                if let updatedEnd = calendar.date(from: targetComps) {
                    if updatedEnd <= startDate {
                        endDate = calendar.date(byAdding: .day, value: 1, to: updatedEnd) ?? startDate.addingTimeInterval(900)
                    } else {
                        endDate = updatedEnd
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            TextField(placeholderForKind, text: $title)
                .textFieldStyle(.plain)
                .font(.callout.weight(.medium))
                .focused($isTitleFocused)
                .onSubmit {
                    if canSave { saveEvent() }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(isTitleFocused ? 0.24 : 0.10), lineWidth: 1)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Divider().opacity(0.45)

            timeAndDateSection
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider().opacity(0.45)

            metadataSection
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider().opacity(0.45)

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 318)
        .confirmationDialog(
            store.L("Áp dụng thay đổi lịch học", "Apply Schedule Change"),
            isPresented: $showBulkScopeDialog,
            titleVisibility: .visible
        ) {
            Button(store.L("Chỉ buổi này", "This Session Only")) {
                if let pendingUpdatedEvent, let editingEvent, let courseID = selectedCourseID {
                    store.updateEventWithScope(courseID: courseID, original: editingEvent, updated: pendingUpdatedEvent, scope: .thisOnly, calendar: calendar)
                }
                pendingUpdatedEvent = nil
                onClose()
            }
            Button(store.L("Buổi này và \(pendingFollowingCount) buổi sau", "This & \(pendingFollowingCount) Following Sessions")) {
                if let pendingUpdatedEvent, let editingEvent, let courseID = selectedCourseID {
                    store.updateEventWithScope(courseID: courseID, original: editingEvent, updated: pendingUpdatedEvent, scope: .thisAndFollowing, calendar: calendar)
                }
                pendingUpdatedEvent = nil
                onClose()
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                pendingUpdatedEvent = nil
            }
        }
        .onAppear {
            if editingEvent == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isTitleFocused = true
                }
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(AcademicEventKind.allCases) { item in
                    Button {
                        kind = item
                        if item == .deadline {
                            hasEndDate = false
                        } else if !hasEndDate {
                            hasEndDate = true
                            endDate = max(endDate, startDate.addingTimeInterval(3600))
                        }
                    } label: {
                        Label(item.localizedTitle(for: store.language), systemImage: item.sfSymbol)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(kindColor)
                        .frame(width: 8, height: 8)
                    Text(kind.localizedTitle(for: store.language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            Button {
                let resolvedEnd: Date? = (kind != .deadline && hasEndDate) ? max(endDate, startDate) : nil
                var draft = editingEvent ?? AcademicEvent(title: title, kind: kind, startDate: startDate)
                draft.title = title
                draft.kind = kind
                draft.startDate = startDate
                draft.endDate = resolvedEnd
                draft.roomOverride = roomOverride
                draft.submissionPlatform = submissionPlatform
                draft.attendanceStatus = attendanceStatus
                draft.exemptFromAttendancePenalty = exemptFromAttendancePenalty
                draft.submissionStatus = submissionStatus
                draft.examStatus = examStatus
                draft.externalLink = externalLink
                draft.notes = notes
                onExpandFullEditor(selectedCourseID, draft)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(store.L("Mở biểu mẫu đầy đủ", "Open Full Editor"))

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help(store.L("Đóng", "Close"))
        }
    }

    private var timeAndDateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                DatePicker("", selection: startTimeBinding, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.stepperField)
                    .environment(\.locale, store.language.locale)

                if kind != .deadline {
                    if hasEndDate {
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)

                        DatePicker("", selection: endTimeBinding, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .datePickerStyle(.stepperField)
                            .environment(\.locale, store.language.locale)

                        if let durationText {
                            Text(durationText)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Button(store.L("+ Giờ kết thúc", "+ End time")) {
                            endDate = startDate.addingTimeInterval(3600)
                            hasEndDate = true
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 16, height: 1)

                DatePicker("", selection: dateOnlyBinding, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale, store.language.locale)

                Spacer(minLength: 0)
            }
        }
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if fixedCourseID == nil && !allCourses.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "graduationcap")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)

                    Picker("", selection: $selectedCourseID) {
                        ForEach(allCourses, id: \.course.id) { item in
                            Text("\(item.course.name) (\(item.semester.name))")
                                .tag(Optional(item.course.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if kind != .deadline {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)

                    TextField(store.L("Phòng học / Địa điểm", "Location"), text: $roomOverride)
                        .textFieldStyle(.plain)
                        .font(.callout)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)

                    Picker("", selection: $submissionPlatform) {
                        Text(store.L("Nền tảng nộp: Không chọn", "Platform: None")).tag(Optional<SubmissionPlatform>.none)
                        ForEach(SubmissionPlatform.allCases) { platform in
                            Text(platform.localizedTitle(for: store.language)).tag(Optional(platform))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "circle.dashed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                statusPicker
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if kind.isAttendanceTracked && (attendanceStatus == .excusedAbsent || attendanceStatus == .unexcusedAbsent) {
                HStack(spacing: 8) {
                    Color.clear.frame(width: 16, height: 1)
                    Toggle(store.L("Không trừ chuyên cần", "No attendance penalty"), isOn: $exemptFromAttendancePenalty)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                TextField(store.L("Thêm liên kết (LMS / Drive...)", "Add link (https://...)"), text: $externalLink)
                    .textFieldStyle(.plain)
                    .font(.callout)
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "text.alignleft")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                    .padding(.top, 3)

                TextField(store.L("Ghi chú", "Description"), text: $notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .lineLimit(1...3)
            }
        }
    }

    @ViewBuilder
    private var statusPicker: some View {
        switch kind {
        case .lecture, .tutorial:
            Picker("", selection: $attendanceStatus) {
                ForEach(AttendanceStatus.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .labelsHidden()
        case .deadline:
            Picker("", selection: $submissionStatus) {
                ForEach(SubmissionStatus.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .labelsHidden()
        case .exam:
            Picker("", selection: $examStatus) {
                ForEach(ExamStatus.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .labelsHidden()
        }
    }

    private var footerBar: some View {
        HStack {
            if let editingEvent, let courseID = selectedCourseID {
                Button(store.L("Xóa", "Delete"), role: .destructive) {
                    store.deleteEvent(courseID: courseID, eventID: editingEvent.id)
                    onClose()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(.red)
            }

            Spacer()

            Button(editingEvent == nil ? store.L("Thêm", "Add") : store.L("Lưu", "Save")) {
                saveEvent()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .keyboardShortcut(.defaultAction)
            .disabled(!canSave)
        }
    }

    private var placeholderForKind: String {
        switch kind {
        case .lecture: return store.L("Tên buổi lý thuyết", "Lecture title")
        case .tutorial: return store.L("Tên buổi thực hành", "Tutorial title")
        case .deadline: return store.L("Tên hạn nộp", "Deadline title")
        case .exam: return store.L("Tên lịch thi", "Exam title")
        }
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
            shiftOverride: editingEvent?.shiftOverride ?? "",
            attendanceStatus: kind.isAttendanceTracked ? attendanceStatus : .unmarked,
            exemptFromAttendancePenalty: (kind.isAttendanceTracked && (attendanceStatus == .excusedAbsent || attendanceStatus == .unexcusedAbsent)) ? exemptFromAttendancePenalty : false,
            submissionStatus: kind == .deadline ? submissionStatus : .pending,
            submissionPlatform: kind == .deadline ? submissionPlatform : nil,
            examStatus: kind == .exam ? examStatus : .upcoming,
            externalLink: externalLink.trimmingCharacters(in: .whitespacesAndNewlines),
            checklist: (kind == .deadline || kind == .exam) ? (editingEvent?.checklist ?? []) : [],
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            occurrenceKey: editingEvent?.occurrenceKey,
            isManuallyEdited: true,
            updatedAt: Date()
        )
        if let editingEvent {
            let followingCount = store.followingSameKindSessionCount(courseID: courseID, event: editingEvent)
            if editingEvent.kind.isAttendanceTracked &&
                followingCount > 0 &&
                StudentDashboardEngine.hasScheduleChanges(from: editingEvent, to: event) {
                pendingUpdatedEvent = event
                pendingFollowingCount = followingCount
                showBulkScopeDialog = true
                return
            }
            store.updateEvent(courseID: courseID, event: event, markManuallyEdited: true)
        } else {
            store.addEvent(toCourseID: courseID, event: event)
        }
        onClose()
    }
}

struct MacCalendarAllDayEventPopover: View {
    @Bindable var store: GradeStore
    let editingEvent: CalendarAllDayEvent?
    let calendar: Calendar
    let onClose: () -> Void
    let onSavedHoliday: (CalendarAllDayEvent) -> Void

    @State private var title: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var colorHex: String
    @State private var isHoliday: Bool
    @State private var notes: String
    @FocusState private var isTitleFocused: Bool

    init(
        store: GradeStore,
        editingEvent: CalendarAllDayEvent? = nil,
        initialStartDate: Date,
        initialEndDate: Date? = nil,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar,
        onClose: @escaping () -> Void,
        onSavedHoliday: @escaping (CalendarAllDayEvent) -> Void = { _ in }
    ) {
        self.store = store
        self.editingEvent = editingEvent
        self.calendar = calendar
        self.onClose = onClose
        self.onSavedHoliday = onSavedHoliday

        let resolvedStart = calendar.startOfDay(for: editingEvent?.startDate ?? initialStartDate)
        let resolvedEnd = max(resolvedStart, calendar.startOfDay(for: editingEvent?.endDate ?? initialEndDate ?? resolvedStart))
        _title = State(initialValue: editingEvent?.title ?? "")
        _startDate = State(initialValue: resolvedStart)
        _endDate = State(initialValue: resolvedEnd)
        _isHoliday = State(initialValue: editingEvent?.isHoliday ?? false)
        _colorHex = State(initialValue: editingEvent?.colorHex ?? CalendarAllDayEvent.defaultEventColorHex)
        _notes = State(initialValue: editingEvent?.notes ?? "")
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: isHoliday ? "calendar.badge.clock" : "calendar")
                    .foregroundStyle(Color(hex: colorHex))
                Text(editingEvent == nil
                     ? store.L("Sự kiện cả ngày mới", "New All-Day Event")
                     : store.L("Sửa sự kiện cả ngày", "Edit All-Day Event"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            TextField(
                isHoliday
                    ? store.L("Ví dụ: Nghỉ Tết Nguyên đán", "e.g. Lunar New Year Break")
                    : store.L("Tên sự kiện cả ngày", "All-day event title"),
                text: $title
            )
            .textFieldStyle(.plain)
            .font(.callout.weight(.medium))
            .focused($isTitleFocused)
            .onSubmit {
                if canSave { saveEvent() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isTitleFocused ? 0.24 : 0.10), lineWidth: 1)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider().opacity(0.45)

            VStack(alignment: .leading, spacing: 8) {
                LabeledContent(store.L("Từ ngày", "From")) {
                    MacModernDatePicker(
                        selection: Binding(
                            get: { startDate },
                            set: { newStart in
                                let norm = calendar.startOfDay(for: newStart)
                                startDate = norm
                                if endDate < norm { endDate = norm }
                            }
                        ),
                        includesTime: false,
                        language: store.language
                    )
                }

                LabeledContent(store.L("Đến hết ngày", "Through")) {
                    MacModernDatePicker(
                        selection: $endDate,
                        minimumDate: startDate,
                        includesTime: false,
                        language: store.language
                    )
                }

                LabeledContent(store.L("Màu nhãn", "Color")) {
                    HStack(spacing: 6) {
                        ForEach(CalendarAllDayEvent.presetColors, id: \.hex) { preset in
                            let selected = colorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                            Button {
                                colorHex = preset.hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: preset.hex))
                                    .frame(width: 16, height: 16)
                                    .overlay {
                                        if selected {
                                            Circle().strokeBorder(Color.primary, lineWidth: 1.5).padding(-2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.language.pick(preset.nameVI, preset.nameEN))
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.45)

            VStack(alignment: .leading, spacing: 6) {
                Toggle(store.L("Đánh dấu là Ngày nghỉ lễ / Tết", "Mark as Holiday / Break"), isOn: Binding(
                    get: { isHoliday },
                    set: { newValue in
                        isHoliday = newValue
                        if editingEvent == nil {
                            colorHex = newValue ? CalendarAllDayEvent.defaultHolidayColorHex : CalendarAllDayEvent.defaultEventColorHex
                        }
                    }
                ))
                .font(.callout.weight(.medium))

                Text(store.L(
                    "Tự động né các ngày này khi sinh hoặc dời lịch học.",
                    "Automatically skips these days when generating or shifting classes."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                TextField(store.L("Ghi chú", "Notes"), text: $notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .lineLimit(1...3)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.45)

            HStack {
                if let editingEvent {
                    Button(store.L("Xóa", "Delete"), role: .destructive) {
                        store.deleteCalendarAllDayEvent(id: editingEvent.id)
                        onClose()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .foregroundStyle(.red)
                }
                Spacer()
                Button(store.L("Hủy", "Cancel"), action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)

                Button(editingEvent == nil ? store.L("Thêm", "Add") : store.L("Lưu", "Save")) {
                    saveEvent()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 320)
        .onAppear {
            if editingEvent == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isTitleFocused = true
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
        onClose()
        if saved.isHoliday {
            onSavedHoliday(saved)
        }
    }
}
