import Foundation

// MARK: - GPA (port of student/grades/calculator.ts)

struct GradeBand: Hashable {
    let minimum: Double
    let letter: String
    let points: Double

    static let scale: [GradeBand] = [
        .init(minimum: 90, letter: "A+", points: 4.3), .init(minimum: 85, letter: "A", points: 4.0),
        .init(minimum: 80, letter: "A-", points: 3.7), .init(minimum: 77, letter: "B+", points: 3.3),
        .init(minimum: 73, letter: "B", points: 3.0), .init(minimum: 70, letter: "B-", points: 2.7),
        .init(minimum: 67, letter: "C+", points: 2.3), .init(minimum: 63, letter: "C", points: 2.0),
        .init(minimum: 60, letter: "C-", points: 1.7), .init(minimum: 0, letter: "F", points: 0),
    ]

    static func forScore(_ score: Double) -> GradeBand { scale.first { score >= $0.minimum } ?? scale.last! }
    static func forLetter(_ letter: String?) -> GradeBand? { scale.first { $0.letter == letter } }
}

/// A course in the term being calculated.
struct GradeEntry: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var courseName: String
    var credits: Double
    var score: Double?
    var letterGrade: String?

    var band: GradeBand? {
        if let s = score, (0...100).contains(s) { return GradeBand.forScore(s) }
        return GradeBand.forLetter(letterGrade)
    }
    var isCountable: Bool { credits > 0 && band != nil }
}

/// A finished term entered by the user (term GPA, credits, optional official cumulative GPA).
struct SemesterRecord: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var gpa: Double
    var credits: Double
    var cumulativeGpa: Double?
}

struct Gradebook: Codable, Equatable {
    var entries: [GradeEntry] = []
    var semesters: [SemesterRecord] = []
    /// GPA and credits completed before the semesters listed (e.g. from the transcript).
    var baselineGpa: Double?
    var baselineCredits: Double?
}

enum GPACalculator {
    static func round(_ v: Double) -> Double { (( v + 1e-8) * 100).rounded() / 100 }

    static func gpa(_ entries: [GradeEntry]) -> Double? {
        let list = entries.filter(\.isCountable)
        let credits = list.reduce(0) { $0 + $1.credits }
        guard credits > 0 else { return nil }
        return round(list.reduce(0) { $0 + $1.band!.points * $1.credits } / credits)
    }

    static func credits(_ entries: [GradeEntry]) -> Double { entries.filter(\.isCountable).reduce(0) { $0 + $1.credits } }

    struct Cumulative: Identifiable { let record: SemesterRecord; let totalCredits: Double; let cumulative: Double; var id: String { record.id } }

    /// Running cumulative GPA after each recorded semester. An official cumulative GPA resets the running total.
    static func history(_ book: Gradebook) -> [Cumulative] {
        let hasBase = (book.baselineGpa != nil) && (book.baselineCredits ?? 0) > 0
        var total = hasBase ? book.baselineCredits! : 0
        var points = hasBase ? book.baselineGpa! * book.baselineCredits! : 0
        return book.semesters.filter { (0...4.3).contains($0.gpa) && $0.credits > 0 }.map { s in
            total += s.credits
            points += s.gpa * s.credits
            if let c = s.cumulativeGpa { points = c * total }
            return Cumulative(record: s, totalCredits: total, cumulative: round(points / total))
        }
    }

    /// Cumulative GPA including the current term's entries.
    static func projected(_ book: Gradebook) -> Double? {
        let term = gpa(book.entries), termCredits = credits(book.entries)
        let last = history(book).last
        let prevGpa = last?.cumulative ?? book.baselineGpa
        let prevCredits = last?.totalCredits ?? book.baselineCredits
        guard let term, termCredits > 0 else {
            if let g = prevGpa, let c = prevCredits, c > 0 { return round(g) }
            return nil
        }
        guard let g = prevGpa, let c = prevCredits, c > 0 else { return term }
        return round((g * c + term * termCredits) / (c + termCredits))
    }

    static func totalCredits(_ book: Gradebook) -> Double {
        (history(book).last?.totalCredits ?? book.baselineCredits ?? 0) + credits(book.entries)
    }
}

// MARK: - Graduation planner (local version of student/planner)

enum PlannerItemStatus: String, Codable, CaseIterable, Identifiable {
    case completed, inProgress = "in-progress", planned, failed
    var id: String { rawValue }
    var name: String {
        switch self {
        case .completed: return tr("已修畢", "Completed")
        case .inProgress: return tr("修課中", "In progress")
        case .planned: return tr("計畫修", "Planned")
        case .failed: return tr("未通過", "Failed")
        }
    }
    var colorHex: String {
        switch self {
        case .completed: return "#43A047"
        case .inProgress: return "#1E88E5"
        case .planned: return "#9E9E9E"
        case .failed: return "#E53935"
        }
    }
    var icon: String {
        switch self {
        case .completed: return "checkmark.circle.fill"
        case .inProgress: return "clock.fill"
        case .planned: return "circle.dashed"
        case .failed: return "xmark.circle.fill"
        }
    }
}

/// A requirement category, e.g. 系定必修 ≥ 60 credits.
struct PlannerFolder: Codable, Identifiable, Hashable {
    enum Metric: String, Codable, CaseIterable { case credits, courses }
    var id: String = UUID().uuidString
    var title: String
    /// 0 = no minimum / no maximum.
    var min: Double = 0
    var max: Double = 0
    var metric: Metric = .credits
    var colorHex: String = "#7C4DFF"
    var order: Int = 0
}

struct PlannerItem: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var credits: Double
    var rawID: String?
    /// "11510" style semester id, if known.
    var semester: String?
    var status: PlannerItemStatus = .planned
    var folderID: String?
    var note: String = ""
}

struct GraduationPlan: Codable, Equatable {
    var title: String = ""
    var department: String = ""
    var requiredCredits: Double = 128
    var enrollmentYear: Int?
    var folders: [PlannerFolder] = []
    var items: [PlannerItem] = []

    /// A typical NTHU undergraduate layout; every number is editable.
    static var template: GraduationPlan {
        var p = GraduationPlan()
        let palette = ["#7C4DFF", "#1E88E5", "#00897B", "#F4511E", "#8E24AA", "#FB8C00", "#43A047", "#6D4C41"]
        let defs: [(String, Double, Double, PlannerFolder.Metric)] = [
            ("校定必修（語文、體育等）", 0, 0, .credits),
            ("核心通識", 4 * 2, 0, .credits),
            ("選修通識", 0, 0, .credits),
            ("系定必修", 0, 0, .credits),
            ("系定選修", 0, 0, .credits),
            ("自由選修", 0, 0, .credits),
        ]
        p.folders = defs.enumerated().map { i, d in
            PlannerFolder(title: d.0, min: d.1, max: d.2, metric: d.3, colorHex: palette[i % palette.count], order: i)
        }
        return p
    }

    func items(in folder: PlannerFolder?) -> [PlannerItem] { items.filter { $0.folderID == folder?.id } }

    func credits(_ status: PlannerItemStatus, in folderID: String? = nil, all: Bool = true) -> Double {
        items.filter { $0.status == status && (all || $0.folderID == folderID) }.reduce(0) { $0 + $1.credits }
    }

    /// Progress value of a folder in its own metric (credits or course count), excluding failed items.
    func value(of folder: PlannerFolder, statuses: Set<PlannerItemStatus>) -> Double {
        let list = items.filter { $0.folderID == folder.id && statuses.contains($0.status) }
        return folder.metric == .credits ? list.reduce(0) { $0 + $1.credits } : Double(list.count)
    }
}

extension SharedStorage {
    private static let gradebookKey = "planning.gradebook.v1"
    private static let planKey = "planning.plan.v1"

    static func loadGradebook() -> Gradebook {
        guard let d = AppConstants.defaults.data(forKey: gradebookKey) else { return Gradebook() }
        return (try? JSONDecoder().decode(Gradebook.self, from: d)) ?? Gradebook()
    }
    static func saveGradebook(_ b: Gradebook) {
        if let d = try? JSONEncoder().encode(b) { AppConstants.defaults.set(d, forKey: gradebookKey) }
    }
    static func loadPlan() -> GraduationPlan? {
        guard let d = AppConstants.defaults.data(forKey: planKey) else { return nil }
        return try? JSONDecoder().decode(GraduationPlan.self, from: d)
    }
    static func savePlan(_ p: GraduationPlan) {
        if let d = try? JSONEncoder().encode(p) { AppConstants.defaults.set(d, forKey: planKey) }
    }
}
