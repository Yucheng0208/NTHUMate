import Foundation

struct Department: Decodable, Hashable, Identifiable {
    let code: String
    let zh: String
    let en: String
    var id: String { code }
    func name(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en ? en : zh }

    /// From @courseweb/shared `departments` (Shared/Resources/departments.json).
    static let all: [Department] = {
        guard let url = Bundle.main.url(forResource: "departments", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Department].self, from: data) else { return [] }
        return list
    }()

    static let byCode: [String: Department] = Dictionary(all.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
}

/// One row of `GET /search/chunk/<semester>`: a course plus the fields used for filtering.
struct CatalogCourse: Decodable, Identifiable, Hashable {
    let course: Course
    let geType: String
    let courseLevel: String
    let capacity: Int?
    let enrolled: Int?
    let closedMark: String
    let compulsoryFor: [String]
    let electiveFor: [String]
    let crossDiscipline: [String]
    var id: String { course.rawID }

    init(course: Course, geType: String, courseLevel: String, capacity: Int?, enrolled: Int?, closedMark: String,
         compulsoryFor: [String], electiveFor: [String], crossDiscipline: [String]) {
        self.course = course; self.geType = geType; self.courseLevel = courseLevel; self.capacity = capacity
        self.enrolled = enrolled; self.closedMark = closedMark; self.compulsoryFor = compulsoryFor
        self.electiveFor = electiveFor; self.crossDiscipline = crossDiscipline
    }

    private enum K: String, CodingKey {
        case ge_type, courseLevel, capacity, enrolled, closed_mark, compulsory_for, elective_for, cross_discipline
    }

    init(from decoder: Decoder) throws {
        course = try Course(from: decoder)
        let c = try decoder.container(keyedBy: K.self)
        geType = ((try? c.decode(String.self, forKey: .ge_type)) ?? "").trimmingCharacters(in: .whitespaces)
        courseLevel = (try? c.decode(String.self, forKey: .courseLevel)) ?? ""
        capacity = try? c.decode(Int.self, forKey: .capacity)
        enrolled = try? c.decode(Int.self, forKey: .enrolled)
        closedMark = ((try? c.decode(String.self, forKey: .closed_mark)) ?? "").trimmingCharacters(in: .whitespaces)
        compulsoryFor = (try? c.decode([String].self, forKey: .compulsory_for)) ?? []
        electiveFor = (try? c.decode([String].self, forKey: .elective_for)) ?? []
        crossDiscipline = (try? c.decode([String].self, forKey: .cross_discipline)) ?? []
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var hasSeats: Bool {
        guard let cap = capacity, cap > 0 else { return true }   // no cap published
        return (enrolled ?? 0) < cap
    }

    var fillRate: Double? {
        guard let cap = capacity, cap > 0 else { return nil }
        return Double(enrolled ?? 0) / Double(cap)
    }

    var geCategory: GECategory? { GECategory.from(geType) }
}

/// 通識類別 parsed from `ge_type` strings like "核心通識Core GE courses 3".
enum GECategory: String, CaseIterable, Identifiable {
    case core1, core2, core3, core4, core5, core6, core7, core8, humanities, social, natural
    var id: String { rawValue }

    var name: String {
        switch self {
        case .humanities: return tr("選修通識：人文學", "Elective GE: Humanities")
        case .social: return tr("選修通識：社會科學", "Elective GE: Social Sciences")
        case .natural: return tr("選修通識：自然科學", "Elective GE: Natural Sciences")
        default:
            let n = rawValue.dropFirst(4)
            return tr("核心通識 \(n)", "Core GE \(n)")
        }
    }

    static func from(_ s: String) -> GECategory? {
        if s.isEmpty { return nil }
        if s.contains("人文") { return .humanities }
        if s.contains("社會") { return .social }
        if s.contains("自然") { return .natural }
        if s.contains("核心"), let d = s.last(where: \.isNumber), let c = GECategory(rawValue: "core\(d)") { return c }
        return nil
    }
}

private struct ChunkResponse: Decodable {
    struct Payload: Decodable { let semester: String; let courses: [CatalogCourse] }
    let success: Bool
    let data: Payload
}

/// Downloads the full course list of a semester once and caches it on disk for 6 hours.
actor CourseCatalogStore {
    static let shared = CourseCatalogStore()
    private var memory: [String: [CatalogCourse]] = [:]

    private func cacheURL(_ semester: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("NTHUMate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("catalog-\(semester).json")
    }

    private var openData: (semester: String, courses: [CatalogCourse], at: Date)?

    /// NTHU open course data (current semester only), cached for 6 hours.
    func openDataCurrent(forceRefresh: Bool = false) async throws -> (semester: String, courses: [CatalogCourse]) {
        if !forceRefresh, let o = openData, Date().timeIntervalSince(o.at) < 6 * 3600 { return (o.semester, o.courses) }
        let r = try await OpenCourseData.fetch()
        openData = (r.semester, r.courses, Date())
        return r
    }

    /// Courses of a semester. NTHUMods (includes enrolment counts) when enabled; otherwise, or if it fails,
    /// the school's open course data, which only covers the current semester.
    func courses(semester: String, forceRefresh: Bool = false) async throws -> [CatalogCourse] {
        if !forceRefresh, let m = memory[semester] { return m }
        if nthumodsEnabled, let list = try? await nthumodsChunk(semester: semester, forceRefresh: forceRefresh) {
            memory[semester] = list
            return list
        }
        let open = try await openDataCurrent(forceRefresh: forceRefresh)
        guard open.semester == semester else { throw CatalogError.semesterUnavailable }
        memory[semester] = open.courses
        return open.courses
    }

    enum CatalogError: LocalizedError {
        case semesterUnavailable
        var errorDescription: String? {
            tr("學校開放資料只提供本學期課程；其他學期需要開啟 NTHUMods 服務。", "School open data only covers the current semester; other semesters need NTHUMods.")
        }
    }

    private func nthumodsChunk(semester: String, forceRefresh: Bool) async throws -> [CatalogCourse] {
        let file = cacheURL(semester)
        if !forceRefresh, let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
           let modified = attrs[.modificationDate] as? Date, Date().timeIntervalSince(modified) < 6 * 3600,
           let data = try? Data(contentsOf: file), let r = try? JSONDecoder().decode(ChunkResponse.self, from: data) {
            return r.data.courses
        }
        var request = URLRequest(url: AppConstants.apiBase.appendingPathComponent("search/chunk/\(semester)"), timeoutInterval: 90)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.invalidResponse }
            let r = try JSONDecoder().decode(ChunkResponse.self, from: data)
            try? data.write(to: file, options: .atomic)
            return r.data.courses
        } catch {
            if let data = try? Data(contentsOf: file), let r = try? JSONDecoder().decode(ChunkResponse.self, from: data) { return r.data.courses }
            throw error
        }
    }
}
