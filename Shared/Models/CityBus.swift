import Foundation

// MARK: - API shapes (GET /citybus/routes, GET /citybus/departures)

enum CityBusCategory: String, Codable, CaseIterable, Identifiable {
    case city, intercity, pilot
    var id: String { rawValue }

    var name: String {
        switch self {
        case .city: return tr("市區公車", "City bus")
        case .intercity: return tr("國道客運", "Intercity")
        case .pilot: return tr("先導公車", "Pilot bus")
        }
    }

    var defaultColorHex: String {
        switch self {
        case .city: return "#1E88E5"
        case .intercity: return "#8E24AA"
        case .pilot: return "#00897B"
        }
    }
}

struct CityBusStopRef: Codable, Hashable {
    let id: String
    let nameZh: String
    let nameEn: String
    func name(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !nameEn.isEmpty ? nameEn : nameZh }
}

struct CityBusDirection: Codable, Hashable {
    let id: String
    let labelZh: String
    let labelEn: String
    let destinationZh: String
    let destinationEn: String
    let campusStops: [CityBusStopRef]

    func label(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !labelEn.isEmpty ? labelEn : labelZh }
    func destination(_ l: ResolvedLanguage = currentLanguage) -> String {
        l == .en && !destinationEn.isEmpty ? destinationEn : destinationZh
    }
}

struct CityBusRoute: Codable, Hashable, Identifiable {
    let id: String
    let category: CityBusCategory
    let nameZh: String
    let nameEn: String
    let operatorZh: String?
    let operatorEn: String?
    let directions: [CityBusDirection]

    func name(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !nameEn.isEmpty ? nameEn : nameZh }
    func operatorName(_ l: ResolvedLanguage = currentLanguage) -> String? {
        (l == .en ? operatorEn : nil) ?? operatorZh
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        category = (try? c.decode(CityBusCategory.self, forKey: .category)) ?? .city
        nameZh = (try? c.decode(String.self, forKey: .nameZh)) ?? id
        nameEn = (try? c.decode(String.self, forKey: .nameEn)) ?? ""
        operatorZh = try? c.decode(String.self, forKey: .operatorZh)
        operatorEn = try? c.decode(String.self, forKey: .operatorEn)
        directions = (try? c.decode([CityBusDirection].self, forKey: .directions)) ?? []
    }
}

struct CityBusRoutesResponse: Codable { let routes: [CityBusRoute] }

struct CityBusDepartureRaw: Codable, Hashable {
    struct Frequency: Codable, Hashable { let startTime: String; let endTime: String; let headwayMinutes: Int }
    let departureTime: String
    let minutes: Int?
    let dayOffset: Int?
    let realtime: Bool
    let kind: String?
    let frequency: Frequency?
    let status: String?
}

struct CityBusDeparturesResponse: Codable {
    let routeId: String
    let directionId: String
    let stopId: String
    let realtime: Bool
    /// "scheduled" | "no_timetable" | "no_service"
    let status: String
    let departures: [CityBusDepartureRaw]
}

// MARK: - App-side model

/// One route + direction at one campus stop, e.g. 「2 路 陽明交大→火車站 @ 清華大學」.
/// This is what the user pins.
struct CityBusStopLine: Codable, Hashable, Identifiable {
    let routeID: String
    let directionID: String
    let stopID: String
    let category: CityBusCategory
    let routeNameZh: String
    let routeNameEn: String
    let directionZh: String
    let directionEn: String
    let destinationZh: String
    let destinationEn: String
    let stopNameZh: String
    let stopNameEn: String

    var id: String { "\(routeID)|\(directionID)|\(stopID)" }

    func routeName(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !routeNameEn.isEmpty ? routeNameEn : routeNameZh }
    func direction(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !directionEn.isEmpty ? directionEn : directionZh }
    func destination(_ l: ResolvedLanguage = currentLanguage) -> String {
        l == .en && !destinationEn.isEmpty ? destinationEn : destinationZh
    }
    func stopName(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en && !stopNameEn.isEmpty ? stopNameEn : stopNameZh }

    var isAtGate: Bool { CityBusCatalog.gateStopNames.contains(stopNameZh) }
}

struct CityBusArrival: Hashable, Identifiable {
    let date: Date
    let realtime: Bool
    let approaching: Bool
    let frequencyText: String?
    var plate: String? = nil
    /// Live "bus has not left the terminal yet; expected departure" rather than an ETA.
    var isExpectedDeparture = false
    var isLastBus = false
    /// Estimated from an operator timetable (terminal departure + typical travel time).
    var isEstimated = false
    var id: Date { date }
}

/// GET /citybus/eta — live per-stop ETA for one route direction (city routes only).
struct CityBusETAResponse: Codable {
    struct Stop: Codable, Hashable {
        let stopId: String
        let etaSeconds: Int?
        /// TDX StopStatus: 0 normal, 1 not departed, 2 not stopping, 3 last bus passed, 4 no service today.
        let status: Int?
        let nextBusTime: String?
        let isLastBus: Bool?
        let plate: String?
    }
    struct Vehicle: Codable, Hashable { let plate: String?; let stopId: String? }
    let routeId: String
    let directionId: String
    let stops: [Stop]
    let vehicles: [Vehicle]?
    let realtime: Bool
    let reason: String?
    let updatedAt: String?
}

/// Result of loading a stop line's departures.
struct CityBusStatus: Hashable {
    enum Kind: String { case scheduled, noTimetable = "no_timetable", noService = "no_service", failed }
    let kind: Kind
    let realtime: Bool
    let arrivals: [CityBusArrival]
    let fetchedAt: Date
    /// Live note from TDX, e.g. 末班車已過 / 今日未營運.
    var liveNote: String? = nil
    /// Buses currently running this direction (from live data).
    var activeBuses: Int? = nil
    /// Explains where estimated times come from.
    var sourceNote: String? = nil

    var message: String? {
        if arrivals.isEmpty, let liveNote { return liveNote }
        switch kind {
        case .scheduled: return arrivals.isEmpty ? tr("近期沒有班次", "No upcoming buses") : nil
        case .noTimetable: return tr("無時刻表（請查詢客運官網）", "No timetable (check operator)")
        case .noService: return tr("今日停駛", "No service today")
        case .failed: return tr("無法載入", "Couldn't load")
        }
    }
}

enum CityBusCatalog {
    /// Stops that are at the main (光復路) gate or the north gate.
    static let gateStopNames: Set<String> = ["清華大學", "北校門", "清大北校門"]

    /// Expands routes into one entry per (direction, campus stop), removing duplicate directions.
    static func stopLines(from routes: [CityBusRoute]) -> [CityBusStopLine] {
        var seen = Set<String>()
        var result: [CityBusStopLine] = []
        for route in routes {
            for dir in route.directions {
                for stop in dir.campusStops {
                    let line = CityBusStopLine(
                        routeID: route.id, directionID: dir.id, stopID: stop.id, category: route.category,
                        routeNameZh: route.nameZh, routeNameEn: route.nameEn,
                        directionZh: dir.labelZh, directionEn: dir.labelEn,
                        destinationZh: dir.destinationZh, destinationEn: dir.destinationEn,
                        stopNameZh: stop.nameZh, stopNameEn: stop.nameEn)
                    if seen.insert(line.id).inserted { result.append(line) }
                }
            }
        }
        return result
    }

    /// Combines the timetable with live ETA: the live arrival goes first, followed by timetable runs
    /// that leave clearly after it (so the same bus is not listed twice).
    static func merge(timetable: CityBusStatus, eta: CityBusETAResponse?, stopID: String, now: Date = .now) -> CityBusStatus {
        guard let eta, eta.realtime, let stop = eta.stops.first(where: { $0.stopId == stopID }) else { return timetable }
        let active = eta.vehicles?.count
        var note: String?
        var live: CityBusArrival?
        switch stop.status ?? 0 {
        case 3: note = tr("末班車已過", "Last bus has passed")
        case 4: note = tr("今日未營運", "Not operating today")
        case 2: note = tr("本站不停靠", "Not stopping here")
        default: break
        }
        if let secs = stop.etaSeconds, secs >= 0 {
            live = CityBusArrival(date: now.addingTimeInterval(TimeInterval(secs)), realtime: true, approaching: secs < 60,
                                  frequencyText: nil, plate: stop.plate, isLastBus: stop.isLastBus ?? false)
        } else if let next = stop.nextBusTime, let date = parseLiveTime(next, now: now), date > now {
            live = CityBusArrival(date: date, realtime: true, approaching: false, frequencyText: nil,
                                  isExpectedDeparture: true, isLastBus: stop.isLastBus ?? false)
        }
        if note != nil && live == nil {
            return CityBusStatus(kind: timetable.kind, realtime: true, arrivals: [], fetchedAt: now, liveNote: note, activeBuses: active)
        }
        guard let live else {
            return CityBusStatus(kind: timetable.kind, realtime: true, arrivals: timetable.arrivals, fetchedAt: now, liveNote: note, activeBuses: active)
        }
        let rest = timetable.arrivals.filter { !$0.realtime && $0.date > live.date.addingTimeInterval(4 * 60) }
        return CityBusStatus(kind: .scheduled, realtime: true, arrivals: [live] + rest, fetchedAt: now, liveNote: note, activeBuses: active)
    }

    /// TDX NextBusTime is ISO-8601 ("2026-11-23T17:05:00+08:00") or "HH:mm".
    static func parseLiveTime(_ text: String, now: Date) -> Date? {
        if let m = minutes(fromClock: text) {
            var d = now.campusDate(atMinutes: m)
            if d < now.addingTimeInterval(-3600) { d = d.addingTimeInterval(86_400) }
            return d
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    static func status(from response: CityBusDeparturesResponse, now: Date = .now) -> CityBusStatus {
        let arrivals: [CityBusArrival] = response.departures.compactMap { d in
            let freq = d.frequency.map {
                tr("\($0.startTime)–\($0.endTime) 約每 \($0.headwayMinutes) 分一班", "Every ~\($0.headwayMinutes) min, \($0.startTime)–\($0.endTime)")
            }
            if let m = minutes(fromClock: d.departureTime) {
                let base = AppConstants.campusCalendar.date(byAdding: .day, value: d.dayOffset ?? 0, to: now.campusStartOfDay) ?? now
                var date = base.campusDate(atMinutes: m)
                if d.realtime, let mins = d.minutes { date = now.addingTimeInterval(TimeInterval(mins * 60)) }
                return CityBusArrival(date: date, realtime: d.realtime, approaching: d.status == "approaching", frequencyText: freq)
            }
            if let mins = d.minutes {
                return CityBusArrival(date: now.addingTimeInterval(TimeInterval(mins * 60)), realtime: d.realtime,
                                      approaching: d.status == "approaching", frequencyText: freq)
            }
            return nil
        }
        return CityBusStatus(kind: CityBusStatus.Kind(rawValue: response.status) ?? .scheduled,
                             realtime: response.realtime, arrivals: arrivals.sorted { $0.date < $1.date }, fetchedAt: now)
    }
}
