import Foundation

public enum CourseFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case incomplete = "Chưa nhập xong"
    case needsAttention = "Cần chú ý"
    case attendanceRisk = "Nguy cơ chuyên cần"
    case gradeA = "Đạt A"
    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .all: return language.pick("Tất cả", "All")
        case .incomplete: return language.pick("Chưa nhập xong", "Incomplete")
        case .needsAttention: return language.pick("Cần chú ý", "Needs attention")
        case .attendanceRisk: return language.pick("Nguy cơ chuyên cần", "Attendance Risk")
        case .gradeA: return language.pick("Đạt A", "Grade A")
        }
    }
}

public enum CourseSortOrder: String, CaseIterable, Identifiable, Sendable {
    case defaultOrder = "Mặc định"
    case scoreDesc = "Điểm cao đến thấp"
    case scoreAsc = "Điểm thấp đến cao"
    case nameAsc = "Tên A đến Z"
    case nameDesc = "Tên Z đến A"
    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .defaultOrder: return "arrow.up.arrow.down"
        case .scoreDesc: return "9.1.arrow.trianglehead.down"
        case .scoreAsc: return "1.9.arrow.trianglehead.down"
        case .nameAsc: return "a.z.arrow.trianglehead.down"
        case .nameDesc: return "z.a.arrow.trianglehead.down"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .defaultOrder: return language.pick("Mặc định", "Default")
        case .scoreDesc: return language.pick("Điểm cao đến thấp", "Score: High to Low")
        case .scoreAsc: return language.pick("Điểm thấp đến cao", "Score: Low to High")
        case .nameAsc: return language.pick("Tên A đến Z", "Name: A to Z")
        case .nameDesc: return language.pick("Tên Z đến A", "Name: Z to A")
        }
    }
}

public struct CourseFormPayload: Sendable {
    public var semesterID: UUID
    public var name: String
    public var code: String
    public var group: String
    public var subGroup: String
    public var credits: Int?
    public var hasLecture: Bool
    public var hasPractice: Bool
    public var lectureLecturer: String
    public var lectureRoom: String
    public var practiceLecturer: String
    public var practiceRoom: String
    public var mode: GradingMode
    public var customComponents: [GradeComponent]?
    public var excludeFromCumulativeGPA: Bool
    public var alias: String?
    public var symbolName: String??
    public var departmentTrackID: String??
    public var startDate: Date??
    public var endDate: Date??
    public var lectureWeekday: Int??
    public var lectureShiftCode: String?
    public var plannedLectureCount: Int?
    public var practiceWeekday: Int??
    public var practiceShiftCode: String?
    public var plannedPracticeCount: Int?
    public var absenceLimitPercent: Double?
    public var excusedAbsencePenaltyWeight: Double?

    public init(semesterID: UUID, name: String, code: String, group: String, subGroup: String,
                credits: Int?, hasLecture: Bool, hasPractice: Bool, lectureLecturer: String,
                lectureRoom: String, practiceLecturer: String, practiceRoom: String,
                mode: GradingMode, customComponents: [GradeComponent]?,
                excludeFromCumulativeGPA: Bool = false,
                alias: String? = nil,
                symbolName: String?? = nil,
                departmentTrackID: String?? = nil,
                startDate: Date?? = nil,
                endDate: Date?? = nil,
                lectureWeekday: Int?? = nil,
                lectureShiftCode: String? = nil,
                plannedLectureCount: Int? = nil,
                practiceWeekday: Int?? = nil,
                practiceShiftCode: String? = nil,
                plannedPracticeCount: Int? = nil,
                absenceLimitPercent: Double? = nil,
                excusedAbsencePenaltyWeight: Double? = nil) {
        self.semesterID = semesterID; self.name = name; self.code = code
        self.group = group; self.subGroup = subGroup; self.credits = credits
        self.hasLecture = hasLecture; self.hasPractice = hasPractice
        self.lectureLecturer = lectureLecturer; self.lectureRoom = lectureRoom
        self.practiceLecturer = practiceLecturer; self.practiceRoom = practiceRoom
        self.mode = mode; self.customComponents = customComponents
        self.excludeFromCumulativeGPA = excludeFromCumulativeGPA
        self.alias = alias
        self.symbolName = symbolName
        self.departmentTrackID = departmentTrackID
        self.startDate = startDate
        self.endDate = endDate
        self.lectureWeekday = lectureWeekday
        self.lectureShiftCode = lectureShiftCode
        self.plannedLectureCount = plannedLectureCount
        self.practiceWeekday = practiceWeekday
        self.practiceShiftCode = practiceShiftCode
        self.plannedPracticeCount = plannedPracticeCount
        self.absenceLimitPercent = absenceLimitPercent
        self.excusedAbsencePenaltyWeight = excusedAbsencePenaltyWeight
    }
}

public extension GradeFormatter {
    static func componentSummaryLine(for course: Course) -> String {
        course.components.map { component in
            let score = component.score.map { formatScore($0, minFractionDigits: 0, maxFractionDigits: 2) } ?? "-"
            return "\(shortComponentLabel(component.name)) \(score)"
        }.joined(separator: "  ")
    }

    static func formatClassSummary(lecturer: String?, room: String?) -> String? {
        let name = lecturer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let room = room?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty { return room.isEmpty ? nil : room }
        return room.isEmpty ? name : "\(name) (\(room))"
    }
}

public extension GradeStore {
    func filteredAndSortedCourses(in semester: Semester, filter: CourseFilter,
                                  sortOrder: CourseSortOrder, searchQuery: String = "") -> [Course] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        func score(_ course: Course) -> Double {
            course.mode == .gamify ? gamifySummary(for: course).grade : weightedSummary(for: course).accumulatedScore
        }
        let courses = semester.courses.filter { course in
            guard query.isEmpty || course.name.localizedCaseInsensitiveContains(query)
                    || course.code.localizedCaseInsensitiveContains(query)
                    || course.alias.localizedCaseInsensitiveContains(query)
                    || course.events.contains(where: { $0.title.localizedCaseInsensitiveContains(query) }) else { return false }
            switch filter {
            case .all: return true
            case .incomplete:
                if course.mode == .gamify { return !course.isGamifyCompleted }
                let summary = weightedSummary(for: course)
                return !(summary.isWeightComplete && summary.allComponentsEntered)
            case .needsAttention:
                if course.mode == .gamify { return course.totalXP < data.gamifyPreset.passingXP }
                let summary = weightedSummary(for: course)
                return summary.isPassingImpossible || summary.letterGrade?.isPassing == false
                    || (summary.enteredCount > 0 && summary.accumulatedScore + 0.0001 < data.standardPreset.passingScore)
            case .attendanceRisk:
                return !isCourseFinalized(course) && attendanceSummary(for: course, semester: semester).health.isWarning
            case .gradeA:
                return score(course) + 0.0001 >= data.standardPreset.gradeATargetScore
            }
        }
        switch sortOrder {
        case .defaultOrder: return courses
        case .scoreDesc: return courses.sorted { score($0) > score($1) }
        case .scoreAsc: return courses.sorted { score($0) < score($1) }
        case .nameAsc: return courses.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDesc: return courses.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        }
    }

    /// Trả về `true` khi môn học đã chốt kết quả cuối cùng ("Đã hoàn tất" hoặc "Chưa đạt").
    func isCourseFinalized(_ course: Course) -> Bool {
        GradeCalculatorEngine.isCourseFinalized(course, standardPreset: data.standardPreset)
    }

    @discardableResult
    func addCourse(_ payload: CourseFormPayload) -> Course? {
        addCourse(toSemesterID: payload.semesterID, name: payload.name, code: payload.code,
                  group: payload.group, subGroup: payload.subGroup, hasLecture: payload.hasLecture,
                  hasPractice: payload.hasPractice, lectureLecturer: payload.lectureLecturer,
                  lectureRoom: payload.lectureRoom, practiceLecturer: payload.practiceLecturer,
                  practiceRoom: payload.practiceRoom, mode: payload.mode,
                  customComponents: payload.customComponents, credits: payload.credits,
                  excludeFromCumulativeGPA: payload.excludeFromCumulativeGPA,
                  alias: payload.alias ?? "",
                  symbolName: payload.symbolName ?? nil,
                  departmentTrackID: payload.departmentTrackID ?? nil,
                  startDate: payload.startDate ?? nil,
                  endDate: payload.endDate ?? nil,
                  lectureWeekday: payload.lectureWeekday ?? nil,
                  lectureShiftCode: payload.lectureShiftCode ?? "",
                  plannedLectureCount: payload.plannedLectureCount ?? 0,
                  practiceWeekday: payload.practiceWeekday ?? nil,
                  practiceShiftCode: payload.practiceShiftCode ?? "",
                  plannedPracticeCount: payload.plannedPracticeCount ?? 0,
                  absenceLimitPercent: payload.absenceLimitPercent ?? 20,
                  excusedAbsencePenaltyWeight: payload.excusedAbsencePenaltyWeight ?? 0)
    }

    func updateCourseFromForm(courseID: UUID, payload: CourseFormPayload) {
        updateCourseFromForm(courseID: courseID, name: payload.name, code: payload.code,
            group: payload.group, subGroup: payload.subGroup, hasLecture: payload.hasLecture,
            hasPractice: payload.hasPractice, lectureLecturer: payload.lectureLecturer,
            lectureRoom: payload.lectureRoom, practiceLecturer: payload.practiceLecturer,
            practiceRoom: payload.practiceRoom, mode: payload.mode,
            customComponents: payload.customComponents, credits: payload.credits,
            excludeFromCumulativeGPA: payload.excludeFromCumulativeGPA,
            alias: payload.alias,
            symbolName: payload.symbolName,
            departmentTrackID: payload.departmentTrackID,
            startDate: payload.startDate,
            endDate: payload.endDate,
            lectureWeekday: payload.lectureWeekday,
            lectureShiftCode: payload.lectureShiftCode,
            plannedLectureCount: payload.plannedLectureCount,
            practiceWeekday: payload.practiceWeekday,
            practiceShiftCode: payload.practiceShiftCode,
            plannedPracticeCount: payload.plannedPracticeCount,
            absenceLimitPercent: payload.absenceLimitPercent,
            excusedAbsencePenaltyWeight: payload.excusedAbsencePenaltyWeight)
    }
}

public extension Course {
    /// Tự động gợi ý Alias từ 3 ký tự cuối của mã môn học (in hoa).
    static func suggestedAlias(fromCode code: String) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return "" }
        return String(trimmed.suffix(3)).uppercased()
    }
}

public enum CourseSymbolCategory: String, CaseIterable, Identifiable, Sendable {
    case tech
    case mathScience
    case businessSociety
    case languageCreative
    case sportsHealth
    case other

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .tech: return language.pick("CNTT & Kỹ thuật", "Tech & Engineering")
        case .mathScience: return language.pick("Toán & Khoa học", "Math & Science")
        case .businessSociety: return language.pick("Kinh doanh & Xã hội", "Business & Society")
        case .languageCreative: return language.pick("Ngôn ngữ & Sáng tạo", "Language & Design")
        case .sportsHealth: return language.pick("Thể chất & Sức khỏe", "Sports & Health")
        case .other: return language.pick("Khác", "Other")
        }
    }
}

public enum CourseSymbolSource: String, CaseIterable, Identifiable, Sendable {
    case all
    case sfGiant
    case system

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .all: return language.pick("Tất cả", "All")
        case .sfGiant: return "SF Giant"
        case .system: return language.pick("Hệ thống", "System")
        }
    }
}

public struct CourseSymbolOption: Identifiable, Equatable, Sendable {
    public let symbolName: String
    public let category: CourseSymbolCategory
    public let keywords: [String]
    public let isSFGiant: Bool

    public var id: String { symbolName }

    public init(symbolName: String, category: CourseSymbolCategory, keywords: [String], isSFGiant: Bool = false) {
        self.symbolName = symbolName
        self.category = category
        self.keywords = keywords
        self.isSFGiant = isSFGiant
    }

    public func matchesSource(_ source: CourseSymbolSource) -> Bool {
        switch source {
        case .all: return true
        case .sfGiant: return isSFGiant
        case .system: return !isSFGiant
        }
    }
}

public enum CourseSymbolCatalog: Sendable {
    public static let defaultSymbol = "book.closed"

    public static let options: [CourseSymbolOption] = [
        // CNTT & Kỹ thuật (SF Giant)
        CourseSymbolOption(symbolName: "circuitboard", category: .tech, keywords: ["embedded", "hardware", "nhúng", "mạch", "61fit2esy"], isSFGiant: true),
        CourseSymbolOption(symbolName: "network.nodes", category: .tech, keywords: ["network", "mạng", "graph", "node", "61fit2cne"], isSFGiant: true),
        CourseSymbolOption(symbolName: "hexagon.connections", category: .tech, keywords: ["distributed", "microservice", "phân tán"], isSFGiant: true),
        CourseSymbolOption(symbolName: "square.3.hierarchy", category: .tech, keywords: ["system design", "thiết kế hệ thống", "architecture", "61fit3isd"], isSFGiant: true),
        CourseSymbolOption(symbolName: "circle.2.hierarchy", category: .tech, keywords: ["database", "er", "cơ sở dữ liệu", "61fit3dbs"], isSFGiant: true),
        CourseSymbolOption(symbolName: "folder.3.hierarchy", category: .tech, keywords: ["enterprise", "erp", "hệ thống thông tin doanh nghiệp"], isSFGiant: true),
        CourseSymbolOption(symbolName: "branch", category: .tech, keywords: ["git", "programming 2", "workflow", "lập trình 2", "61fit2pr2"], isSFGiant: true),
        CourseSymbolOption(symbolName: "point.3.branch.split", category: .tech, keywords: ["algorithm", "branching", "thuật toán", "dsa"], isSFGiant: true),
        CourseSymbolOption(symbolName: "binary", category: .tech, keywords: ["principles of computer", "nguyên lý máy tính", "nhị phân", "61fit2pco"], isSFGiant: true),
        CourseSymbolOption(symbolName: "brackets", category: .tech, keywords: ["programming", "syntax", "code", "lập trình", "61fit2pr1"], isSFGiant: true),
        CourseSymbolOption(symbolName: "gpu", category: .tech, keywords: ["graphics", "đồ họa máy tính", "gpu", "61fit3cgr"], isSFGiant: true),
        CourseSymbolOption(symbolName: "cube.hologram", category: .tech, keywords: ["3d", "ar", "vr", "đồ họa"], isSFGiant: true),
        CourseSymbolOption(symbolName: "ai.brain", category: .tech, keywords: ["ai", "trí tuệ nhân tạo", "machine learning"], isSFGiant: true),
        CourseSymbolOption(symbolName: "brain.half.circuit", category: .tech, keywords: ["ai", "cognitive", "hci", "nhận thức"], isSFGiant: true),
        CourseSymbolOption(symbolName: "cpu.and.hierarchy", category: .tech, keywords: ["operating system", "hệ điều hành", "process", "61fit2pop"], isSFGiant: true),
        CourseSymbolOption(symbolName: "brickwall.flame", category: .tech, keywords: ["firewall", "network security", "an ninh mạng", "61fit3nse"], isSFGiant: true),
        CourseSymbolOption(symbolName: "key.and.binary", category: .tech, keywords: ["cryptography", "security", "mật mã", "bảo mật"], isSFGiant: true),
        CourseSymbolOption(symbolName: "webhook", category: .tech, keywords: ["web", "api", "lập trình web", "61fit3wpr"], isSFGiant: true),
        CourseSymbolOption(symbolName: "list.tree", category: .tech, keywords: ["tree", "dsa", "cấu trúc dữ liệu", "dom", "61fit2dsa"], isSFGiant: true),
        CourseSymbolOption(symbolName: "artboard", category: .tech, keywords: ["ui", "ux", "hci", "giao diện"], isSFGiant: true),
        CourseSymbolOption(symbolName: "blueprint", category: .tech, keywords: ["system analysis and design", "phân tích thiết kế hệ thống", "sad", "61fit3sad"], isSFGiant: true),
        CourseSymbolOption(symbolName: "doc.2.tree", category: .tech, keywords: ["requirement", "req", "phân tích yêu cầu", "61fit3req"], isSFGiant: true),
        CourseSymbolOption(symbolName: "coffeebeans", category: .tech, keywords: ["java", "jsd", "phát triển phần mềm java", "61fit3jsd"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chevron.left.forwardslash.chevron.right.head.profile", category: .tech, keywords: ["coding", "developer", "lập trình", "tư duy"], isSFGiant: true),
        CourseSymbolOption(symbolName: "camera.movie", category: .tech, keywords: ["multimedia", "đa phương tiện", "mul", "61fit3mul"], isSFGiant: true),
        CourseSymbolOption(symbolName: "waveform.and.text", category: .tech, keywords: ["multimedia", "audio", "đa phương tiện"], isSFGiant: true),
        CourseSymbolOption(symbolName: "tower.transmission", category: .tech, keywords: ["network administration", "quản trị mạng", "nad", "61fit3nad"], isSFGiant: true),
        CourseSymbolOption(symbolName: "cube.connected", category: .tech, keywords: ["distributed systems", "hệ thống phân tán", "dsy", "61fit3dsy"], isSFGiant: true),
        CourseSymbolOption(symbolName: "pickaxe", category: .tech, keywords: ["big data mining", "khai phá dữ liệu", "bdm", "61fit3bdm"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.network", category: .tech, keywords: ["data mining", "clustering", "khai phá dữ liệu"], isSFGiant: true),
        CourseSymbolOption(symbolName: "tablecells.split", category: .tech, keywords: ["database administration", "hệ quản trị cơ sở dữ liệu", "dba", "sql", "61fit3dba"], isSFGiant: true),
        CourseSymbolOption(symbolName: "key.security", category: .tech, keywords: ["information security", "an toàn thông tin", "iis", "61fit2iis"], isSFGiant: true),
        CourseSymbolOption(symbolName: "hand.point.up.and.arrow.left.and.right", category: .tech, keywords: ["hci", "human computer interaction", "tương tác người máy", "61fit3hci"], isSFGiant: true),
        CourseSymbolOption(symbolName: "photo.square.stack", category: .tech, keywords: ["image processing", "xử lý ảnh", "ipr", "61fit4ipr"], isSFGiant: true),
        CourseSymbolOption(symbolName: "squareshape.controlhandles", category: .tech, keywords: ["recognition", "vision", "nhận dạng ảnh"], isSFGiant: true),
        CourseSymbolOption(symbolName: "cpu.brain", category: .tech, keywords: ["machine learning", "học máy", "mla", "61fit4mla"], isSFGiant: true),
        CourseSymbolOption(symbolName: "brain.half.circuit.connected", category: .tech, keywords: ["artificial intelligence", "trí tuệ nhân tạo", "ain", "61fit2ain"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.dots.and.line.axis", category: .tech, keywords: ["machine learning", "regression", "hồi quy", "học máy"], isSFGiant: true),
        CourseSymbolOption(symbolName: "exclamationmark.lightbulb", category: .tech, keywords: ["special subject", "chuyên đề", "ss1", "61fit3ss1"], isSFGiant: true),
        CourseSymbolOption(symbolName: "telescope", category: .tech, keywords: ["advanced topics", "chủ đề mới", "ati", "61fit4ati"], isSFGiant: true),

        // CNTT & Kỹ thuật (Hệ thống)
        CourseSymbolOption(symbolName: "chevron.left.forwardslash.chevron.right", category: .tech, keywords: ["code", "programming", "software", "web", "java", "python", "lập trình"]),
        CourseSymbolOption(symbolName: "curlybraces", category: .tech, keywords: ["code", "json", "syntax", "algorithm", "lập trình"]),
        CourseSymbolOption(symbolName: "terminal", category: .tech, keywords: ["linux", "os", "shell", "command", "hệ điều hành"]),
        CourseSymbolOption(symbolName: "cpu", category: .tech, keywords: ["architecture", "system", "ai", "hardware", "hệ thống", "vi xử lý"]),
        CourseSymbolOption(symbolName: "memorychip", category: .tech, keywords: ["ram", "memory", "embedded", "hardware", "phần cứng"]),
        CourseSymbolOption(symbolName: "network", category: .tech, keywords: ["network", "mạng", "internet", "protocol"]),
        CourseSymbolOption(symbolName: "wifi", category: .tech, keywords: ["wireless", "network", "mạng không dây"]),
        CourseSymbolOption(symbolName: "antenna.radiowaves.left.and.right", category: .tech, keywords: ["signal", "iot", "telecom", "viễn thông"]),
        CourseSymbolOption(symbolName: "cylinder.split.1x2", category: .tech, keywords: ["database", "sql", "data", "cơ sở dữ liệu", "dữ liệu"]),
        CourseSymbolOption(symbolName: "server.rack", category: .tech, keywords: ["server", "cloud", "enterprise", "distributed", "máy chủ"]),
        CourseSymbolOption(symbolName: "externaldrive", category: .tech, keywords: ["storage", "disk", "data", "lưu trữ"]),
        CourseSymbolOption(symbolName: "cloud", category: .tech, keywords: ["cloud", "đám mây", "saas"]),
        CourseSymbolOption(symbolName: "globe", category: .tech, keywords: ["web", "internet", "global", "quốc tế"]),
        CourseSymbolOption(symbolName: "lock.shield", category: .tech, keywords: ["security", "crypto", "an toàn", "bảo mật"]),
        CourseSymbolOption(symbolName: "key", category: .tech, keywords: ["auth", "encryption", "mã hóa", "bảo mật"]),
        CourseSymbolOption(symbolName: "cube", category: .tech, keywords: ["graphics", "3d", "đồ họa", "model"]),
        CourseSymbolOption(symbolName: "cube.transparent", category: .tech, keywords: ["3d", "ar", "vr", "simulation", "mô phỏng"]),
        CourseSymbolOption(symbolName: "point.3.connected.trianglepath.dotted", category: .tech, keywords: ["graph", "node", "ai", "neural", "đồ thị"]),
        CourseSymbolOption(symbolName: "square.grid.3x3.topleft.filled", category: .tech, keywords: ["matrix", "architecture", "ui", "layout", "hệ thống"]),
        CourseSymbolOption(symbolName: "ladybug", category: .tech, keywords: ["debug", "testing", "qa", "kiểm thử"]),
        CourseSymbolOption(symbolName: "wrench.and.screwdriver", category: .tech, keywords: ["engineering", "maintenance", "tools", "kỹ thuật"]),
        CourseSymbolOption(symbolName: "gearshape.2", category: .tech, keywords: ["automation", "devops", "config", "cấu hình"]),
        CourseSymbolOption(symbolName: "hammer", category: .tech, keywords: ["build", "compile", "biên dịch"]),
        CourseSymbolOption(symbolName: "desktopcomputer", category: .tech, keywords: ["desktop", "computer", "máy tính"]),
        CourseSymbolOption(symbolName: "laptopcomputer", category: .tech, keywords: ["laptop", "coding", "máy tính"]),
        CourseSymbolOption(symbolName: "iphone", category: .tech, keywords: ["mobile", "ios", "app", "di động"]),
        CourseSymbolOption(symbolName: "ipad", category: .tech, keywords: ["tablet", "ui", "app"]),
        CourseSymbolOption(symbolName: "qrcode", category: .tech, keywords: ["qr", "scan", "mã"]),
        CourseSymbolOption(symbolName: "link", category: .tech, keywords: ["api", "url", "integration", "liên kết"]),
        CourseSymbolOption(symbolName: "bolt.horizontal", category: .tech, keywords: ["fast", "stream", "socket", "hiệu năng"]),

        // Toán & Khoa học (SF Giant)
        CourseSymbolOption(symbolName: "equation.on.board", category: .mathScience, keywords: ["calculus", "toán cao cấp", "giải tích", "61fit2cal"], isSFGiant: true),
        CourseSymbolOption(symbolName: "matrix", category: .mathScience, keywords: ["discrete math", "toán rời rạc", "ma trận", "61fit2dma"], isSFGiant: true),
        CourseSymbolOption(symbolName: "x.squared", category: .mathScience, keywords: ["algebra", "equation", "đại số"], isSFGiant: true),
        CourseSymbolOption(symbolName: "x.brackets", category: .mathScience, keywords: ["discrete", "set", "tập hợp", "toán rời rạc"], isSFGiant: true),
        CourseSymbolOption(symbolName: "abacus", category: .mathScience, keywords: ["arithmetic", "toán cơ sở", "số học"], isSFGiant: true),
        CourseSymbolOption(symbolName: "parabola.and.axis", category: .mathScience, keywords: ["function", "calculus", "đồ thị hàm số"], isSFGiant: true),
        CourseSymbolOption(symbolName: "axis.2d", category: .mathScience, keywords: ["geometry", "hình học giải tích"], isSFGiant: true),
        CourseSymbolOption(symbolName: "approximatelyequal", category: .mathScience, keywords: ["numerical", "xấp xỉ", "thống kê"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.histogram", category: .mathScience, keywords: ["probability", "statistics", "xác suất thống kê", "61fit2pst"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.bar.and.line", category: .mathScience, keywords: ["analytics", "phân tích dữ liệu"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.bubble", category: .mathScience, keywords: ["data science", "khoa học dữ liệu"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.radar", category: .mathScience, keywords: ["evaluation", "radar", "đánh giá"], isSFGiant: true),
        CourseSymbolOption(symbolName: "microscope", category: .mathScience, keywords: ["scientific research", "nghiên cứu khoa học", "res", "61fit2res"], isSFGiant: true),
        CourseSymbolOption(symbolName: "dna", category: .mathScience, keywords: ["biology", "bioinformatics", "sinh học"], isSFGiant: true),
        CourseSymbolOption(symbolName: "molecule", category: .mathScience, keywords: ["chemistry", "hóa học", "phân tử"], isSFGiant: true),
        CourseSymbolOption(symbolName: "prism.light", category: .mathScience, keywords: ["physics", "optics", "vật lý", "quang học"], isSFGiant: true),

        // Toán & Khoa học (Hệ thống)
        CourseSymbolOption(symbolName: "function", category: .mathScience, keywords: ["math", "calculus", "algebra", "discrete", "toán", "giải tích", "rời rạc"]),
        CourseSymbolOption(symbolName: "x.squareroot", category: .mathScience, keywords: ["equation", "linear", "matrix", "đại số", "căn bậc"]),
        CourseSymbolOption(symbolName: "sum", category: .mathScience, keywords: ["sigma", "series", "calculus", "tổng", "chuỗi"]),
        CourseSymbolOption(symbolName: "percent", category: .mathScience, keywords: ["probability", "ratio", "finance", "xác suất", "phần trăm"]),
        CourseSymbolOption(symbolName: "number", category: .mathScience, keywords: ["number theory", "discrete", "số học"]),
        CourseSymbolOption(symbolName: "plus.forwardslash.minus", category: .mathScience, keywords: ["arithmetic", "logic", "toán"]),
        CourseSymbolOption(symbolName: "chart.bar.xaxis", category: .mathScience, keywords: ["statistics", "probability", "analytics", "xác suất", "thống kê"]),
        CourseSymbolOption(symbolName: "chart.xyaxis.line", category: .mathScience, keywords: ["regression", "graph", "trend", "đồ thị", "hàm số"]),
        CourseSymbolOption(symbolName: "chart.pie", category: .mathScience, keywords: ["data", "statistics", "biểu đồ"]),
        CourseSymbolOption(symbolName: "angle", category: .mathScience, keywords: ["geometry", "trigonometry", "hình học", "góc"]),
        CourseSymbolOption(symbolName: "ruler", category: .mathScience, keywords: ["measurement", "geometry", "đo lường"]),
        CourseSymbolOption(symbolName: "compass.drawing", category: .mathScience, keywords: ["geometry", "engineering", "hình học", "vẽ kỹ thuật"]),
        CourseSymbolOption(symbolName: "atom", category: .mathScience, keywords: ["physics", "science", "vật lý", "khoa học"]),
        CourseSymbolOption(symbolName: "flask", category: .mathScience, keywords: ["chemistry", "lab", "hóa", "thí nghiệm"]),
        CourseSymbolOption(symbolName: "testtube.2", category: .mathScience, keywords: ["experiment", "bio", "chem", "phòng thí nghiệm"]),
        CourseSymbolOption(symbolName: "waveform.path.ecg", category: .mathScience, keywords: ["signal", "biology", "sinh", "tín hiệu"]),
        CourseSymbolOption(symbolName: "waveform", category: .mathScience, keywords: ["frequency", "dsp", "âm thanh", "sóng"]),
        CourseSymbolOption(symbolName: "scope", category: .mathScience, keywords: ["research", "optics", "quang học", "nghiên cứu"]),
        CourseSymbolOption(symbolName: "leaf", category: .mathScience, keywords: ["biology", "environment", "môi trường", "sinh học"]),
        CourseSymbolOption(symbolName: "bolt", category: .mathScience, keywords: ["electricity", "physics", "điện", "năng lượng"]),
        CourseSymbolOption(symbolName: "flame", category: .mathScience, keywords: ["thermodynamics", "energy", "nhiệt"]),
        CourseSymbolOption(symbolName: "drop", category: .mathScience, keywords: ["fluid", "chemistry", "chất lỏng"]),
        CourseSymbolOption(symbolName: "sun.max", category: .mathScience, keywords: ["astronomy", "solar", "thiên văn"]),
        CourseSymbolOption(symbolName: "moon.stars", category: .mathScience, keywords: ["space", "astronomy", "vũ trụ"]),

        // Kinh doanh & Xã hội (SF Giant)
        CourseSymbolOption(symbolName: "gavel", category: .businessSociety, keywords: ["law", "ethics", "pháp luật", "đạo đức", "61pml2gel", "61fit4pit"], isSFGiant: true),
        CourseSymbolOption(symbolName: "building.shield", category: .businessSociety, keywords: ["defense", "quốc phòng", "an ninh", "61nde1nds"], isSFGiant: true),
        CourseSymbolOption(symbolName: "university", category: .businessSociety, keywords: ["university", "academic", "đại cương"], isSFGiant: true),
        CourseSymbolOption(symbolName: "coins.stacked", category: .businessSociety, keywords: ["political economy", "kinh tế chính trị", "finance", "61pml1poe"], isSFGiant: true),
        CourseSymbolOption(symbolName: "banknote.arrow.trianglehead.left.arrow.trianglehead.right", category: .businessSociety, keywords: ["e-business", "e-commerce", "kinh doanh điện tử", "61fit3ebu"], isSFGiant: true),
        CourseSymbolOption(symbolName: "factory", category: .businessSociety, keywords: ["economics", "production", "kinh tế", "sản xuất"], isSFGiant: true),
        CourseSymbolOption(symbolName: "handshake", category: .businessSociety, keywords: ["ethics", "management", "hợp tác", "đàm phán"], isSFGiant: true),
        CourseSymbolOption(symbolName: "piggybank", category: .businessSociety, keywords: ["finance", "accounting", "tài chính"], isSFGiant: true),
        CourseSymbolOption(symbolName: "safe", category: .businessSociety, keywords: ["audit", "risk", "kiểm toán", "rủi ro"], isSFGiant: true),
        CourseSymbolOption(symbolName: "lectern", category: .businessSociety, keywords: ["presentation", "politics", "thuyết trình", "chính trị"], isSFGiant: true),
        CourseSymbolOption(symbolName: "person.2.hierarchy", category: .businessSociety, keywords: ["organization", "hr", "quản trị nhân sự"], isSFGiant: true),
        CourseSymbolOption(symbolName: "certificate", category: .businessSociety, keywords: ["thesis", "certificate", "chứng chỉ", "khóa luận"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chart.gantt.axis", category: .businessSociety, keywords: ["project management", "quản lý dự án", "prm", "61fit2prm"], isSFGiant: true),
        CourseSymbolOption(symbolName: "spaceship.and.lines.vertical", category: .businessSociety, keywords: ["entrepreneurship", "startup", "khởi nghiệp", "enp", "61fit4enp"], isSFGiant: true),
        CourseSymbolOption(symbolName: "seedling", category: .businessSociety, keywords: ["startup", "khởi nghiệp", "ươm mầm"], isSFGiant: true),
        CourseSymbolOption(symbolName: "shirt.tie", category: .businessSociety, keywords: ["internship", "thực tập tốt nghiệp", "int", "61fit4int"], isSFGiant: true),
        CourseSymbolOption(symbolName: "chair.office", category: .businessSociety, keywords: ["internship", "office", "thực tập doanh nghiệp"], isSFGiant: true),
        CourseSymbolOption(symbolName: "torch", category: .businessSociety, keywords: ["tư tưởng hồ chí minh", "hcm", "61pml3hcm"], isSFGiant: true),
        CourseSymbolOption(symbolName: "star.banner", category: .businessSociety, keywords: ["chủ nghĩa xã hội", "scs", "chính trị", "61pml2scs"], isSFGiant: true),

        // Kinh doanh & Xã hội (Hệ thống)
        CourseSymbolOption(symbolName: "briefcase", category: .businessSociety, keywords: ["business", "e-business", "management", "kinh doanh", "quản trị"]),
        CourseSymbolOption(symbolName: "building.2", category: .businessSociety, keywords: ["enterprise", "organization", "doanh nghiệp"]),
        CourseSymbolOption(symbolName: "building.columns", category: .businessSociety, keywords: ["law", "banking", "state", "ngân hàng", "hành chính"]),
        CourseSymbolOption(symbolName: "banknote", category: .businessSociety, keywords: ["economics", "finance", "kinh tế", "tài chính"]),
        CourseSymbolOption(symbolName: "creditcard", category: .businessSociety, keywords: ["payment", "fintech", "e-commerce", "thanh toán"]),
        CourseSymbolOption(symbolName: "dollarsign.circle", category: .businessSociety, keywords: ["accounting", "finance", "kế toán", "tiền tệ"]),
        CourseSymbolOption(symbolName: "chart.line.uptrend.xyaxis", category: .businessSociety, keywords: ["growth", "investment", "trading", "tăng trưởng", "đầu tư"]),
        CourseSymbolOption(symbolName: "cart", category: .businessSociety, keywords: ["e-commerce", "retail", "thương mại điện tử"]),
        CourseSymbolOption(symbolName: "bag", category: .businessSociety, keywords: ["commerce", "consumer", "bán lẻ"]),
        CourseSymbolOption(symbolName: "shippingbox", category: .businessSociety, keywords: ["logistics", "supply chain", "chuỗi cung ứng"]),
        CourseSymbolOption(symbolName: "scale.3d", category: .businessSociety, keywords: ["ethics", "law", "justice", "đạo đức", "pháp luật", "luật"]),
        CourseSymbolOption(symbolName: "scroll", category: .businessSociety, keywords: ["history", "philosophy", "politics", "lịch sử", "triết", "tư tưởng", "đảng"]),
        CourseSymbolOption(symbolName: "newspaper", category: .businessSociety, keywords: ["journalism", "current affairs", "báo chí", "xã hội"]),
        CourseSymbolOption(symbolName: "person.3", category: .businessSociety, keywords: ["teamwork", "hr", "society", "nhân sự", "nhóm"]),
        CourseSymbolOption(symbolName: "person.2", category: .businessSociety, keywords: ["collaboration", "crm", "khách hàng", "đối tác"]),
        CourseSymbolOption(symbolName: "person.text.rectangle", category: .businessSociety, keywords: ["hr", "management", "hồ sơ"]),
        CourseSymbolOption(symbolName: "megaphone", category: .businessSociety, keywords: ["marketing", "pr", "media", "truyền thông"]),
        CourseSymbolOption(symbolName: "signature", category: .businessSociety, keywords: ["contract", "agreement", "hợp đồng"]),
        CourseSymbolOption(symbolName: "flag", category: .businessSociety, keywords: ["politics", "diplomacy", "chính trị", "quốc phòng"]),
        CourseSymbolOption(symbolName: "map", category: .businessSociety, keywords: ["geography", "tourism", "địa lý", "du lịch"]),
        CourseSymbolOption(symbolName: "airplane", category: .businessSociety, keywords: ["international", "tourism", "logistics", "quốc tế"]),

        // Ngôn ngữ & Sáng tạo (SF Giant)
        CourseSymbolOption(symbolName: "book.and.wifi", category: .languageCreative, keywords: ["học tập trực tuyến", "môi trường số", "itec102"], isSFGiant: true),
        CourseSymbolOption(symbolName: "book.closed.aged", category: .languageCreative, keywords: ["triết học", "lịch sử đảng", "lịch sử", "61pml1pml", "61pml2hvc"], isSFGiant: true),
        CourseSymbolOption(symbolName: "quill", category: .languageCreative, keywords: ["literature", "philosophy", "văn học", "triết"], isSFGiant: true),
        CourseSymbolOption(symbolName: "character.wen.text.justify", category: .languageCreative, keywords: ["english", "tiếng anh", "b1", "b2", "61esp1b1a", "61esp1b2a"], isSFGiant: true),
        CourseSymbolOption(symbolName: "book.eyeglasses", category: .languageCreative, keywords: ["kỹ năng thông tin", "đọc hiểu", "lib5101"], isSFGiant: true),
        CourseSymbolOption(symbolName: "bookshelf", category: .languageCreative, keywords: ["thư viện", "library", "lib5100"], isSFGiant: true),
        CourseSymbolOption(symbolName: "pen.fountain", category: .languageCreative, keywords: ["writing", "viết học thuật", "essay"], isSFGiant: true),
        CourseSymbolOption(symbolName: "beziercurve.mirror", category: .languageCreative, keywords: ["design", "vector", "ui", "ux", "đồ họa"], isSFGiant: true),

        // Ngôn ngữ & Sáng tạo (Hệ thống)
        CourseSymbolOption(symbolName: "character.book.closed", category: .languageCreative, keywords: ["english", "language", "tiếng anh", "ngoại ngữ", "hán", "nhật"]),
        CourseSymbolOption(symbolName: "text.book.closed", category: .languageCreative, keywords: ["literature", "reading", "văn học", "đọc"]),
        CourseSymbolOption(symbolName: "book", category: .languageCreative, keywords: ["reading", "grammar", "ngữ pháp"]),
        CourseSymbolOption(symbolName: "books.vertical", category: .languageCreative, keywords: ["library", "research", "thư viện", "tổng hợp"]),
        CourseSymbolOption(symbolName: "text.quote", category: .languageCreative, keywords: ["citation", "literature", "trích dẫn"]),
        CourseSymbolOption(symbolName: "character.bubble", category: .languageCreative, keywords: ["translation", "phonetics", "dịch thuật", "ngôn ngữ"]),
        CourseSymbolOption(symbolName: "bubble.left.and.bubble.right", category: .languageCreative, keywords: ["speaking", "debate", "giao tiếp", "thảo luận"]),
        CourseSymbolOption(symbolName: "quote.bubble", category: .languageCreative, keywords: ["presentation", "speech", "thuyết trình"]),
        CourseSymbolOption(symbolName: "pencil.and.outline", category: .languageCreative, keywords: ["writing", "essay", "viết", "soạn thảo"]),
        CourseSymbolOption(symbolName: "highlighter", category: .languageCreative, keywords: ["notes", "review", "ghi chú"]),
        CourseSymbolOption(symbolName: "paintbrush", category: .languageCreative, keywords: ["design", "ui", "ux", "art", "thiết kế", "mỹ thuật"]),
        CourseSymbolOption(symbolName: "paintpalette", category: .languageCreative, keywords: ["color", "art", "hội họa", "màu sắc"]),
        CourseSymbolOption(symbolName: "swatchpalette", category: .languageCreative, keywords: ["ui", "ux", "brand", "bảng màu"]),
        CourseSymbolOption(symbolName: "wand.and.stars", category: .languageCreative, keywords: ["creative", "effects", "sáng tạo"]),
        CourseSymbolOption(symbolName: "scissors", category: .languageCreative, keywords: ["editing", "craft", "biên tập"]),
        CourseSymbolOption(symbolName: "photo", category: .languageCreative, keywords: ["image", "photography", "nhiếp ảnh"]),
        CourseSymbolOption(symbolName: "camera", category: .languageCreative, keywords: ["photography", "media", "quay chụp"]),
        CourseSymbolOption(symbolName: "video", category: .languageCreative, keywords: ["film", "multimedia", "video"]),
        CourseSymbolOption(symbolName: "film", category: .languageCreative, keywords: ["cinema", "animation", "điện ảnh"]),
        CourseSymbolOption(symbolName: "music.note", category: .languageCreative, keywords: ["music", "âm nhạc"]),
        CourseSymbolOption(symbolName: "headphones", category: .languageCreative, keywords: ["listening", "audio", "nghe"]),
        CourseSymbolOption(symbolName: "mic", category: .languageCreative, keywords: ["speaking", "podcast", "phát âm"]),
        CourseSymbolOption(symbolName: "theatermasks", category: .languageCreative, keywords: ["drama", "culture", "văn hóa", "nghệ thuật"]),

        // Thể chất & Sức khỏe (SF Giant)
        CourseSymbolOption(symbolName: "shuttlecock", category: .sportsHealth, keywords: ["badminton", "cầu lông"], isSFGiant: true),
        CourseSymbolOption(symbolName: "paddle.tabletennis", category: .sportsHealth, keywords: ["table tennis", "bóng bàn", "61ped1pp1", "61ped1pp2"], isSFGiant: true),
        CourseSymbolOption(symbolName: "basketball.hoop", category: .sportsHealth, keywords: ["basketball", "bóng rổ", "61ped1bb1", "61ped1bb2"], isSFGiant: true),
        CourseSymbolOption(symbolName: "mat.rolled", category: .sportsHealth, keywords: ["aerobics", "thể dục nhịp điệu", "yoga", "61ped1ab1", "61ped1ab2"], isSFGiant: true),
        CourseSymbolOption(symbolName: "jumprope", category: .sportsHealth, keywords: ["aerobics", "fitness", "nhảy dây", "thể chất"], isSFGiant: true),
        CourseSymbolOption(symbolName: "figure.flying", category: .sportsHealth, keywords: ["long jump", "nhảy xa", "ljp", "61ped1ljp"], isSFGiant: true),
        CourseSymbolOption(symbolName: "tapemeasure", category: .sportsHealth, keywords: ["long jump", "measurement", "nhảy xa", "đo cự ly"], isSFGiant: true),

        // Thể chất & Sức khỏe (Hệ thống)
        CourseSymbolOption(symbolName: "figure.run", category: .sportsHealth, keywords: ["sport", "pe", "run", "chạy bền", "thể dục", "thể chất"]),
        CourseSymbolOption(symbolName: "figure.walk", category: .sportsHealth, keywords: ["walking", "fitness", "đi bộ"]),
        CourseSymbolOption(symbolName: "figure.pool.swim", category: .sportsHealth, keywords: ["swimming", "bơi lội"]),
        CourseSymbolOption(symbolName: "figure.outdoor.cycle", category: .sportsHealth, keywords: ["cycling", "đạp xe"]),
        CourseSymbolOption(symbolName: "figure.strengthtraining.traditional", category: .sportsHealth, keywords: ["gym", "strength", "thể hình"]),
        CourseSymbolOption(symbolName: "figure.badminton", category: .sportsHealth, keywords: ["badminton", "cầu lông"]),
        CourseSymbolOption(symbolName: "figure.basketball", category: .sportsHealth, keywords: ["basketball", "bóng rổ"]),
        CourseSymbolOption(symbolName: "figure.soccer", category: .sportsHealth, keywords: ["soccer", "football", "bóng đá"]),
        CourseSymbolOption(symbolName: "figure.volleyball", category: .sportsHealth, keywords: ["volleyball", "bóng chuyền"]),
        CourseSymbolOption(symbolName: "figure.martial.arts", category: .sportsHealth, keywords: ["martial arts", "võ thuật"]),
        CourseSymbolOption(symbolName: "figure.yoga", category: .sportsHealth, keywords: ["yoga", "mindfulness", "thiền"]),
        CourseSymbolOption(symbolName: "sportscourt", category: .sportsHealth, keywords: ["court", "sport", "sân tập", "thể thao"]),
        CourseSymbolOption(symbolName: "trophy", category: .sportsHealth, keywords: ["competition", "award", "giải đấu"]),
        CourseSymbolOption(symbolName: "medal", category: .sportsHealth, keywords: ["achievement", "huy chương"]),
        CourseSymbolOption(symbolName: "dumbbell", category: .sportsHealth, keywords: ["fitness", "workout", "tập luyện"]),
        CourseSymbolOption(symbolName: "stopwatch", category: .sportsHealth, keywords: ["timing", "sprint", "bấm giờ"]),
        CourseSymbolOption(symbolName: "heart", category: .sportsHealth, keywords: ["health", "cardio", "sức khỏe"]),
        CourseSymbolOption(symbolName: "cross.case", category: .sportsHealth, keywords: ["medicine", "first aid", "y tế"]),

        // Khác (SF Giant)
        CourseSymbolOption(symbolName: "book.closed.tabs", category: .other, keywords: ["khóa luận", "thesis", "capstone", "grp", "61fit4grp"], isSFGiant: true),
        CourseSymbolOption(symbolName: "podium.star", category: .other, keywords: ["chuyên đề 2", "special subject 2", "ss2", "gamify", "61fit3ss2"], isSFGiant: true),

        // Khác (học tập chung & biểu tượng đa dụng)
        CourseSymbolOption(symbolName: "book.closed", category: .other, keywords: ["course", "study", "môn học", "sách"]),
        CourseSymbolOption(symbolName: "graduationcap", category: .other, keywords: ["thesis", "capstone", "khóa luận", "tốt nghiệp"]),
        CourseSymbolOption(symbolName: "doc.text", category: .other, keywords: ["requirement", "report", "tài liệu", "đặc tả"]),
        CourseSymbolOption(symbolName: "doc.richtext", category: .other, keywords: ["syllabus", "document", "đề cương"]),
        CourseSymbolOption(symbolName: "folder", category: .other, keywords: ["project", "dự án", "thực tập"]),
        CourseSymbolOption(symbolName: "tray.full", category: .other, keywords: ["assignment", "inbox", "bài tập"]),
        CourseSymbolOption(symbolName: "archivebox", category: .other, keywords: ["archive", "storage", "lưu trữ"]),
        CourseSymbolOption(symbolName: "bookmark", category: .other, keywords: ["important", "mark", "đánh dấu"]),
        CourseSymbolOption(symbolName: "paperclip", category: .other, keywords: ["attachment", "file", "đính kèm"]),
        CourseSymbolOption(symbolName: "pin", category: .other, keywords: ["pinned", "ghim"]),
        CourseSymbolOption(symbolName: "lightbulb", category: .other, keywords: ["innovation", "research", "nghiên cứu", "ý tưởng"]),
        CourseSymbolOption(symbolName: "sparkles", category: .other, keywords: ["special", "ai", "đặc biệt"]),
        CourseSymbolOption(symbolName: "star", category: .other, keywords: ["important", "favorite", "ưu tiên"]),
        CourseSymbolOption(symbolName: "rosette", category: .other, keywords: ["certificate", "honor", "chứng chỉ"]),
        CourseSymbolOption(symbolName: "target", category: .other, keywords: ["goal", "kpi", "mục tiêu"]),
        CourseSymbolOption(symbolName: "checklist", category: .other, keywords: ["tasks", "todo", "danh sách"]),
        CourseSymbolOption(symbolName: "list.bullet.clipboard", category: .other, keywords: ["rubric", "plan", "kế hoạch"]),
        CourseSymbolOption(symbolName: "calendar", category: .other, keywords: ["schedule", "lịch"]),
        CourseSymbolOption(symbolName: "clock", category: .other, keywords: ["time", "thời gian"]),
        CourseSymbolOption(symbolName: "alarm", category: .other, keywords: ["deadline", "hạn chót"]),
        CourseSymbolOption(symbolName: "bell", category: .other, keywords: ["reminder", "nhắc nhở"]),
        CourseSymbolOption(symbolName: "tag", category: .other, keywords: ["label", "nhãn"]),
        CourseSymbolOption(symbolName: "gamecontroller", category: .other, keywords: ["gamify", "game", "trò chơi"]),
        CourseSymbolOption(symbolName: "puzzlepiece.extension", category: .other, keywords: ["logic", "module", "giải đố"]),
        CourseSymbolOption(symbolName: "cube.box", category: .other, keywords: ["package", "module", "gói"]),
        CourseSymbolOption(symbolName: "gift", category: .other, keywords: ["bonus", "reward", "thưởng"]),
        CourseSymbolOption(symbolName: "cup.and.saucer", category: .other, keywords: ["seminar", "workshop", "thảo luận"]),
        CourseSymbolOption(symbolName: "house", category: .other, keywords: ["general", "foundation", "cơ bản"])
    ]

    public static func options(in category: CourseSymbolCategory, source: CourseSymbolSource = .all) -> [CourseSymbolOption] {
        options.filter { $0.category == category && $0.matchesSource(source) }
    }

    public static func filteredOptions(query: String, source: CourseSymbolSource = .all) -> [CourseSymbolOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceFiltered = options.filter { $0.matchesSource(source) }
        guard !trimmed.isEmpty else { return sourceFiltered }
        let normalized = normalizedSearchText(trimmed)
        return sourceFiltered.filter { option in
            normalizedSearchText(option.symbolName).contains(normalized) ||
            option.keywords.contains(where: { normalizedSearchText($0).contains(normalized) })
        }
    }

    public static func suggestedSymbol(for courseName: String, courseCode: String = "") -> String {
        let normalizedCode = courseCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if !normalizedCode.isEmpty {
            let codeRules: [(codes: [String], symbol: String)] = [
                (["61ESP1B1A", "61ESP1B2A"], "character.wen.text.justify"),
                (["61PED1AB1", "61PED1AB2"], "mat.rolled"),
                (["61PED1BB1", "61PED1BB2"], "basketball.hoop"),
                (["61PED1FF1", "61PED1FF2"], "figure.soccer"),
                (["61PED1LJP"], "figure.flying"),
                (["61PED1MDR", "61PED1OMR"], "figure.run"),
                (["61PED1PP1", "61PED1PP2"], "paddle.tabletennis"),
                (["61PED1VB1", "61PED1VB2"], "figure.volleyball"),
                (["61PML1PML", "61PML2HVC"], "book.closed.aged"),
                (["ITEC102"], "book.and.wifi"),
                (["LIB5100"], "bookshelf"),
                (["LIB5101"], "book.eyeglasses"),
                (["61NDE1NDS"], "building.shield"),
                (["61PML1POE"], "coins.stacked"),
                (["61PML2GEL", "61FIT4PIT"], "gavel"),
                (["61PML2SCS"], "star.banner"),
                (["61PML3HCM"], "torch"),
                (["61FIT2CAL"], "equation.on.board"),
                (["61FIT2DMA"], "matrix"),
                (["61FIT2PCO"], "binary"),
                (["61FIT2POP"], "cpu.and.hierarchy"),
                (["61FIT2PR1"], "brackets"),
                (["61FIT2PR2"], "branch"),
                (["61FIT2RES"], "microscope"),
                (["61FIT2CNE"], "network.nodes"),
                (["61FIT2DSA"], "list.tree"),
                (["61FIT2ESY"], "circuitboard"),
                (["61FIT2IIS"], "key.security"),
                (["61FIT2PST"], "chart.histogram"),
                (["61FIT2AIN"], "brain.half.circuit.connected"),
                (["61FIT3CGR"], "gpu"),
                (["61FIT3DBS"], "circle.2.hierarchy"),
                (["61FIT3DSY"], "cube.connected"),
                (["61FIT3EBU"], "banknote.arrow.trianglehead.left.arrow.trianglehead.right"),
                (["61FIT3ISD"], "square.3.hierarchy"),
                (["61FIT3JSD"], "coffeebeans"),
                (["61FIT3MUL"], "camera.movie"),
                (["61FIT3NAD"], "tower.transmission"),
                (["61FIT3SS1"], "exclamationmark.lightbulb"),
                (["61FIT3SS2"], "podium.star"),
                (["61FIT3WPR"], "webhook"),
                (["61FIT3BDM"], "pickaxe"),
                (["61FIT3DBA"], "tablecells.split"),
                (["61FIT3HCI"], "hand.point.up.and.arrow.left.and.right"),
                (["61FIT3NSE"], "brickwall.flame"),
                (["61FIT3REQ"], "doc.2.tree"),
                (["61FIT2PRM"], "chart.gantt.axis"),
                (["61FIT3SAD"], "blueprint"),
                (["61FIT4ATI"], "telescope"),
                (["61FIT4ENP"], "spaceship.and.lines.vertical"),
                (["61FIT4IPR"], "photo.square.stack"),
                (["61FIT4MLA"], "cpu.brain"),
                (["61FIT4GRP"], "book.closed.tabs"),
                (["61FIT4INT"], "shirt.tie")
            ]

            for rule in codeRules {
                if rule.codes.contains(where: { normalizedCode.contains($0) }) {
                    return rule.symbol
                }
            }
        }

        let normalized = normalizedSearchText(courseName)
        guard !normalized.isEmpty else { return defaultSymbol }

        let rules: [(keywords: [String], symbol: String)] = [
            (["network security", "an ninh mang"], "brickwall.flame"),
            (["information security", "an toan thong tin", "crypt", "bao mat"], "key.security"),
            (["network administration", "quan tri mang"], "tower.transmission"),
            (["network", "mang may tinh", "internet"], "network.nodes"),
            (["database management", "database administration", "he quan tri co so du lieu"], "tablecells.split"),
            (["big data mining", "data mining", "khai pha du lieu"], "pickaxe"),
            (["database", "co so du lieu", "sql"], "circle.2.hierarchy"),
            (["embedded", "nhung", "vi xu ly", "microcontroller"], "circuitboard"),
            (["operating system", "he dieu hanh", "linux"], "cpu.and.hierarchy"),
            (["principles of computer", "nguyen ly may tinh", "computer architecture", "kien truc may tinh"], "binary"),
            (["data structure", "algorithm", "cau truc du lieu", "giai thuat"], "list.tree"),
            (["image processing", "xu ly anh", "nhan dang"], "photo.square.stack"),
            (["multimedia", "da phuong tien"], "camera.movie"),
            (["graphic", "do hoa", "3d"], "gpu"),
            (["distributed", "phan tan"], "cube.connected"),
            (["system analysis and design", "phan tich thiet ke he thong"], "blueprint"),
            (["system design", "thiet ke he thong"], "square.3.hierarchy"),
            (["human computer interaction", "tuong tac nguoi"], "hand.point.up.and.arrow.left.and.right"),
            (["machine learning", "hoc may"], "cpu.brain"),
            (["artificial intelligence", "tri tue nhan tao"], "brain.half.circuit.connected"),
            (["advanced topics", "chu de moi"], "telescope"),
            (["project management", "quan ly du an"], "chart.gantt.axis"),
            (["entrepreneurship", "khoi nghiep"], "spaceship.and.lines.vertical"),
            (["probability", "statistic", "xac suat", "thong ke", "analytics"], "chart.histogram"),
            (["discrete", "roi rac"], "matrix"),
            (["calculus", "algebra", "math", "toan cao cap", "toan", "giai tich", "dai so"], "equation.on.board"),
            (["javascript", "typescript"], "brackets"),
            (["java"], "coffeebeans"),
            (["web programming", "lap trinh web"], "webhook"),
            (["programming 2", "lap trinh 2"], "branch"),
            (["programming", "lap trinh", "software", "web", "python", "oop", "mobile", "ios", "android"], "brackets"),
            (["requirement", "dac ta", "phan tich yeu cau"], "doc.2.tree"),
            (["enterprise", "information system", "he thong thong tin doanh nghiep", "erp"], "folder.3.hierarchy"),
            (["e-business", "ebusiness", "e-commerce", "ecommerce", "kinh doanh dien tu", "thuong mai dien tu"], "banknote.arrow.trianglehead.left.arrow.trianglehead.right"),
            (["business", "commerce", "kinh doanh", "thuong mai", "quan tri"], "briefcase"),
            (["marketing", "truyen thong", "media"], "megaphone"),
            (["kinh te chinh tri", "political economy"], "coins.stacked"),
            (["economics", "finance", "accounting", "kinh te", "tai chinh", "ke toan"], "banknote"),
            (["ethic", "dao duc", "law", "phap luat", "luat"], "gavel"),
            (["quoc phong", "an ninh", "defense"], "building.shield"),
            (["tu tuong", "ho chi minh"], "torch"),
            (["chu nghia xa hoi"], "star.banner"),
            (["lich su", "history", "triet", "philosophy", "chinh tri", "mac", "lenin", "dang"], "book.closed.aged"),
            (["aerobics", "the duc nhip dieu"], "mat.rolled"),
            (["long jump", "nhay xa"], "figure.flying"),
            (["table tennis", "bong ban"], "paddle.tabletennis"),
            (["bong chuyen", "volleyball"], "figure.volleyball"),
            (["bong da", "soccer", "football"], "figure.soccer"),
            (["bong ro", "basketball"], "basketball.hoop"),
            (["cau long", "badminton"], "shuttlecock"),
            (["boi", "swim"], "figure.pool.swim"),
            (["chay", "the duc", "the chat", "physical", "sport"], "figure.run"),
            (["scientific research", "phuong phap nghien cuu", "research"], "microscope"),
            (["thu vien", "library"], "bookshelf"),
            (["ky nang thong tin", "information literacy"], "book.eyeglasses"),
            (["hoc tap truc tuyen", "ky nang hoc tap", "moi truong so", "digital"], "book.and.wifi"),
            (["special subject 2", "chuyen de 2"], "podium.star"),
            (["special subject", "chuyen de"], "exclamationmark.lightbulb"),
            (["english", "tieng anh", "speaking", "listening", "reading", "ngon ngu", "language", "grammar", "phonetic"], "character.wen.text.justify"),
            (["writing", "viet", "literature", "van hoc"], "pencil.and.outline"),
            (["design", "ui", "ux", "thiet ke"], "artboard"),
            (["thesis", "capstone", "khoa luan", "tot nghiep"], "book.closed.tabs"),
            (["internship", "thuc tap"], "shirt.tie"),
            (["project", "do an"], "folder")
        ]

        for rule in rules {
            if rule.keywords.contains(where: { normalized.contains($0) }) {
                return rule.symbol
            }
        }
        return defaultSymbol
    }

    private static func normalizedSearchText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }
}
