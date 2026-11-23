import Foundation

/// Timetables published by operators for intercity routes that TDX gives no schedule for.
/// Operators only list terminal departures, so times at the campus stop are estimated
/// by adding a typical travel time.
struct OperatorTimetable {
    let routeID: String
    let directionID: String
    let operatorName: String
    let sourceURL: URL
    let originZh: String
    let originEn: String
    /// Typical minutes from the origin terminal to the NTHU stop.
    let minutesToCampus: Int
    let weekday: [String]
    let weekend: [String]

    func departures(on date: Date) -> [Int] {
        (date.campusWeekdayIndex >= 5 ? weekend : weekday).compactMap(minutes(fromClock:))
    }

    /// Estimated arrivals at the campus stop, today and the next two days.
    func upcoming(now: Date = .now, limit: Int = 8) -> [Date] {
        var list: [Date] = []
        for offset in -1...2 {
            guard let day = AppConstants.campusCalendar.date(byAdding: .day, value: offset, to: now.campusStartOfDay) else { continue }
            list += departures(on: day).map { day.addingTimeInterval(TimeInterval(($0 + minutesToCampus) * 60)) }
        }
        return Array(list.filter { $0 > now.addingTimeInterval(-60) }.sorted().prefix(limit))
    }

    var note: String {
        tr("依\(operatorName)官網時刻表推估：\(originZh)發車後約 \(minutesToCampus) 分鐘到清華大學站，實際依路況而定。",
           "Estimated from \(operatorName)'s timetable: about \(minutesToCampus) min from \(originEn) to the NTHU stop; traffic varies.")
    }

    static func forLine(_ line: CityBusStopLine) -> OperatorTimetable? {
        all.first { $0.routeID == line.routeID && $0.directionID == line.directionID }
    }

    // MARK: - 豪泰客運 2011 臺北轉運站 ↔ 新竹轉運站 (https://www.howtai.com.tw/shift)

    /// Mon–Fri, same list from both terminals: every 15 min 06:00–20:00, every 30 min to 23:30.
    private static let howtaiWeekday: [String] =
        stride(from: 6 * 60, through: 20 * 60, by: 15).map { clockString(fromMinutes: $0) }
        + stride(from: 20 * 60 + 30, through: 23 * 60 + 30, by: 30).map { clockString(fromMinutes: $0) }

    private static let howtaiWeekendFromTaipei: [String] = """
    06:00 06:12 06:24 06:36 06:48 07:00 07:10 07:20 07:30 07:40 07:50 08:00 08:10 08:20 08:30 08:40 08:50 09:00
    09:10 09:20 09:30 09:40 09:50 10:00 10:15 10:30 10:45 11:00 11:15 11:30 11:45 12:00 12:15 12:30 12:45 13:00
    13:15 13:30 13:45 14:00 14:15 14:30 14:45 15:00 15:15 15:30 15:45 16:00 16:15 16:30 16:45 17:00 17:15 17:30
    17:45 18:00 18:10 18:20 18:30 18:40 18:50 19:00 19:10 19:20 19:30 19:40 19:50 20:00 20:10 20:20 20:30 20:40
    20:50 21:00 21:15 21:30 21:45 22:00 22:15 22:30 22:45 23:00 23:30 23:59
    """.split(whereSeparator: \.isWhitespace).map(String.init)

    private static let howtaiWeekendFromHsinchu: [String] = """
    06:00 06:15 06:30 06:45 07:00 07:12 07:24 07:36 07:48 08:00 08:10 08:20 08:30 08:40 08:50 09:00 09:10 09:20
    09:30 09:40 09:50 10:00 10:10 10:20 10:30 10:40 10:50 11:00 11:10 11:20 11:30 11:40 11:50 12:00 12:10 12:20
    12:30 12:40 12:50 13:00 13:10 13:20 13:30 13:40 13:50 14:00 14:15 14:30 14:45 15:00 15:10 15:20 15:30 15:40
    15:50 16:00 16:10 16:20 16:30 16:45 17:00 17:15 17:30 17:45 18:00 18:15 18:30 18:45 19:00 19:15 19:30 19:45
    20:00 20:15 20:30 20:45 21:00 21:15 21:30 22:00 22:30 23:00 23:30 23:59
    """.split(whereSeparator: \.isWhitespace).map(String.init)

    static let all: [OperatorTimetable] = [
        // 新竹轉運站 → 臺北: 清華大學 (光復路) is the first stop after the terminal.
        OperatorTimetable(routeID: "intercity-thb2011", directionID: "THB2011-1", operatorName: "豪泰客運",
                          sourceURL: URL(string: "https://www.howtai.com.tw/shift")!,
                          originZh: "新竹轉運站", originEn: "Hsinchu Transfer Station", minutesToCampus: 12,
                          weekday: howtaiWeekday, weekend: howtaiWeekendFromHsinchu),
        // 臺北 → 新竹轉運站: 清華大學 comes shortly before the Hsinchu terminal.
        OperatorTimetable(routeID: "intercity-thb2011", directionID: "THB2011-0", operatorName: "豪泰客運",
                          sourceURL: URL(string: "https://www.howtai.com.tw/shift")!,
                          originZh: "臺北轉運站", originEn: "Taipei Bus Station", minutesToCampus: 70,
                          weekday: howtaiWeekday, weekend: howtaiWeekendFromTaipei),
    ]
}
