import Foundation

/// Raw item from `GET /acacalendar?start=…&end=…`.
struct RawAcademicEvent: Codable, Hashable {
    struct SelectionPeriod: Codable, Hashable {
        var startDate: String?
        var endDate: String?
    }
    var id: String
    var summary: String
    var date: String
    var courseSelectionPeriod: SelectionPeriod?
}

/// An entry on the school schedule: either from the official academic calendar or added by the user.
struct SchoolEvent: Codable, Identifiable, Hashable {
    var id: String
    var titleZh: String
    var titleEn: String
    var startDay: String   // yyyy-MM-dd
    var endDay: String     // yyyy-MM-dd (inclusive)
    var isCustom: Bool
    var colorHex: String?
    var note: String = ""
    /// Minutes since midnight; nil = all-day.
    var startMinutes: Int?
    /// Set for events read from the Mac's Calendar app (EventKit).
    var localCalendarID: String? = nil
    var localCalendarName: String? = nil
    /// Set for occurrences of a timetable item shown in 行事曆 (e.g. a weekly Group Meeting).
    var timetableItemID: String? = nil

    var isLocal: Bool { localCalendarID != nil }
    /// Has its own colour (the user's events, Mac calendars, timetable items).
    var hasOwnColor: Bool { isCustom || isLocal || timetableItemID != nil }

    func title(_ lang: ResolvedLanguage = currentLanguage) -> String {
        if lang == .en, !titleEn.isEmpty { return titleEn }
        return titleZh.isEmpty ? titleEn : titleZh
    }

    var startDate: Date { Self.day(startDay) ?? .distantPast }
    var endDate: Date { Self.day(endDay) ?? startDate }
    var isMultiDay: Bool { endDay != startDay }

    func covers(_ date: Date) -> Bool {
        let d = date.campusStartOfDay
        return startDate <= d && d <= endDate
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = AppConstants.campusTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func day(_ s: String) -> Date? { dayFormatter.date(from: s) }
    static func dayString(_ d: Date) -> String { dayFormatter.string(from: d) }

    /// Splits "行政會議 Administrative Committee Meeting" into its Chinese and English halves.
    static func splitBilingual(_ summary: String) -> (zh: String, en: String) {
        let scalars = Array(summary)
        var lastCJK = -1
        for (i, ch) in scalars.enumerated() where ch.unicodeScalars.contains(where: { (0x3000...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }) {
            lastCJK = i
        }
        guard lastCJK >= 0 else { return (summary, summary) }
        // English begins at the first ASCII letter after the last CJK character's closing bracket.
        var split = lastCJK + 1
        while split < scalars.count, !(scalars[split].isASCII && scalars[split].isLetter) { split += 1 }
        let zh = String(scalars[..<min(split, scalars.count)]).trimmingCharacters(in: .whitespaces)
        let en = split < scalars.count ? String(scalars[split...]).trimmingCharacters(in: .whitespaces) : ""
        return (zh, en.isEmpty ? zh : en)
    }

    init(id: String, titleZh: String, titleEn: String, startDay: String, endDay: String,
         isCustom: Bool, colorHex: String? = nil, note: String = "", startMinutes: Int? = nil,
         localCalendarID: String? = nil, localCalendarName: String? = nil) {
        self.id = id; self.titleZh = titleZh; self.titleEn = titleEn
        self.startDay = startDay; self.endDay = endDay; self.isCustom = isCustom
        self.colorHex = colorHex; self.note = note; self.startMinutes = startMinutes
        self.localCalendarID = localCalendarID; self.localCalendarName = localCalendarName
    }

    init(raw: RawAcademicEvent) {
        let parts = Self.splitBilingual(raw.summary)
        let start = raw.courseSelectionPeriod?.startDate ?? raw.date
        let end = raw.courseSelectionPeriod?.endDate ?? start
        self.init(id: raw.id, titleZh: parts.zh, titleEn: parts.en, startDay: start, endDay: end, isCustom: false)
    }

    /// Upcoming or ongoing events, sorted.
    static func upcoming(_ events: [SchoolEvent], from now: Date = .now, limit: Int = .max) -> [SchoolEvent] {
        let today = now.campusStartOfDay
        return Array(events.filter { $0.endDate >= today }
            .sorted { ($0.startDate, $0.startMinutes ?? -1) < ($1.startDate, $1.startMinutes ?? -1) }
            .prefix(limit))
    }
}
