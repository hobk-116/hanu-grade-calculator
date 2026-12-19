import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
import GradeCalculatorCore

// MARK: - Dashboard Colors & Formatters

enum DashboardUI {
    static func color(for health: CourseAttendanceHealth) -> Color {
        switch health {
        case .retake: return .red
        case .atRisk: return .orange
        case .completed: return .green
        case .incompleteAfterEnd: return .yellow
        case .notStarted: return .secondary
        case .inProgress: return .green
        }
    }

    static func color(for attendance: AttendanceStatus) -> Color {
        switch attendance {
        case .unmarked: return .secondary
        case .present: return .green
        case .late: return .orange
        case .excusedAbsent: return .blue
        case .unexcusedAbsent: return .red
        }
    }

    static func color(for kind: AcademicEventKind) -> Color {
        switch kind {
        case .lecture: return .blue
        case .tutorial: return .teal
        case .deadline: return .orange
        case .exam: return .red
        }
    }

    static func color(for exam: ExamStatus) -> Color {
        switch exam {
        case .upcoming: return .orange
        case .completed: return .green
        case .absent: return .red
        }
    }

    static func statusColor(for event: AcademicEvent, at referenceDate: Date = .now) -> Color {
        switch event.kind {
        case .lecture, .tutorial:
            return color(for: event.attendanceStatus)
        case .deadline:
            if event.isOverdue(at: referenceDate) { return .red }
            switch event.submissionStatus {
            case .pending: return .orange
            case .submitted: return .green
            case .submittedLate: return .yellow
            }
        case .exam:
            return color(for: event.examStatus)
        }
    }

    private static let viShortDateFormat = Date.FormatStyle()
        .weekday(.abbreviated)
        .day(.twoDigits)
        .month(.twoDigits)
        .locale(AppLanguage.vietnamese.locale)

    private static let enShortDateFormat = Date.FormatStyle()
        .weekday(.abbreviated)
        .day(.twoDigits)
        .month(.twoDigits)
        .locale(AppLanguage.english.locale)

    static func formattedTimeRange(for event: AcademicEvent, language: AppLanguage) -> String {
        let start = ScheduleTimelineEngine.formattedClockTime(event.startDate, calendar: StudentDashboardEngine.hanuCalendar)
        if let end = event.endDate, end > event.startDate {
            return "\(start) – \(ScheduleTimelineEngine.formattedClockTime(end, calendar: StudentDashboardEngine.hanuCalendar))"
        }
        return start
    }

    static func formattedShortDate(_ date: Date, language: AppLanguage) -> String {
        date.formatted(language == .vietnamese ? viShortDateFormat : enShortDateFormat)
    }

    static func relativeCountdown(to date: Date, from now: Date = .now, language: AppLanguage) -> String {
        let seconds = date.timeIntervalSince(now)
        let absSeconds = abs(seconds)
        let hours = Int(absSeconds / 3600)
        let days = hours / 24
        if seconds < 0 {
            if days >= 1 {
                return language.pick("Quá hạn \(days) ngày", "\(days)d overdue")
            }
            let h = max(1, hours)
            return language.pick("Quá hạn \(h) giờ", "\(h)h overdue")
        } else {
            if days >= 1 {
                return language.pick("Còn \(days) ngày", "In \(days)d")
            }
            let h = max(1, hours)
            return language.pick("Còn \(h) giờ", "In \(h)h")
        }
    }

    static func formatPercent(_ rate: Double?) -> String {
        guard let rate else { return "-" }
        return "\(Int((rate * 100).rounded()))%"
    }
}

// MARK: - Surface & Toolbar Modifiers

private enum PlatformSurfaceColor {
    static var cardBackground: Color {
        #if canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #elseif canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.secondary.opacity(0.12)
        #endif
    }

    static var separator: Color {
        #if canImport(AppKit)
        Color(nsColor: .separatorColor)
        #elseif canImport(UIKit)
        Color(uiColor: .separator)
        #else
        Color.secondary.opacity(0.3)
        #endif
    }
}

private struct MacSurfaceCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                PlatformSurfaceColor.cardBackground,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PlatformSurfaceColor.separator.opacity(0.42), lineWidth: 0.5)
            }
    }
}

private struct MacInnerRowSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PlatformSurfaceColor.separator.opacity(0.28), lineWidth: 0.5)
            }
    }
}

extension View {
    func macSurfaceCard(
        cornerRadius: CGFloat = DesignTokens.radiusL,
        padding: CGFloat = DesignTokens.spaceM
    ) -> some View {
        modifier(MacSurfaceCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    func macInnerRowSurface(cornerRadius: CGFloat = DesignTokens.radiusM) -> some View {
        modifier(MacInnerRowSurfaceModifier(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    func macOSDetailScrollEdgeStyle() -> some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func macOSWindowToolbarBackground() -> some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            self.toolbarBackgroundVisibility(.automatic, for: .windowToolbar)
        } else if #available(macOS 15.0, *) {
            self.toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        } else {
            self.toolbarBackground(.visible, for: .windowToolbar)
        }
        #else
        self
        #endif
    }
}

// MARK: - Shared Badges & Metric Grid

struct MacKindIconBadge: View {
    let kind: AcademicEventKind
    var size: CGFloat = 28

    var body: some View {
        let tint = DashboardUI.color(for: kind)
        Image(systemName: kind.sfSymbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                tint.opacity(0.14),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
    }
}

struct MacBalancedMetricGrid<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: DesignTokens.spaceSM) {
                content()
            }
            .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: DesignTokens.spaceSM),
                    GridItem(.flexible(), spacing: DesignTokens.spaceSM)
                ],
                spacing: DesignTokens.spaceSM
            ) {
                content()
            }
        }
    }
}

struct MetaSeparatorBar: View {
    var color: Color = .secondary
    var height: CGFloat = 10

    var body: some View {
        Capsule()
            .fill(color.opacity(0.45))
            .frame(width: 2, height: height)
            .accessibilityHidden(true)
    }
}

struct SeparatedMetaLine: View {
    let parts: [String]
    var color: Color = .secondary
    var spacing: CGFloat = 6
    var separatorHeight: CGFloat = 10

    var body: some View {
        let nonEmpty = parts.filter { !$0.isEmpty }
        HStack(spacing: spacing) {
            ForEach(Array(nonEmpty.enumerated()), id: \.offset) { index, part in
                if index > 0 {
                    MetaSeparatorBar(color: color, height: separatorHeight)
                }
                Text(part)
                    .lineLimit(1)
            }
        }
    }
}

#if canImport(AppKit)
@MainActor
// MARK: - macOS Modern Date & Time Pickers

private final class ScrollDismissMonitor {
    nonisolated(unsafe) private var monitor: Any?
    private weak var targetWindow: NSWindow?
    private var onParentScroll: (@MainActor () -> Void)?

    func start(hostWindow: NSWindow?, onParentScroll: @escaping @MainActor () -> Void) {
        stop()
        targetWindow = hostWindow
        self.onParentScroll = onParentScroll
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let delta = abs(event.scrollingDeltaY) + abs(event.scrollingDeltaX)
            guard delta > 0.5, let eventWindow = event.window else { return event }
            let box = UncheckedSendableWindowBox(eventWindow)
            Task { @MainActor [weak self] in
                guard let self, let targetWindow = self.targetWindow, box.window === targetWindow else { return }
                self.onParentScroll?()
            }
            return event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        onParentScroll = nil
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct UncheckedSendableWindowBox: @unchecked Sendable {
    let window: NSWindow
    init(_ window: NSWindow) { self.window = window }
}

private struct HostWindowReader: NSViewRepresentable {
    var onWindowChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = HostWindowProbeView()
        view.onWindowChange = onWindowChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let probe = nsView as? HostWindowProbeView {
            probe.onWindowChange = onWindowChange
            let currentWindow = probe.window
            Task { @MainActor in
                onWindowChange(currentWindow)
            }
        }
    }

    private final class HostWindowProbeView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let currentWindow = window
            Task { @MainActor [onWindowChange] in
                onWindowChange?(currentWindow)
            }
        }
    }
}

private struct MacTimeWheelPicker: View {
    @Binding var selection: Date
    var minimumDate: Date? = nil
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 4) {
            MacNativeTimeWheelPicker(selection: $selection, minimumDate: minimumDate, language: language)
                .frame(width: 124, height: 84)
        }
    }
}

private struct MacHourMinuteSelectors: View {
    @Binding var selection: Date
    var minimumDate: Date? = nil
    let language: AppLanguage
    var pickerWidth: CGFloat = 62
    var accessibilityContext: String? = nil

    private let calendar = Calendar.current

    private var hourBinding: Binding<Int> {
        Binding(
            get: { calendar.component(.hour, from: selection) },
            set: { newHour in
                let minute = calendar.component(.minute, from: selection)
                if let updated = calendar.date(bySettingHour: newHour, minute: minute, second: 0, of: selection) {
                    selection = clamp(updated)
                }
            }
        )
    }

    private var minuteBinding: Binding<Int> {
        Binding(
            get: { calendar.component(.minute, from: selection) },
            set: { newMinute in
                let hour = calendar.component(.hour, from: selection)
                if let updated = calendar.date(bySettingHour: hour, minute: newMinute, second: 0, of: selection) {
                    selection = clamp(updated)
                }
            }
        )
    }

    var body: some View {
        HStack(spacing: 4) {
            Picker(language.pick("Giờ", "Hour"), selection: hourBinding) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(format: "%02d", hour)).tag(hour)
                }
            }
            .labelsHidden()
            .accessibilityLabel(accessibilityContext.map { "\(language.pick("Giờ", "Hour")), \($0)" } ?? language.pick("Giờ", "Hour"))
            .frame(width: pickerWidth)
            .monospacedDigit()

            Text(":")
                .foregroundStyle(.secondary)

            Picker(language.pick("Phút", "Minute"), selection: minuteBinding) {
                ForEach(0..<60, id: \.self) { minute in
                    Text(String(format: "%02d", minute)).tag(minute)
                }
            }
            .labelsHidden()
            .accessibilityLabel(accessibilityContext.map { "\(language.pick("Phút", "Minute")), \($0)" } ?? language.pick("Phút", "Minute"))
            .frame(width: pickerWidth)
            .monospacedDigit()
        }
    }

    private func clamp(_ date: Date) -> Date {
        if let minimumDate, date < minimumDate {
            return minimumDate
        }
        return date
    }
}

private struct MacModernCalendarGrid: View {
    @Binding var selection: Date
    @Binding var displayedMonth: Date
    var minimumDate: Date? = nil
    let language: AppLanguage

    @State private var hoveredDay: Date?
    @State private var isPickingMonthYear = false
    @State private var hoveredMonth: Int?
    @State private var hoveredYear: Int?

    private let calendar = StudentDashboardEngine.hanuCalendar
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    private var weekdaySymbols: [String] {
        language == .vietnamese
            ? ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
            : ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    }

    private var monthYearTitle: String {
        let raw = displayedMonth.formatted(
            Date.FormatStyle()
                .month(.wide)
                .year(.defaultDigits)
                .locale(language.locale)
        )
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private var displayedYear: Int {
        calendar.component(.year, from: displayedMonth)
    }

    private var displayedMonthNumber: Int {
        calendar.component(.month, from: displayedMonth)
    }

    private var yearChoices: [Int] {
        let currentYear = calendar.component(.year, from: Date())
        let lower = min(2000, min(currentYear - 25, displayedYear - 5))
        let upper = max(2050, max(currentYear + 25, displayedYear + 5))
        return Array(lower...upper)
    }

    private var minAllowedDay: Date? {
        minimumDate.map { calendar.startOfDay(for: $0) }
    }

    private var gridDays: [Date] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }
        let firstOfMonth = monthInterval.start
        // Monday = 1 ... Sunday = 7
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingOffset = (weekday + 5) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: firstOfMonth) else { return [] }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: gridStart) }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isPickingMonthYear.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(monthYearTitle)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(isPickingMonthYear ? Color.accentColor : Color.primary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isPickingMonthYear ? Color.accentColor : Color.secondary)
                            .rotationEffect(.degrees(isPickingMonthYear ? 90 : 0))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(language.pick("Chọn tháng và năm", "Choose Month and Year"))

                Spacer(minLength: 4)

                if !isPickingMonthYear {
                    HStack(spacing: 4) {
                        navButton(systemImage: "chevron.left", help: language.pick("Tháng trước", "Previous Month")) {
                            shiftMonth(by: -1)
                        }
                        navButton(systemImage: "chevron.right", help: language.pick("Tháng sau", "Next Month")) {
                            shiftMonth(by: 1)
                        }
                    }
                }
            }

            if isPickingMonthYear {
                monthYearWheelPicker
                    .frame(height: 236)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(weekdaySymbols, id: \.self) { symbol in
                        Text(symbol)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 20)
                    }

                    ForEach(gridDays, id: \.self) { day in
                        dayCell(for: day)
                    }
                }
                .frame(height: 236, alignment: .top)
            }
        }
    }

    private var monthYearWheelPicker: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 2) {
                        ForEach(1...12, id: \.self) { month in
                            let isSelected = month == displayedMonthNumber
                            let isHovered = hoveredMonth == month
                            Button {
                                jumpTo(year: displayedYear, month: month)
                            } label: {
                                Text(monthName(month))
                                    .font(.callout.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 30)
                                    .background {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(Color.accentColor)
                                        } else if isHovered {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(Color.primary.opacity(0.08))
                                        }
                                    }
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(month)
                            .onHover { hovering in
                                hoveredMonth = hovering ? month : (hoveredMonth == month ? nil : hoveredMonth)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(displayedMonthNumber, anchor: .center)
                    }
                }
                .onChange(of: displayedMonthNumber) { _, newMonth in
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(newMonth, anchor: .center)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            Divider()

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 2) {
                        ForEach(yearChoices, id: \.self) { year in
                            let isSelected = year == displayedYear
                            let isHovered = hoveredYear == year
                            Button {
                                jumpTo(year: year, month: displayedMonthNumber)
                            } label: {
                                Text(String(year))
                                    .font(.callout.weight(isSelected ? .semibold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 30)
                                    .background {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(Color.accentColor)
                                        } else if isHovered {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(Color.primary.opacity(0.08))
                                        }
                                    }
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(year)
                            .onHover { hovering in
                                hoveredYear = hovering ? year : (hoveredYear == year ? nil : hoveredYear)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.visible)
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(displayedYear, anchor: .center)
                    }
                }
                .onChange(of: displayedYear) { _, newYear in
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(newYear, anchor: .center)
                    }
                }
            }
            .frame(width: 96)
        }
    }

    private func navButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 26, height: 26)
                .background(Color.primary.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func dayCell(for day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(day)
        let isCurrentMonth = calendar.isDate(day, equalTo: displayedMonth, toGranularity: .month)
        let isDisabled = minAllowedDay.map { day < $0 } ?? false
        let isHovered = hoveredDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false

        return Button {
            selection = day
            if !isCurrentMonth {
                displayedMonth = startOfMonth(for: day)
            }
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.callout.weight(isSelected || isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(
                    isSelected
                        ? Color.white
                        : isDisabled
                            ? Color.secondary.opacity(0.32)
                            : isToday
                                ? Color.accentColor
                                : isCurrentMonth
                                    ? Color.primary
                                    : Color.secondary.opacity(0.45)
                )
                .frame(width: 32, height: 32)
                .background {
                    if isSelected {
                        Circle().fill(Color.accentColor)
                    } else if isToday {
                        Circle().fill(Color.accentColor.opacity(isHovered ? 0.24 : 0.14))
                    } else if isHovered && !isDisabled {
                        Circle().fill(Color.primary.opacity(0.10))
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(language.locale)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering in
            if hovering && !isDisabled {
                hoveredDay = day
            } else if hoveredDay.map({ calendar.isDate($0, inSameDayAs: day) }) == true {
                hoveredDay = nil
            }
        }
    }

    private func shiftMonth(by delta: Int) {
        if let updated = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = startOfMonth(for: updated)
        }
    }

    private func jumpTo(year: Int, month: Int) {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        if let target = calendar.date(from: comps) {
            displayedMonth = target
        }
    }

    private func startOfMonth(for date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private func monthName(_ month: Int) -> String {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps) else { return "\(month)" }
        let raw = date.formatted(Date.FormatStyle().month(.wide).locale(language.locale))
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }
}

/// Modern macOS calendar popover field with pure SwiftUI calendar grid, zero-padded day/month formatting, and scroll dismissal.
struct MacModernDatePicker: View {
    @Binding var selection: Date
    var minimumDate: Date? = nil
    var includesTime: Bool = false
    let language: AppLanguage

    @State private var isPopoverPresented = false
    @State private var displayedMonth: Date = Date()
    @State private var hostWindow: NSWindow?
    @State private var scrollMonitor = ScrollDismissMonitor()

    private let calendar = Calendar.current

    private var displayText: String {
        let datePart = selection.formatted(
            Date.FormatStyle()
                .day(.twoDigits)
                .month(.twoDigits)
                .year(.defaultDigits)
                .locale(language.locale)
        )
        guard includesTime else { return datePart }
        let comps = calendar.dateComponents([.hour, .minute], from: selection)
        let timePart = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        return "\(datePart), \(timePart)"
    }

    private var dateOnlyBinding: Binding<Date> {
        Binding(
            get: { selection },
            set: { newDay in
                var dayComps = calendar.dateComponents([.year, .month, .day], from: newDay)
                if includesTime {
                    let timeComps = calendar.dateComponents([.hour, .minute], from: selection)
                    dayComps.hour = timeComps.hour
                    dayComps.minute = timeComps.minute
                } else {
                    dayComps.hour = 0
                    dayComps.minute = 0
                }
                let combined = calendar.date(from: dayComps) ?? newDay
                selection = clamp(combined)
            }
        )
    }

    var body: some View {
        Button {
            if !isPopoverPresented {
                displayedMonth = StudentDashboardEngine.hanuCalendar.dateInterval(of: .month, for: selection)?.start ?? selection
            }
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: includesTime ? "calendar.badge.clock" : "calendar")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(displayText)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                PlatformSurfaceColor.cardBackground,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(PlatformSurfaceColor.separator.opacity(0.65), lineWidth: 0.75)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(HostWindowReader { window in
            hostWindow = window
        })
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            popoverContent
        }
        .onChange(of: isPopoverPresented) { _, presented in
            if presented {
                scrollMonitor.start(hostWindow: hostWindow) {
                    isPopoverPresented = false
                }
            } else {
                scrollMonitor.stop()
            }
        }
        .onDisappear {
            scrollMonitor.stop()
        }
    }

    private var popoverContent: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            MacModernCalendarGrid(
                selection: dateOnlyBinding,
                displayedMonth: $displayedMonth,
                minimumDate: minimumDate,
                language: language
            )

            if includesTime {
                Divider()
                HStack(spacing: DesignTokens.spaceS) {
                    Label(language.pick("Giờ", "Time"), systemImage: "clock")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    MacTimeWheelPicker(
                        selection: $selection,
                        minimumDate: minimumDate,
                        language: language
                    )
                }
            }

            Divider()

            HStack {
                Button(includesTime ? language.pick("Bây giờ", "Now") : language.pick("Hôm nay", "Today")) {
                    let now = clamp(Date())
                    selection = now
                    displayedMonth = StudentDashboardEngine.hanuCalendar.dateInterval(of: .month, for: now)?.start ?? now
                }
                .controlSize(.small)

                Spacer()

                Button(language.pick("Xong", "Done")) {
                    isPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 276)
    }

    private func clamp(_ date: Date) -> Date {
        if let minimumDate, date < minimumDate {
            return minimumDate
        }
        return date
    }
}

/// Zero-padded 24-hour time picker for macOS forms.
struct MacModernTimePicker: View {
    @Binding var selection: Date
    let language: AppLanguage
    var accessibilityContext: String? = nil

    var body: some View {
        MacHourMinuteSelectors(selection: $selection, language: language, pickerWidth: 58, accessibilityContext: accessibilityContext)
    }
}
#endif
