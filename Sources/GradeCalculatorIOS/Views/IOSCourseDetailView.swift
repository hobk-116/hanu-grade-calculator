import SwiftUI
import UniformTypeIdentifiers
import GradeCalculatorCore

struct IOSCourseDetailView: View {
    @Bindable var store: GradeStore
    let courseID: UUID

    @State private var showEditCourseSheet = false
    @State private var isEditingComponents = false
    @State private var editingBackup: Course?
    @State private var isEditingGamify = false
    @State private var gamifyBackup: Course?
    @State private var draggingComponentID: UUID?
    @State private var fieldErrors: [String: String] = [:]
    @State private var newGamifyTitle = ""
    @State private var newGamifyXP: Double = 10
    @State private var xpFeedbackCount = 0
    @State private var showWhatIf = false
    @State private var simulatedScores: [UUID: Double] = [:]
    @State private var simulatedExtraXP: Double = 0

    private var course: Course? {
        store.course(for: courseID)
    }

    private var semester: Semester? {
        store.semester(containingCourseID: courseID)
    }

    var body: some View {
        Group {
            if let course {
                detailContent(course)
            } else {
                ContentUnavailableView(
                    "Lớp học không còn tồn tại",
                    systemImage: "book.closed",
                    description: Text("Lớp học này có thể đã bị xóa trên thiết bị khác.")
                )
            }
        }
        .navigationTitle(course?.name ?? "Chi tiết môn")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if course != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sửa") {
                        showEditCourseSheet = true
                    }
                }
            }
        }
        .sheet(isPresented: $showEditCourseSheet) {
            if let course {
                let parentID = semester?.id ?? store.data.semesters.first?.id ?? UUID()
                IOSCourseFormSheet(
                    semesters: store.data.semesters,
                    initialSemesterID: parentID,
                    editingCourse: course,
                    standardPreset: store.data.standardPreset
                ) { payload in
                    store.updateCourseFromForm(
                        courseID: course.id,
                        name: payload.name,
                        code: payload.code,
                        group: payload.group,
                        subGroup: payload.subGroup,
                        hasLecture: payload.hasLecture,
                        hasPractice: payload.hasPractice,
                        lectureLecturer: payload.lectureLecturer,
                        lectureRoom: payload.lectureRoom,
                        practiceLecturer: payload.practiceLecturer,
                        practiceRoom: payload.practiceRoom,
                        mode: payload.mode,
                        customComponents: payload.customComponents,
                        credits: payload.credits
                    )
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: xpFeedbackCount)
    }

    private func detailContent(_ course: Course) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                scoreSummaryCard(course)

                if course.mode == .gamify {
                    gamifySection(course)
                } else {
                    weightedSection(course)
                }

                whatIfSection(course)
            }
            .padding(DesignTokens.spaceM)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable {
            _ = store.reloadFromDiskIfChanged()
        }
    }

    // MARK: - Thẻ tổng kết điểm

    private func scoreSummaryCard(_ course: Course) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                if course.mode == .gamify {
                    let summary = store.gamifySummary(for: course)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.system(size: 40, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ 10")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let tier = summary.tier {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 9, height: 9)
                            Text(tier.title)
                                .font(.subheadline.weight(.semibold))
                        }
                    } else {
                        Text("Chưa có hạng")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    let summary = store.weightedSummary(for: course)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.system(size: 40, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ 10")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(course.mode.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(Capsule())
                }
            }

            summaryHints(course)

            let meta = metadataItems(for: course)
            if !meta.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(meta.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(item.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.value)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func summaryHints(_ course: Course) -> some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            VStack(alignment: .leading, spacing: 4) {
                if let letter = summary.letterGrade {
                    Text(letter.displayText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: letter.colorHex))
                } else if let hint = summary.combinedTargetHint {
                    Text(hint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let aHint = summary.gradeAHint {
                    Text(aHint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            if let letter = summary.letterGrade {
                Text(letter.displayText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(hex: letter.colorHex))
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(summary.isPassingImpossible ? Color.orange : Color.primary)
            } else {
                Text("Điểm tích lũy hiện tại")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metadataItems(for course: Course) -> [(label: String, value: String)] {
        var items: [(String, String)] = []
        var line1: [String] = []
        if !course.code.isEmpty { line1.append(course.code) }
        if let credits = course.credits, credits > 0 { line1.append("\(credits) tín chỉ") }
        if !course.group.isEmpty { line1.append("Nhóm \(course.group)") }
        if !course.subGroup.isEmpty { line1.append("Tổ \(course.subGroup)") }
        if !line1.isEmpty {
            items.append(("Thông tin:", line1.joined(separator: ", ")))
        }
        if course.hasLecture {
            items.append(("Lí thuyết:", formatClassSummary(lecturer: course.lectureLecturer, room: course.lectureRoom)))
        }
        if course.hasPractice {
            items.append(("Thực hành:", formatClassSummary(lecturer: course.practiceLecturer, room: course.practiceRoom)))
        }
        return items
    }

    private func formatClassSummary(lecturer: String, room: String) -> String {
        let cleanLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (cleanLecturer.isEmpty, cleanRoom.isEmpty) {
        case (false, false): return "\(cleanLecturer) (\(cleanRoom))"
        case (false, true): return cleanLecturer
        case (true, false): return cleanRoom
        case (true, true): return "Chưa xếp"
        }
    }

    // MARK: - Chế độ Mặc định & Custom

    private func weightedSection(_ course: Course) -> some View {
        let summary = store.weightedSummary(for: course)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Điểm thành phần")
                    .font(.headline)
                Spacer()
                if isEditingComponents {
                    Button("Hủy") {
                        if let editingBackup {
                            store.restoreCourseSnapshot(editingBackup)
                        }
                        fieldErrors.removeAll()
                        withAnimation(.easeOut(duration: 0.16)) {
                            editingBackup = nil
                            isEditingComponents = false
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Xong") {
                        dismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            editingBackup = nil
                            isEditingComponents = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button("Chỉnh đầu điểm") {
                        editingBackup = course
                        withAnimation(.easeOut(duration: 0.16)) {
                            isEditingComponents = true
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }

            if !summary.isWeightComplete {
                let diff = 100.0 - summary.totalWeight
                let text = diff > 0
                    ? "Tổng trọng số là \(GradeFormatter.formatScore(summary.totalWeight))% (thiếu \(GradeFormatter.formatScore(diff))%)."
                    : "Tổng trọng số là \(GradeFormatter.formatScore(summary.totalWeight))% (vượt \(GradeFormatter.formatScore(abs(diff)))%)."
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            VStack(spacing: 0) {
                ForEach(Array(course.components.enumerated()), id: \.element.id) { index, component in
                    if isEditingComponents {
                        editableComponentRow(course: course, component: component)
                            .onDrag {
                                draggingComponentID = component.id
                                return NSItemProvider(object: component.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [.text],
                                delegate: IOSComponentDropDelegate(
                                    targetID: component.id,
                                    draggingID: $draggingComponentID,
                                    onMove: { sourceID, targetID in
                                        store.moveComponent(courseID: course.id, from: sourceID, to: targetID)
                                    }
                                )
                            )
                    } else {
                        compactComponentRow(course: course, component: component)
                    }

                    if index < course.components.count - 1 {
                        Divider()
                            .padding(.leading, 14)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if isEditingComponents {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.addComponent(toCourseID: course.id)
                    }
                } label: {
                    Label("Thêm đầu điểm", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if let error = fieldErrors.values.first {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func compactComponentRow(course: Course, component: GradeComponent) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(component.name.isEmpty ? "Đầu điểm" : component.name)
                    .font(.body)
                Text(component.weightPercent.map { "\(StandardPreset.formatWeight($0))%" } ?? "--%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            NumericDraftField(
                placeholder: "0 - 10",
                value: component.score,
                minValue: 0,
                maxValue: 10,
                accessibilityLabel: "Điểm của \(component.name)",
                rangeErrorMessage: { _ in
                    "Điểm của \"\(component.name)\" phải từ 0 đến 10."
                },
                onValidationChange: { error in
                    updateFieldError(key: "score-\(component.id)", error: error)
                }
            ) { newScore in
                store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
            }
            .frame(width: 96)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
    }

    private func editableComponentRow(course: Course, component: GradeComponent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .frame(width: 24, height: 32)
                    .contentShape(Rectangle())

                TextField(
                    "Tên đầu điểm",
                    text: Binding(
                        get: { component.name },
                        set: { store.updateComponentName(courseID: course.id, componentID: component.id, name: $0) }
                    )
                )
                .textFieldStyle(.roundedBorder)

                Button(role: .destructive) {
                    updateFieldError(key: "weight-\(component.id)", error: nil)
                    updateFieldError(key: "score-\(component.id)", error: nil)
                    store.removeComponent(courseID: course.id, componentID: component.id)
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.bordered)
                .disabled(course.components.count <= 1)
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("Tỷ lệ %")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    NumericDraftField(
                        placeholder: component.weightPlaceholder ?? "0",
                        value: component.weightPercent,
                        minValue: 0,
                        maxValue: 100,
                        accessibilityLabel: "Trọng số của \(component.name)",
                        rangeErrorMessage: { _ in
                            "Trọng số của \"\(component.name)\" phải từ 0% đến 100%."
                        },
                        onValidationChange: { error in
                            updateFieldError(key: "weight-\(component.id)", error: error)
                        }
                    ) { newWeight in
                        store.updateComponentWeight(courseID: course.id, componentID: component.id, weightPercent: newWeight)
                    }
                    .frame(width: 78)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("Điểm")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    NumericDraftField(
                        placeholder: "0 - 10",
                        value: component.score,
                        minValue: 0,
                        maxValue: 10,
                        accessibilityLabel: "Điểm của \(component.name)",
                        rangeErrorMessage: { _ in
                            "Điểm của \"\(component.name)\" phải từ 0 đến 10."
                        },
                        onValidationChange: { error in
                            updateFieldError(key: "score-\(component.id)", error: error)
                        }
                    ) { newScore in
                        store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
                    }
                    .frame(width: 78)
                }
            }
        }
        .padding(14)
    }

    // MARK: - Chế độ Gamify

    private func gamifySection(_ course: Course) -> some View {
        let summary = store.gamifySummary(for: course)
        let quickSteps: [Double] = [-5, -1, 0.5, 1, 5, 10]
        let quickColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack(spacing: 8) {
                Text("Điểm XP & Cộng dồn")
                    .font(.headline)
                Spacer()
                if isEditingGamify {
                    Button("Hủy") {
                        if let gamifyBackup {
                            store.restoreCourseSnapshot(gamifyBackup)
                        }
                        dismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            gamifyBackup = nil
                            isEditingGamify = false
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Xong") {
                        dismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            gamifyBackup = nil
                            isEditingGamify = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button("Chỉnh sửa") {
                        gamifyBackup = course
                        withAnimation(.easeOut(duration: 0.16)) {
                            isEditingGamify = true
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("XP trực tiếp")
                            .font(.headline)
                        Text("Tổng: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    NumericDraftField(
                        placeholder: "0",
                        value: course.gamifyBaseXP,
                        minValue: 0,
                        maxValue: Course.maxXPValue,
                        accessibilityLabel: "XP trực tiếp"
                    ) { newXP in
                        store.setGamifyBaseXP(courseID: course.id, xp: newXP ?? 0)
                    }
                    .frame(width: 104)
                }

                LazyVGrid(columns: quickColumns, spacing: 8) {
                    ForEach(quickSteps, id: \.self) { delta in
                        let absText = GradeFormatter.formatScore(abs(delta), minFractionDigits: 0, maxFractionDigits: 1)
                        let label = delta > 0 ? "+\(absText)" : "-\(absText)"
                        Button {
                            store.adjustGamifyBaseXP(courseID: course.id, delta: delta)
                            xpFeedbackCount += 1
                        } label: {
                            Text(label)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .disabled(delta < 0 ? course.gamifyBaseXP <= 0 : course.gamifyBaseXP >= Course.maxXPValue)
                    }
                }

                if let delta = course.lastGamifyXPDelta {
                    let sign = delta > 0 ? "+" : ""
                    let text = "\(sign)\(GradeFormatter.formatScore(delta, minFractionDigits: 0, maxFractionDigits: 1)) XP"
                    Text("Cập nhật gần nhất: \(text)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(delta > 0 ? Color.green : Color.secondary)
                }
            }
            .padding(DesignTokens.spaceM)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 10) {
                Text("Mục cộng dồn")
                    .font(.headline)

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Tên mục (Lab, Quiz)", text: $newGamifyTitle)
                            .textFieldStyle(.roundedBorder)

                        NumericDraftField(
                            placeholder: "0",
                            value: newGamifyXP,
                            minValue: 0,
                            maxValue: Course.maxXPValue,
                            accessibilityLabel: "XP mục mới"
                        ) { xp in
                            newGamifyXP = xp ?? 0
                        }
                        .frame(width: 76)

                        Button("Thêm") {
                            let clean = newGamifyTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            let title = clean.isEmpty ? "Mục XP #\(course.gamifyItems.count + 1)" : clean
                            store.addGamifyItem(courseID: course.id, title: title, xp: newGamifyXP)
                            newGamifyTitle = ""
                            newGamifyXP = 10
                            xpFeedbackCount += 1
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !course.gamifyItems.isEmpty {
                        Divider()
                        ForEach(course.gamifyItems) { item in
                            HStack(spacing: 8) {
                                TextField(
                                    "Tên mục",
                                    text: Binding(
                                        get: { item.title },
                                        set: { store.updateGamifyItem(courseID: course.id, itemID: item.id, title: $0, xp: item.xp) }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)

                                NumericDraftField(
                                    placeholder: "0",
                                    value: item.xp,
                                    minValue: 0,
                                    maxValue: Course.maxXPValue,
                                    accessibilityLabel: "XP của \(item.title)"
                                ) { newXP in
                                    store.updateGamifyItem(courseID: course.id, itemID: item.id, title: item.title, xp: newXP ?? 0)
                                }
                                .frame(width: 78)

                                Button(role: .destructive) {
                                    store.removeGamifyItem(courseID: course.id, itemID: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(width: 34, height: 34)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Bảng quy đổi Rank")
                        .font(.headline)
                    Spacer()
                    Text("Qua môn: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                let tiers = store.data.gamifyPreset.tiers.sorted { $0.minXP < $1.minXP }
                VStack(spacing: 0) {
                    ForEach(Array(tiers.enumerated()), id: \.element.id) { index, tier in
                        let isCurrent = summary.tier?.id == tier.id
                        let color = Color(hex: tier.colorHex)
                        HStack(spacing: 10) {
                            Circle()
                                .fill(color)
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(tier.title)
                                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                    if isCurrent {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Text("\(tier.xpRangeText) XP")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(tier.gradeRangeText)
                                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(isCurrent ? .primary : .secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(isCurrent ? color.opacity(0.12) : Color.clear)

                        if index < tiers.count - 1 {
                            Divider().padding(.leading, 32)
                        }
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    // MARK: - Thử kịch bản điểm

    private func whatIfSection(_ course: Course) -> some View {
        DisclosureGroup("Thử kịch bản điểm", isExpanded: $showWhatIf) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Chỉ dùng để xem thử, không làm thay đổi điểm thật.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if course.mode == .gamify {
                    gamifyWhatIf(course)
                } else {
                    weightedWhatIf(course)
                }
            }
            .padding(.top, 8)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func weightedWhatIf(_ course: Course) -> some View {
        let simulatedComponents: [GradeComponent] = course.components.map { component in
            var copy = component
            if let sim = simulatedScores[component.id] {
                copy.score = sim
            }
            return copy
        }
        let simSummary = GradeCalculatorEngine.calculateWeighted(
            components: simulatedComponents,
            passingScore: store.data.standardPreset.passingScore,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.accumulatedScore)

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(course.components) { component in
                let value = simulatedScores[component.id] ?? component.score ?? 0
                let isOverridden = simulatedScores[component.id] != nil
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(component.name.isEmpty ? "Đầu điểm" : component.name)
                            .font(.subheadline)
                        Spacer()
                        Text(GradeFormatter.formatScore(value, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.subheadline.weight(isOverridden ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isOverridden ? Color.accentColor : Color.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { value },
                            set: { simulatedScores[component.id] = ($0 * 10).rounded() / 10.0 }
                        ),
                        in: 0...10,
                        step: 0.1
                    )
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dự kiến: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                }
                Spacer()
                if !simulatedScores.isEmpty {
                    Button("Đặt lại") {
                        simulatedScores.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private func gamifyWhatIf(_ course: Course) -> some View {
        let previewXP = min(Course.maxXPValue, max(0, course.totalXP + simulatedExtraXP))
        let simSummary = GradeCalculatorEngine.calculateGamify(
            xp: previewXP,
            preset: store.data.gamifyPreset,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.grade)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cộng thêm XP")
                    .font(.subheadline)
                Spacer()
                Text("+\(GradeFormatter.formatScore(simulatedExtraXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }

            Slider(value: $simulatedExtraXP, in: 0...60, step: 0.5)

            HStack(spacing: 8) {
                ForEach([5.0, 10.0, 20.0], id: \.self) { step in
                    Button("+\(Int(step))") {
                        simulatedExtraXP = min(130, simulatedExtraXP + step)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
                if simulatedExtraXP > 0 {
                    Button("Đặt lại") {
                        simulatedExtraXP = 0
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text("Dự kiến: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) XP, điểm \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                HStack(spacing: 8) {
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                    if let tier = simSummary.tier {
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                            Text(tier.title)
                                .font(.caption)
                        }
                    }
                }
            }
        }
    }

    private func updateFieldError(key: String, error: String?) {
        if let error {
            fieldErrors[key] = error
        } else {
            fieldErrors.removeValue(forKey: key)
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

private struct IOSComponentDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let sourceID = draggingID, sourceID != targetID else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            onMove(sourceID, targetID)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
