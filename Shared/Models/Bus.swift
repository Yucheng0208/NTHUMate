import Foundation

// MARK: - Raw API shape (GET https://api.nthumods.com/bus)

struct BusLineInfo: Codable, Hashable {
    var direction: String?
    var duration: String?
    var weekendSchedule: String?
}

struct RawBusDeparture: Codable, Hashable {
    var time: String
    var description: String?
    var route: String?
    var depStop: String?
    var line: String?
    var type: String?

    enum CodingKeys: String, CodingKey {
        case time, description, route, line, type
        case depStop = "dep_stop"
    }
}

struct BusData: Codable {
    struct MainDay: Codable {
        var towardTSMC: [RawBusDeparture]
        var towardMainGate: [RawBusDeparture]
        enum CodingKeys: String, CodingKey {
            case towardTSMC = "toward_TSMC_building", towardMainGate = "toward_main_gate"
        }
    }
    struct NandaDay: Codable {
        var towardNanda: [RawBusDeparture]
        var towardMainCampus: [RawBusDeparture]
        enum CodingKeys: String, CodingKey {
            case towardNanda = "toward_south_campus", towardMainCampus = "toward_main_campus"
        }
    }
    struct Main: Codable {
        var towardTSMCInfo: BusLineInfo?
        var towardMainGateInfo: BusLineInfo?
        var weekday: MainDay
        var weekend: MainDay
        enum CodingKeys: String, CodingKey {
            case towardTSMCInfo = "toward_TSMC_building_info", towardMainGateInfo = "toward_main_gate_info"
            case weekday, weekend
        }
    }
    struct Nanda: Codable {
        var towardNandaInfo: BusLineInfo?
        var towardMainCampusInfo: BusLineInfo?
        var weekday: NandaDay
        var weekend: NandaDay
        enum CodingKeys: String, CodingKey {
            case towardNandaInfo = "toward_south_campus_info", towardMainCampusInfo = "toward_main_campus_info"
            case weekday, weekend
        }
    }
    var main: Main
    var nanda: Nanda
}

// MARK: - Lines

enum BusLine: String, CaseIterable, Codable, Identifiable, Hashable {
    case red, green, route1, route2

    var id: String { rawValue }
    var isCampus: Bool { self == .red || self == .green }

    static let defaultColors: [String: String] = [
        "red": "#F44336", "green": "#4CAF50", "route1": "#7C4DFF", "route2": "#FF9800",
    ]

    var name: String {
        switch self {
        case .red: return tr("紅線", "Red Line")
        case .green: return tr("綠線", "Green Line")
        case .route1: return tr("路線一", "Route 1")
        case .route2: return tr("路線二", "Route 2")
        }
    }

    var shortName: String {
        switch self {
        case .red: return tr("紅", "R")
        case .green: return tr("綠", "G")
        case .route1: return "1"
        case .route2: return "2"
        }
    }

    var viaText: String {
        switch self {
        case .red: return tr("經人社院/生科院", "via CHSS/CLS")
        case .green: return tr("經奕園/南門停車場", "via Yi Pavilion")
        case .route1: return tr("經台積館", "via TSMC Bldg.")
        case .route2: return tr("經教育學院", "via COE Bldg.")
        }
    }
}

enum BusDirection: String, CaseIterable, Codable, Identifiable {
    /// Toward TSMC Building (campus) / toward Nanda (inter-campus).
    case up
    /// Toward the main gate (campus) / toward the main campus (inter-campus).
    case down

    var id: String { rawValue }

    func name(campus: Bool) -> String {
        switch (self, campus) {
        case (.up, true): return tr("往台積館", "To TSMC Bldg.")
        case (.down, true): return tr("往北校門", "To Main Gate")
        case (.up, false): return tr("往南大校區", "To Nanda")
        case (.down, false): return tr("往校本部", "To Main Campus")
        }
    }
}

enum BusGroup: String, CaseIterable, Identifiable, Codable {
    case campus, nanda
    var id: String { rawValue }
    var lines: [BusLine] { self == .campus ? [.red, .green] : [.route1, .route2] }
    var name: String { self == .campus ? tr("校園公車", "Campus Shuttle") : tr("南大區間車", "Nanda Shuttle") }
}

/// Stop list and minutes between stops, ported from `campusBusLines.ts`.
struct BusRoute {
    let stopsZh: [String]
    let stopsEn: [String]
    let timings: [Int]

    func stops(_ lang: ResolvedLanguage = currentLanguage) -> [String] { lang == .zh ? stopsZh : stopsEn }

    static func route(for line: BusLine, direction: BusDirection) -> BusRoute {
        switch (line, direction) {
        case (.red, .up):
            return BusRoute(stopsZh: ["北校門口", "綜二館", "楓林小徑", "人社院/生科院", "台積館"],
                            stopsEn: ["North Main Gate", "General Bldg. II", "Maple Path", "CHSS/CLS Bldg.", "TSMC Bldg."],
                            timings: [1, 2, 3, 2])
        case (.red, .down):
            return BusRoute(stopsZh: ["台積館", "南門停車場", "奕園停車場", "綜二館", "北校門口"],
                            stopsEn: ["TSMC Bldg.", "South Gate Parking", "Yi Pavilion Parking", "General Bldg. II", "North Main Gate"],
                            timings: [1, 1, 3, 1])
        case (.green, .up):
            return BusRoute(stopsZh: ["北校門口", "綜二館", "楓林小徑", "奕園停車場", "南門停車場", "台積館"],
                            stopsEn: ["North Main Gate", "General Bldg. II", "Maple Path", "Yi Pavilion Parking", "South Gate Parking", "TSMC Bldg."],
                            timings: [1, 2, 2, 1, 1])
        case (.green, .down):
            return BusRoute(stopsZh: ["台積館", "人社院/生科院", "綜二館", "北校門口"],
                            stopsEn: ["TSMC Bldg.", "CHSS/CLS Bldg.", "General Bldg. II", "North Main Gate"],
                            timings: [2, 4, 1])
        case (.route1, .up):
            return BusRoute(stopsZh: ["北校門口", "綜二館", "人社院/生科院", "台積館(經寶山路)", "南大校區"],
                            stopsEn: ["North Main Gate", "General Bldg. II", "CHSS/CLS Bldg.", "TSMC Bldg. (Baoshan Rd.)", "Nanda Campus"],
                            timings: [1, 3, 2, 10])
        case (.route1, .down):
            return BusRoute(stopsZh: ["南大校區", "台積館(經寶山路)", "人社院/生科院", "綜二館", "北校門口"],
                            stopsEn: ["Nanda Campus", "TSMC Bldg. (Baoshan Rd.)", "CHSS/CLS Bldg.", "General Bldg. II", "North Main Gate"],
                            timings: [10, 2, 3, 1])
        case (.route2, .up):
            return BusRoute(stopsZh: ["北校門口", "綜二館", "奕園停車場", "教育學院/南門停車場", "南大校區"],
                            stopsEn: ["North Main Gate", "General Bldg. II", "Yi Pavilion Parking", "COE Bldg./South Gate", "Nanda Campus"],
                            timings: [1, 2, 1, 10])
        case (.route2, .down):
            return BusRoute(stopsZh: ["南大校區", "教育學院/南門停車場", "奕園停車場", "綜二館", "北校門口"],
                            stopsEn: ["Nanda Campus", "COE Bldg./South Gate", "Yi Pavilion Parking", "General Bldg. II", "North Main Gate"],
                            timings: [10, 1, 2, 1])
        }
    }
}

// MARK: - Departures

struct BusDeparture: Identifiable, Hashable {
    let line: BusLine
    let direction: BusDirection
    /// Departure time from `startStopIndex`.
    let time: Date
    let startStopIndex: Int
    let rawDescription: String
    let notes: [String]

    var id: String { "\(line.rawValue)-\(direction.rawValue)-\(time.timeIntervalSince1970)" }
    var route: BusRoute { .route(for: line, direction: direction) }

    /// Estimated arrival at stop `index`, or nil when the bus starts after that stop.
    func arrival(atStop index: Int) -> Date? {
        guard index >= startStopIndex else { return nil }
        let t = route.timings
        let minutes = (startStopIndex..<index).reduce(0) { $0 + (($1 < t.count) ? t[$1] : 0) }
        return time.addingTimeInterval(TimeInterval(minutes * 60))
    }

    var startStopName: String { route.stops()[min(startStopIndex, route.stopsZh.count - 1)] }
}

enum BusSchedule {
    /// Translates the official Chinese notes.
    static func notes(for description: String, depStop: String?, language: ResolvedLanguage = currentLanguage) -> [String] {
        var notes: [String] = []
        let d = description
        if d.contains("83") { notes.append(tr("付費市區公車 83 號", "Paid city bus 83", language)) }
        if d.contains("週五停駛") { notes.append(tr("週五停駛", "No service Fri", language)) }
        if d.contains("大型巴士") { notes.append(tr("大型巴士", "Large bus", language)) }
        if d.contains("週六有行駛") { notes.append(tr("週六行駛", "Runs Sat", language)) }
        if depStop?.trimmingCharacters(in: .whitespaces) == "綜二" { notes.append(tr("綜二發車", "Departs Gen. II", language)) }
        let known = ["83", "週五停駛", "大型巴士", "週六有行駛", "此為付費市區公車", "公車直達兩校區"]
        if !d.isEmpty, !known.contains(where: d.contains), language == .zh { notes.append(d) }
        return notes
    }

    static func isWeekend(_ date: Date) -> Bool { date.campusWeekdayIndex >= 5 }

    /// All departures for `date`, for the given lines and direction, sorted by time.
    static func departures(_ data: BusData, lines: Set<BusLine>, direction: BusDirection,
                           on date: Date = .now, weekendOverride: Bool? = nil) -> [BusDeparture] {
        let weekend = weekendOverride ?? isWeekend(date)
        let isFriday = weekendOverride == nil && date.campusWeekdayIndex == 4
        var result: [BusDeparture] = []

        let mainDay = weekend ? data.main.weekend : data.main.weekday
        let campus = direction == .up ? mainDay.towardTSMC : mainDay.towardMainGate
        for raw in campus {
            guard let line = BusLine(rawValue: raw.line ?? ""), lines.contains(line),
                  let m = minutes(fromClock: raw.time) else { continue }
            let dep = raw.depStop?.trimmingCharacters(in: .whitespaces) ?? ""
            let start = (direction == .up && dep == "綜二") ? 1 : 0
            result.append(BusDeparture(line: line, direction: direction, time: date.campusDate(atMinutes: m),
                                       startStopIndex: start, rawDescription: raw.description ?? "",
                                       notes: notes(for: raw.description ?? "", depStop: raw.depStop)))
        }

        let nandaDay = weekend ? data.nanda.weekend : data.nanda.weekday
        let inter = direction == .up ? nandaDay.towardNanda : nandaDay.towardMainCampus
        for raw in inter {
            let desc = raw.description ?? ""
            let line: BusLine = (raw.type == "route2" || desc.contains("路線二")) ? .route2 : .route1
            guard lines.contains(line), let m = minutes(fromClock: raw.time) else { continue }
            if isFriday && desc.contains("週五停駛") { continue }
            result.append(BusDeparture(line: line, direction: direction, time: date.campusDate(atMinutes: m),
                                       startStopIndex: 0, rawDescription: desc,
                                       notes: notes(for: desc, depStop: nil)))
        }
        return result.sorted { $0.time < $1.time }
    }

    /// Departures still to come, rolling over to the next day when today is done.
    static func upcoming(_ data: BusData, lines: Set<BusLine>, direction: BusDirection,
                         now: Date = .now, limit: Int = 5) -> [BusDeparture] {
        var list = departures(data, lines: lines, direction: direction, on: now).filter { $0.time > now }
        if list.count < limit,
           let tomorrow = AppConstants.campusCalendar.date(byAdding: .day, value: 1, to: now.campusStartOfDay) {
            list += departures(data, lines: lines, direction: direction, on: tomorrow)
        }
        return Array(list.prefix(limit))
    }

    static func serviceInfo(_ data: BusData, group: BusGroup, direction: BusDirection) -> BusLineInfo? {
        switch (group, direction) {
        case (.campus, .up): return data.main.towardTSMCInfo
        case (.campus, .down): return data.main.towardMainGateInfo
        case (.nanda, .up): return data.nanda.towardNandaInfo
        case (.nanda, .down): return data.nanda.towardMainCampusInfo
        }
    }
}
