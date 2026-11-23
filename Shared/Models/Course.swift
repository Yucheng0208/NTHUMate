import Foundation

/// A course as returned by `GET /course` and `GET /search` on api.nthumods.com.
struct Course: Codable, Identifiable, Hashable {
    let rawID: String
    let semester: String
    let department: String
    let courseNumber: String
    let classNumber: String
    let nameZh: String
    let nameEn: String
    let teacherZh: [String]
    let teacherEn: [String]
    let credits: Double
    let venues: [String]
    let times: [String]
    let language: String

    var id: String { rawID }

    enum CodingKeys: String, CodingKey {
        case rawID = "raw_id", semester, department
        case courseNumber = "course", classNumber = "class"
        case nameZh = "name_zh", nameEn = "name_en"
        case teacherZh = "teacher_zh", teacherEn = "teacher_en"
        case credits, venues, times, language
    }

    init(rawID: String, semester: String, department: String, courseNumber: String, classNumber: String,
         nameZh: String, nameEn: String, teacherZh: [String], teacherEn: [String], credits: Double,
         venues: [String], times: [String], language: String) {
        self.rawID = rawID; self.semester = semester; self.department = department
        self.courseNumber = courseNumber; self.classNumber = classNumber
        self.nameZh = nameZh; self.nameEn = nameEn; self.teacherZh = teacherZh; self.teacherEn = teacherEn
        self.credits = credits; self.venues = venues; self.times = times; self.language = language
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = try c.decode(String.self, forKey: .rawID)
        semester = (try? c.decode(String.self, forKey: .semester)) ?? String(rawID.prefix(5))
        department = (try? c.decode(String.self, forKey: .department)) ?? ""
        courseNumber = (try? c.decode(String.self, forKey: .courseNumber)) ?? ""
        classNumber = (try? c.decode(String.self, forKey: .classNumber)) ?? ""
        nameZh = (try? c.decode(String.self, forKey: .nameZh)) ?? ""
        nameEn = (try? c.decode(String.self, forKey: .nameEn)) ?? ""
        teacherZh = ((try? c.decode([String].self, forKey: .teacherZh)) ?? []).filter { !$0.isEmpty }
        teacherEn = ((try? c.decode([String].self, forKey: .teacherEn)) ?? []).filter { !$0.isEmpty }
        if let d = try? c.decode(Double.self, forKey: .credits) { credits = d }
        else if let s = try? c.decode(String.self, forKey: .credits), let d = Double(s) { credits = d }
        else { credits = 0 }
        venues = (try? c.decode([String].self, forKey: .venues)) ?? []
        times = (try? c.decode([String].self, forKey: .times)) ?? []
        language = (try? c.decode(String.self, forKey: .language)) ?? ""
    }

    func name(_ lang: ResolvedLanguage = currentLanguage) -> String {
        if lang == .en, !nameEn.isEmpty { return nameEn }
        return nameZh.isEmpty ? nameEn : nameZh
    }

    func teachers(_ lang: ResolvedLanguage = currentLanguage) -> String {
        let list = (lang == .en && !teacherEn.isEmpty) ? teacherEn : teacherZh
        return list.joined(separator: lang == .zh ? "、" : ", ")
    }

    var code: String { "\(department) \(courseNumber)".trimmingCharacters(in: .whitespaces) }

    var creditsText: String {
        credits == credits.rounded() ? String(Int(credits)) : String(credits)
    }

    var hasTimes: Bool { times.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// e.g. "一3-4 · 四7" for display.
    var timeSummary: String {
        TimetableBuilder.slots(for: self).map { slot in
            "\(DayNames.short(slot.day))\(slot.codes.first ?? "")" + (slot.codes.count > 1 ? "-\(slot.codes.last!)" : "")
        }.joined(separator: " · ")
    }
}

struct Semester: Codable, Identifiable, Hashable {
    let id: String
    let year: Int
    let semester: Int
    let begins: String?
    let ends: String?
    let hasCourses: Bool?

    /// "114-1" style ROC label used on campus.
    var shortName: String {
        let roc = id.prefix(3)
        let term = id.dropFirst(3).prefix(1)
        return "\(roc)-\(term)"
    }

    var displayName: String {
        let roc = Int(id.prefix(3)) ?? (year - 1911)
        switch semester {
        case 1: return tr("\(roc) 學年度 上學期", "\(year) Fall")
        case 2: return tr("\(roc) 學年度 下學期", "\(year + 1) Spring")
        default: return tr("\(roc) 學年度 暑期", "\(year + 1) Summer")
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = AppConstants.campusTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    var beginDate: Date? { begins.flatMap { Self.dayFormatter.date(from: $0) } }
    var endDate: Date? { ends.flatMap { Self.dayFormatter.date(from: $0) } }

    /// The semester whose date range contains `date`, else the most recent one with courses.
    static func current(in list: [Semester], at date: Date = .now) -> Semester? {
        let withCourses = list.filter { $0.hasCourses ?? true }
        if let match = withCourses.last(where: { s in
            guard let b = s.beginDate, let e = s.endDate else { return false }
            return b <= date && date <= e.addingTimeInterval(86_400)
        }) { return match }
        return withCourses.last(where: { ($0.beginDate ?? .distantFuture) <= date }) ?? withCourses.last
    }
}

/// A user-created timetable block (club, part-time job, study group …).
struct CustomTimetableItem: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var location: String = ""
    var note: String = ""
    /// 0 = Monday … 6 = Sunday
    var day: Int
    var start: Int
    var end: Int
    /// `nil` means it appears in every semester.
    var semester: String?
}
