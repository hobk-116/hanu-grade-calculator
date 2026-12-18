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
    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .defaultOrder: return language.pick("Mặc định", "Default")
        case .scoreDesc: return language.pick("Điểm cao đến thấp", "Score: High to Low")
        case .scoreAsc: return language.pick("Điểm thấp đến cao", "Score: Low to High")
        case .nameAsc: return language.pick("Tên A đến Z", "Name: A to Z")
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

public struct CourseSymbolOption: Identifiable, Equatable, Sendable {
    public let symbolName: String
    public let category: CourseSymbolCategory
    public let keywords: [String]

    public var id: String { symbolName }

    public init(symbolName: String, category: CourseSymbolCategory, keywords: [String]) {
        self.symbolName = symbolName
        self.category = category
        self.keywords = keywords
    }
}

public enum CourseSymbolCatalog: Sendable {
    public static let defaultSymbol = "book.closed"

    public static let options: [CourseSymbolOption] = [
        // CNTT & Kỹ thuật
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

        // Toán & Khoa học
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

        // Kinh doanh & Xã hội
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

        // Ngôn ngữ & Sáng tạo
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

        // Thể chất & Sức khỏe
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

    public static func options(in category: CourseSymbolCategory) -> [CourseSymbolOption] {
        options.filter { $0.category == category }
    }

    public static func filteredOptions(query: String) -> [CourseSymbolOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return options }
        let normalized = normalizedSearchText(trimmed)
        return options.filter { option in
            normalizedSearchText(option.symbolName).contains(normalized) ||
            option.keywords.contains(where: { normalizedSearchText($0).contains(normalized) })
        }
    }

    public static func suggestedSymbol(for courseName: String) -> String {
        let normalized = normalizedSearchText(courseName)
        guard !normalized.isEmpty else { return defaultSymbol }

        let rules: [(keywords: [String], symbol: String)] = [
            (["security", "crypt", "bao mat", "an toan thong tin"], "lock.shield"),
            (["network", "mang may tinh", "internet"], "network"),
            (["database", "co so du lieu", "sql", "data mining"], "cylinder.split.1x2"),
            (["embedded", "nhung", "vi xu ly", "microcontroller"], "memorychip"),
            (["operating system", "he dieu hanh", "linux"], "terminal"),
            (["principles of computer", "computer architecture", "kien truc may tinh"], "cpu"),
            (["data structure", "algorithm", "cau truc du lieu", "giai thuat"], "point.3.connected.trianglepath.dotted"),
            (["graphic", "do hoa", "3d"], "cube"),
            (["system design", "thiet ke he thong"], "square.grid.3x3.topleft.filled"),
            (["probability", "statistic", "xac suat", "thong ke", "analytics"], "chart.bar.xaxis"),
            (["discrete", "roi rac"], "x.squareroot"),
            (["calculus", "algebra", "math", "toan", "giai tich", "dai so"], "function"),
            (["programming", "lap trinh", "software", "web", "java", "python", "oop", "mobile", "ios", "android"], "chevron.left.forwardslash.chevron.right"),
            (["requirement", "dac ta", "phan tich"], "doc.text"),
            (["enterprise", "information system", "he thong thong tin", "erp"], "building.2"),
            (["e-business", "ebusiness", "e-commerce", "ecommerce", "thuong mai dien tu"], "cart"),
            (["business", "commerce", "kinh doanh", "thuong mai", "quan tri"], "briefcase"),
            (["marketing", "truyen thong", "media"], "megaphone"),
            (["economics", "finance", "accounting", "kinh te", "tai chinh", "ke toan"], "banknote"),
            (["ethic", "dao duc", "law", "phap luat", "luat"], "scale.3d"),
            (["quoc phong", "an ninh", "defense"], "flag"),
            (["lich su", "history", "triet", "tu tuong", "chinh tri", "chu nghia xa hoi", "mac", "lenin", "dang"], "scroll"),
            (["bong chuyen", "volleyball"], "figure.volleyball"),
            (["bong da", "soccer", "football"], "figure.soccer"),
            (["bong ro", "basketball"], "figure.basketball"),
            (["cau long", "badminton"], "figure.badminton"),
            (["boi", "swim"], "figure.pool.swim"),
            (["chay", "the duc", "the chat", "physical", "sport"], "figure.run"),
            (["scientific research", "phuong phap nghien cuu", "research"], "scope"),
            (["ky nang hoc tap", "moi truong so", "digital"], "laptopcomputer"),
            (["special subject", "chuyen de"], "sparkles"),
            (["english", "tieng anh", "speaking", "listening", "reading", "ngon ngu", "language", "grammar", "phonetic"], "character.book.closed"),
            (["writing", "viet", "literature", "van hoc"], "pencil.and.outline"),
            (["design", "ui", "ux", "thiet ke"], "paintbrush"),
            (["artificial intelligence", "tri tue nhan tao", "machine learning"], "cpu"),
            (["thesis", "capstone", "khoa luan", "tot nghiep"], "graduationcap"),
            (["project", "internship", "thuc tap", "do an"], "folder")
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
