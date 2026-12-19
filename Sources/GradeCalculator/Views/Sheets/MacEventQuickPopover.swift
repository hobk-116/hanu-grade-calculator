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
        if editingEvent != nil {
            store.updateEvent(courseID: courseID, event: event, markManuallyEdited: true)
        } else {
            store.addEvent(toCourseID: courseID, event: event)
        }
        onClose()
    }
}
