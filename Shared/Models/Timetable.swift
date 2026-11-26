import Foundation

/// A run of consecutive periods of one course on one day, e.g. Tuesday 3–4 at 台達館105.
struct CourseSlot: Hashable {
    let day: Int
    let codes: [String]
    let venue: String
}

/// One block drawn on the timetable — a course slot or a custom item — with resolved clock times.
struct TimetableEntry: Identifiable, Hashable {
    let id: String
    let sourceID: String
    let title: String
    let location: String
    let detail: String
    let day: Int
    let start: Int
    let end: Int
    /// Position in the semester list, used to pick a palette colour.
    let colorIndex: Int
    let isCustom: Bool
    let periodCodes: [String]
    /// One-off entries only: the day it happens (start of day). Recurring entries repeat every week.
    var date: Date? = nil

    /// Whether this entry happens on `day` (its weekday, and its date for one-off entries).
    func occurs(on day: Date) -> Bool {
        guard self.day == day.campusWeekdayIndex else { return false }
        guard let date else { return true }
        return AppConstants.campusCalendar.isDate(date, inSameDayAs: day)
    }

    var timeText: String { "\(clockString(fromMinutes: start))–\(clockString(fromMinutes: end))" }

    func startDate(on day: Date) -> Date { day.campusDate(atMinutes: start) }
    func endDate(on day: Date) -> Date { day.campusDate(atMinutes: end) }
}

enum TimetableBuilder {
    static let dayLetters: [Character] = ["M", "T", "W", "R", "F", "S", "U"]
    static let periodOrder: [String] = PeriodTime.nthuDefault.map(\.code)

    /// Splits strings like "T3T4R7" into grouped consecutive slots.
    static func slots(for course: Course) -> [CourseSlot] {
        var result: [CourseSlot] = []
        for (index, raw) in course.times.enumerated() {
            let text = raw.trimmingCharacters(in: .whitespaces)
            let venue = index < course.venues.count ? course.venues[index] : ""
            let chars = Array(text)
            var pairs: [(day: Int, code: String)] = []
            var i = 0
            while i + 1 < chars.count {
                if let day = dayLetters.firstIndex(of: chars[i]) {
                    pairs.append((day, String(chars[i + 1]).lowercased()))
                }
                i += 2
            }
            var group: [(day: Int, code: String)] = []
            func flush() {
                if let first = group.first {
                    result.append(CourseSlot(day: first.day, codes: group.map(\.code), venue: venue))
                }
                group = []
            }
            for pair in pairs {
                if let last = group.last,
                   last.day == pair.day,
                   let li = periodOrder.firstIndex(of: last.code),
                   let ci = periodOrder.firstIndex(of: pair.code),
                   ci == li + 1 {
                    group.append(pair)
                } else {
                    flush()
                    group = [pair]
                }
            }
            flush()
        }
        return result
    }

    /// Resolves courses and custom items into drawable entries using the user's period table.
    /// Monday 00:00 to the next Monday 00:00 of the week containing `date` (campus time).
    static func week(of date: Date) -> Range<Date> {
        let start = date.campusStartOfDay.addingTimeInterval(-TimeInterval(date.campusWeekdayIndex) * 86_400)
        let end = AppConstants.campusCalendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        return start..<end
    }

    /// Resolves courses and custom items into drawable entries using the user's period table.
    /// One-off items are included only when their date falls in `oneOffWindow` (by default, the current week),
    /// so the weekly grid shows a talk only in the week it happens.
    static func entries(courses: [Course], custom: [CustomTimetableItem], settings: AppSettings,
                        language: ResolvedLanguage = currentLanguage,
                        oneOffWindow: Range<Date>? = nil) -> [TimetableEntry] {
        let window = oneOffWindow ?? week(of: .now)
        var list: [TimetableEntry] = []
        for (index, course) in courses.enumerated() {
            for (n, slot) in slots(for: course).enumerated() {
                guard let first = settings.period(code: slot.codes.first ?? ""),
                      let last = settings.period(code: slot.codes.last ?? "") else { continue }
                list.append(TimetableEntry(
                    id: "\(course.rawID)#\(n)", sourceID: course.rawID,
                    title: course.name(language), location: slot.venue,
                    detail: course.teachers(language),
                    day: slot.day, start: first.start, end: last.end,
                    colorIndex: index, isCustom: false, periodCodes: slot.codes))
            }
        }
        for (n, item) in custom.enumerated() {
            if let date = item.date, !window.contains(date) { continue }
            list.append(TimetableEntry(
                id: item.id, sourceID: item.id, title: item.title, location: item.location,
                detail: item.note, day: item.date?.campusWeekdayIndex ?? item.day, start: item.start, end: max(item.end, item.start + 10),
                colorIndex: courses.count + n, isCustom: true, periodCodes: [], date: item.date))
        }
        return list.sorted { ($0.day, $0.start) < ($1.day, $1.start) }
    }

    static func entries(on date: Date, from all: [TimetableEntry]) -> [TimetableEntry] {
        all.filter { $0.occurs(on: date) }.sorted { $0.start < $1.start }
    }

    enum Status { case ongoing, upcoming }

    /// The class happening now, or the next one within the coming 7 days.
    static func currentOrNext(from all: [TimetableEntry], now: Date = .now)
        -> (entry: TimetableEntry, start: Date, end: Date, status: Status)? {
        guard !all.isEmpty else { return nil }
        let calendar = AppConstants.campusCalendar
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now.campusStartOfDay) else { continue }
            for entry in entries(on: day, from: all) {
                let s = entry.startDate(on: day), e = entry.endDate(on: day)
                if s <= now && now < e { return (entry, s, e, .ongoing) }
                if s > now { return (entry, s, e, .upcoming) }
            }
        }
        return nil
    }

    /// Days to show as columns: Mon–Fri, plus weekend days when enabled or when something is scheduled.
    static func visibleDays(for entries: [TimetableEntry], showWeekend: Bool) -> [Int] {
        var days = [0, 1, 2, 3, 4]
        if showWeekend || entries.contains(where: { $0.day == 5 }) { days.append(5) }
        if showWeekend || entries.contains(where: { $0.day == 6 }) { days.append(6) }
        return days
    }
}
