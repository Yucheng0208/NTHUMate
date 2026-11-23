import Foundation

// MARK: - Lenient decoding helpers

private extension KeyedDecodingContainer {
    func str(_ k: Key) -> String { (try? decode(String.self, forKey: k)) ?? "" }
    func strs(_ k: Key) -> [String] { ((try? decode([String].self, forKey: k)) ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    func int(_ k: Key) -> Int? {
        if let i = try? decode(Int.self, forKey: k) { return i }
        if let d = try? decode(Double.self, forKey: k) { return Int(d) }
        return nil
    }
    func dbl(_ k: Key) -> Double? {
        if let d = try? decode(Double.self, forKey: k) { return d }
        if let s = try? decode(String.self, forKey: k) { return Double(s) }
        return nil
    }
}

// MARK: - Full course (GET /course/:id/syllabus)

struct CourseDetail: Decodable {
    struct Syllabus: Decodable {
        let brief: String?
        let content: String?
        let keywords: [String]?
        let has_file: Bool?
    }
    struct Score: Decodable, Hashable {
        let average: Double?
        let std_dev: Double?
        let type: String?
        let enrollment: Int?
    }
    struct DateItem: Decodable, Hashable, Identifiable {
        let id: Int
        let type: String?
        let title: String
        let date: String
    }

    let course: Course
    let capacity: Int?
    let enrolled: Int?
    let reserve: Int?
    let note: String
    let restrictions: String
    let prerequisites: String
    let geType: String
    let geTarget: String
    let closedMark: String
    let compulsoryFor: [String]
    let electiveFor: [String]
    let crossDiscipline: [String]
    let firstSpecialization: [String]
    let secondSpecialization: [String]
    let tags: [String]
    let syllabus: Syllabus?
    let scores: [Score]
    let dates: [DateItem]

    private enum K: String, CodingKey {
        case capacity, enrolled, reserve, note, restrictions, prerequisites, tags
        case ge_type, ge_target, closed_mark, compulsory_for, elective_for, cross_discipline
        case first_specialization, second_specialization, course_syllabus, course_scores, course_dates
    }

    init(from decoder: Decoder) throws {
        course = try Course(from: decoder)
        let c = try decoder.container(keyedBy: K.self)
        capacity = c.int(.capacity); enrolled = c.int(.enrolled); reserve = c.int(.reserve)
        note = c.str(.note).trimmingCharacters(in: .whitespacesAndNewlines)
        restrictions = c.str(.restrictions).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
        prerequisites = c.str(.prerequisites).trimmingCharacters(in: .whitespacesAndNewlines)
        geType = c.str(.ge_type).trimmingCharacters(in: .whitespaces)
        geTarget = c.str(.ge_target).trimmingCharacters(in: .whitespaces)
        closedMark = c.str(.closed_mark).trimmingCharacters(in: .whitespaces)
        compulsoryFor = c.strs(.compulsory_for); electiveFor = c.strs(.elective_for)
        crossDiscipline = c.strs(.cross_discipline)
        firstSpecialization = c.strs(.first_specialization); secondSpecialization = c.strs(.second_specialization)
        tags = c.strs(.tags)
        // course_syllabus may be an object or a one-element array.
        if let s = try? c.decode(Syllabus.self, forKey: .course_syllabus) { syllabus = s }
        else { syllabus = (try? c.decode([Syllabus].self, forKey: .course_syllabus))?.first }
        if let list = try? c.decode([Score].self, forKey: .course_scores) { scores = list }
        else if let one = try? c.decode(Score.self, forKey: .course_scores) { scores = [one] }
        else { scores = [] }
        dates = (try? c.decode([DateItem].self, forKey: .course_dates)) ?? []
    }

    var syllabusURL: URL? {
        guard syllabus?.has_file == true, let id = course.rawID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://api.nthumods.com/course/\(id)/syllabus/file")
    }

    var keywords: [String] {
        (syllabus?.keywords ?? []).map {
            $0.replacingOccurrences(of: "Course keywords:", with: "").trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
    }
}

/// Offering of the same module in another semester (GET /course/:id/related).
struct RelatedOffering: Decodable, Identifiable {
    let course: Course
    let scores: [CourseDetail.Score]
    var id: String { course.rawID }

    private enum K: String, CodingKey { case course_scores }
    init(from decoder: Decoder) throws {
        course = try Course(from: decoder)
        let c = try decoder.container(keyedBy: K.self)
        if let list = try? c.decode([CourseDetail.Score].self, forKey: .course_scores) { scores = list }
        else if let one = try? c.decode(CourseDetail.Score.self, forKey: .course_scores) { scores = [one] }
        else { scores = [] }
    }
}

struct PttReview: Decodable, Hashable, Identifiable {
    let content: String
    let date: String?
    let sourceUrl: String?
    let sourceAuthor: String?
    var id: String { (sourceUrl ?? "") + (date ?? "") + String(content.prefix(20)) }
}

/// Contributed grade statistics (GET /contribute/grades/:courseCode).
struct GradeStatisticsResponse: Decodable {
    struct Item: Decodable, Hashable, Identifiable {
        let rawId: String
        let semester: String
        let enrollment: Int?
        let scale: String   // "gpa" | "percent"
        let average: Double?
        let stdDev: Double?
        var id: String { rawId }
    }
    let courseCode: String
    let statistics: [Item]
}

// MARK: - Changes (GET /course/changes)

struct CourseChangeRecord: Decodable, Identifiable, Hashable {
    struct Ref: Decodable, Hashable {
        let raw_id: String
        let name_zh: String?
        let name_en: String?
        let department: String?
        let course: String?
        let `class`: String?
    }
    let id: Int
    let raw_id: String
    let semester: String
    let field: String
    let kind: String
    let oldText: String
    let newText: String
    let detected_at: String
    let course: Ref?

    private enum K: String, CodingKey { case id, raw_id, semester, field, kind, old_value, new_value, detected_at, course }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(Int.self, forKey: .id)
        raw_id = try c.decode(String.self, forKey: .raw_id)
        semester = (try? c.decode(String.self, forKey: .semester)) ?? ""
        field = (try? c.decode(String.self, forKey: .field)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "changed"
        detected_at = (try? c.decode(String.self, forKey: .detected_at)) ?? ""
        course = try? c.decode(Ref.self, forKey: .course)
        func text(_ k: K) -> String {
            if let s = try? c.decode(String.self, forKey: k) { return s }
            if let a = try? c.decode([String].self, forKey: k) { return a.joined(separator: "、") }
            if let n = try? c.decode(Double.self, forKey: k) { return n == n.rounded() ? String(Int(n)) : String(n) }
            if let b = try? c.decode(Bool.self, forKey: k) { return b ? tr("是", "Yes") : tr("否", "No") }
            return ""
        }
        oldText = text(.old_value); newText = text(.new_value)
    }

    var detectedDate: Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: detected_at) ?? ISO8601DateFormatter().date(from: detected_at) ?? .distantPast
    }

    func courseName(_ l: ResolvedLanguage = currentLanguage) -> String {
        guard let c = course else { return raw_id }
        return (l == .en ? c.name_en : c.name_zh) ?? c.name_zh ?? raw_id
    }

    var fieldName: String {
        switch field {
        case "times": return tr("上課時間", "Time")
        case "venues": return tr("教室", "Venue")
        case "teacher_zh", "teacher_en": return tr("授課教師", "Instructor")
        case "capacity": return tr("人數上限", "Capacity")
        case "reserve": return tr("新生保留", "Reserved")
        case "credits": return tr("學分", "Credits")
        case "closed_mark": return tr("停開註記", "Cancelled")
        case "no_extra_selection": return tr("不可加簽", "No add")
        case "note": return tr("備註", "Note")
        case "restrictions": return tr("限制", "Restrictions")
        default: return field
        }
    }

    var kindName: String {
        switch kind {
        case "removed": return tr("停開／移除", "Removed")
        case "reappeared": return tr("重新開課", "Reappeared")
        default: return tr("異動", "Changed")
        }
    }
}

// MARK: - Insights (GET /course/insights)

struct CourseInsights: Decodable {
    struct Snapshot: Decodable { let modules: Int; let sections: Int; let departments: Int; let seats: Int; let englishShare: Double; let averageClassSize: Double }
    struct Fullest: Decodable, Identifiable { let rawId: String; let department: String; let course: String; let nameZh: String; let nameEn: String; let enrolled: Int; let capacity: Int; let fillRate: Double; var id: String { rawId } }
    struct Department: Decodable, Identifiable { let department: String; let sections: Int; let seats: Int; let fillRate: Double?; var id: String { department } }
    struct Schedule: Decodable { let days: [String]; let periods: [String]; let counts: [[Int]] }
    struct ModuleRef: Decodable, Identifiable { let key: String; let department: String; let course: String; let nameZh: String; let nameEn: String; var id: String { key } }
    struct Trend: Decodable, Identifiable { let semester: String; let modules: Int; let englishShare: Double; let averageClassSize: Double; var id: String { semester } }
    struct Building: Decodable, Identifiable { let code: String; let nameZh: String; let nameEn: String; let sections: Int; var id: String { code } }

    let semester: String
    let comparisonSemester: String?
    let snapshot: Snapshot
    let comparison: Snapshot?
    let fullestCourses: [Fullest]
    let departments: [Department]
    let schedule: Schedule
    let newModules: [ModuleRef]
    let discontinuedModules: [ModuleRef]
    let trends: [Trend]
    let buildings: [Building]
}

// MARK: - Module index (GET /course/modules-index, decoder ported from module-search-index.ts)

struct ModuleSearchResult: Identifiable, Hashable {
    let key: String
    let department: String
    let course: String
    let nameZh: String
    let nameEn: String
    let semesters: [String]
    let credits: [Double]
    let languages: [String]   // english, chinese, bilingual, other
    let fillRate: Double?
    let instructors: [(zh: String, en: String)]
    var id: String { key }
    var latestSemester: String { semesters.last ?? "" }

    func name(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !nameEn.isEmpty ? nameEn : nameZh }
    func instructorNames(_ l: ResolvedLanguage = currentLanguage) -> String {
        instructors.map { l == .en && !$0.en.isEmpty ? $0.en : $0.zh }.filter { !$0.isEmpty }.joined(separator: l == .zh ? "、" : ", ")
    }
    var languageText: String {
        languages.map {
            switch $0 {
            case "english": return tr("英文", "English")
            case "chinese": return tr("中文", "Chinese")
            case "bilingual": return tr("雙語", "Bilingual")
            default: return tr("其他", "Other")
            }
        }.joined(separator: "/")
    }

    static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    func hash(into h: inout Hasher) { h.combine(key) }

    static func decodeIndex(_ data: Data) throws -> [ModuleSearchResult] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], (root["v"] as? Int) == 1,
              let d = root["d"] as? [String], let s = root["s"] as? [String],
              let t = root["t"] as? [[Int]], let h = root["h"] as? [[Int]],
              let c = root["c"] as? [[NSNumber]], let g = root["g"] as? [[Int]],
              let r = root["r"] as? [[Any]] else { throw APIError.invalidResponse }
        let bits: [(String, Int)] = [("english", 1), ("chinese", 2), ("bilingual", 4), ("other", 8)]
        return r.compactMap { row in
            guard row.count >= 10, let di = row[0] as? Int, let ci = row[1] as? Int, let zi = row[3] as? Int,
                  let ei = row[4] as? Int, let hi = row[5] as? Int, let cri = row[6] as? Int, let lm = row[7] as? Int,
                  let gi = row[9] as? Int, di < d.count, hi < h.count, cri < c.count, gi < g.count else { return nil }
            let dept = d[di], course = s[ci]
            let key = (dept.trimmingCharacters(in: .whitespaces) + ":" + course.filter { !$0.isWhitespace }).uppercased()
            return ModuleSearchResult(
                key: key, department: dept.trimmingCharacters(in: .whitespaces), course: course,
                nameZh: s[zi], nameEn: s[ei], semesters: h[hi].map { s[$0] }, credits: c[cri].map(\.doubleValue),
                languages: bits.filter { lm & $0.1 != 0 }.map(\.0), fillRate: (row[8] as? NSNumber)?.doubleValue,
                instructors: g[gi].compactMap { ti in ti < t.count && t[ti].count == 2 ? (s[t[ti][0]], s[t[ti][1]]) : nil })
        }
    }
}

// MARK: - Community timetables (GET /timetable-share/public)

struct SharedTimetable: Decodable, Identifiable, Hashable {
    let id: String
    let displayName: String?
    let semesters: [String]
    let courses: [String: [String]]
    let isAnonymous: Bool?
    let updatedAt: String?
    var title: String { (displayName?.isEmpty == false ? displayName : nil) ?? tr("未命名課表", "Untitled timetable") }
    var courseCount: Int { courses.values.reduce(0) { $0 + $1.count } }
}

struct SharedTimetablePage: Decodable { let items: [SharedTimetable]; let hasMore: Bool? }

// MARK: - Client

extension APIClient {
    /// `URL.appendingPathComponent` already percent-encodes spaces and non-ASCII text, so ids are passed through as-is.
    private func encoded(_ id: String) -> String { id }

    func fetchCourseDetail(_ id: String) async throws -> CourseDetail { try await getJSON("course/\(encoded(id))/syllabus") }
    func fetchRelated(_ id: String) async throws -> [RelatedOffering] { try await getJSON("course/\(encoded(id))/related") }
    func fetchPtt(_ id: String) async throws -> [PttReview] { try await getJSON("course/\(encoded(id))/ptt", timeout: 40) }
    func fetchCourseChanges(_ id: String) async throws -> [CourseChangeRecord] { try await getJSON("course/\(encoded(id))/changes") }

    func fetchGradeStatistics(for course: Course) async -> [GradeStatisticsResponse.Item] {
        let code = String(course.rawID.dropFirst(5)).filter { !$0.isWhitespace }.uppercased()
        let r: GradeStatisticsResponse? = try? await getJSON("contribute/grades/\(encoded(code))")
        return (r?.statistics ?? []).sorted { $0.semester > $1.semester }
    }

    func fetchSemesterChanges(semester: String, days: Int, department: String? = nil) async throws -> [CourseChangeRecord] {
        var q = [URLQueryItem(name: "semester", value: semester), URLQueryItem(name: "days", value: String(days)),
                 URLQueryItem(name: "limit", value: "500")]
        if let department, !department.isEmpty { q.append(URLQueryItem(name: "department", value: department)) }
        return try await getJSON("course/changes", query: q)
    }

    func fetchInsights(semester: String?) async throws -> CourseInsights {
        try await getJSON("course/insights", query: semester.map { [URLQueryItem(name: "semester", value: $0)] } ?? [], timeout: 40)
    }

    func fetchModuleIndex() async throws -> [ModuleSearchResult] {
        var request = URLRequest(url: base.appendingPathComponent("course/modules-index"), timeoutInterval: 60)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.invalidResponse }
        return try ModuleSearchResult.decodeIndex(data)
    }

    func fetchVenues() async throws -> [String] { try await getJSON("venue") }
    func fetchVenueCourses(_ venue: String, semester: String) async throws -> [Course] {
        try await getJSON("venue/\(encoded(venue))/courses", query: [URLQueryItem(name: "semester", value: semester)])
    }

    func fetchPublicTimetables(semester: String?, offset: Int) async throws -> SharedTimetablePage {
        var q = [URLQueryItem(name: "limit", value: "24"), URLQueryItem(name: "offset", value: String(offset))]
        if let semester { q.append(URLQueryItem(name: "semester", value: semester)) }
        return try await getJSON("timetable-share/public", query: q)
    }
}
