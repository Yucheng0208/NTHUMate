import Foundation

enum APIError: LocalizedError {
    case badStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return tr("伺服器錯誤 (\(code))", "Server error (\(code))")
        case .invalidResponse: return tr("資料格式錯誤", "Unexpected response")
        }
    }
}

/// Thin client for the public NTHUMods API (services/api in this repo).
struct APIClient {
    var base: URL = AppConstants.apiBase
    var session: URLSession = .shared

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], timeout: TimeInterval = 15) async throws -> T {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw APIError.badStatus(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// GET on api.nthumods.com for extensions in other files.
    func getJSON<T: Decodable>(_ path: String, query: [URLQueryItem] = [], timeout: TimeInterval = 15) async throws -> T {
        try await get(path, query: query, timeout: timeout)
    }

    // MARK: Bus

    func fetchBus(timeout: TimeInterval = 15) async throws -> BusData {
        try await get("bus", timeout: timeout)
    }

    /// Network first, falling back to cache / bundled data. Saves fresh data to the App Group.
    func busDataWithFallback(timeout: TimeInterval = 10) async -> BusData? {
        if let direct = try? await CampusBusScraper.fetch() {
            SharedStorage.saveBusCache(direct)
            return direct
        }
        guard nthumodsEnabled else { return SharedStorage.busDataOffline() }
        do {
            let data = try await fetchBus(timeout: timeout)
            SharedStorage.saveBusCache(data)
            return data
        } catch {
            return SharedStorage.busDataOffline()
        }
    }

    // MARK: City / intercity buses (TDX via /citybus)

    func fetchCityBusRoutes() async throws -> [CityBusRoute] {
        let response: CityBusRoutesResponse = try await get("citybus/routes")
        return response.routes
    }

    func fetchCityBusETA(routeID: String, directionID: String, timeout: TimeInterval = 12) async -> CityBusETAResponse? {
        try? await get("citybus/eta", query: [
            URLQueryItem(name: "route_id", value: routeID),
            URLQueryItem(name: "direction_id", value: directionID),
        ], timeout: timeout)
    }

    /// Timetable + live ETA (city routes), merged. Intercity routes have no live feed upstream.
    func fetchLiveCityBusStatus(_ line: CityBusStopLine, limit: Int = 6, timeout: TimeInterval = 12,
                                eta prefetched: CityBusETAResponse?? = nil) async -> CityBusStatus {
        let useRemote = nthumodsEnabled
        async let departures = useRemote ? fetchCityBusStatus(line, limit: limit, timeout: timeout)
                                         : CityBusStatus(kind: .scheduled, realtime: false, arrivals: [], fetchedAt: .now)
        async let staticRoute = CityBusTimetableStore.shared.route(line.routeID)
        let eta: CityBusETAResponse?
        if let prefetched { eta = prefetched }
        else if line.category == .intercity || !useRemote { eta = nil }
        else { eta = await fetchCityBusETA(routeID: line.routeID, directionID: line.directionID, timeout: timeout) }
        var timetable = await departures
        // `/departures` drops the timetable when live data exists; rebuild it from the static file.
        if let route = await staticRoute {
            let times = route.upcoming(direction: line.directionID, stopID: line.stopID, limit: limit)
            if !times.isEmpty || timetable.arrivals.allSatisfy(\.realtime) {
                timetable = CityBusStatus(
                    kind: times.isEmpty ? timetable.kind : .scheduled, realtime: false,
                    arrivals: times.map { CityBusArrival(date: $0, realtime: false, approaching: false, frequencyText: nil) },
                    fetchedAt: .now)
            }
        }
        // Intercity routes without a TDX timetable: estimate from the operator's published timetable.
        if timetable.arrivals.isEmpty, let op = OperatorTimetable.forLine(line) {
            timetable = CityBusStatus(
                kind: .scheduled, realtime: false,
                arrivals: op.upcoming(limit: limit).map {
                    CityBusArrival(date: $0, realtime: false, approaching: false, frequencyText: nil, isEstimated: true)
                },
                fetchedAt: .now, sourceNote: op.note)
        }
        return CityBusCatalog.merge(timetable: timetable, eta: eta, stopID: line.stopID)
    }

    func fetchCityBusStatus(_ line: CityBusStopLine, limit: Int = 4, timeout: TimeInterval = 15) async -> CityBusStatus {
        do {
            let response: CityBusDeparturesResponse = try await get("citybus/departures", query: [
                URLQueryItem(name: "route_id", value: line.routeID),
                URLQueryItem(name: "direction_id", value: line.directionID),
                URLQueryItem(name: "stop_id", value: line.stopID),
                URLQueryItem(name: "limit", value: String(limit)),
            ], timeout: timeout)
            return CityBusCatalog.status(from: response)
        } catch {
            return CityBusStatus(kind: .failed, realtime: false, arrivals: [], fetchedAt: .now)
        }
    }

    // MARK: Courses

    func fetchSemesters() async throws -> [Semester] {
        try await get("semesters")
    }

    func fetchCourses(ids: [String]) async throws -> [Course] {
        guard !ids.isEmpty else { return [] }
        var all: [Course] = []
        for chunk in stride(from: 0, to: ids.count, by: 80).map({ Array(ids[$0..<min($0 + 80, ids.count)]) }) {
            let batch: [Course] = try await get("course", query: chunk.map { URLQueryItem(name: "courses", value: $0) })
            all += batch
        }
        return all
    }

    private struct SearchResponse: Decodable {
        struct Payload: Decodable { let hits: [Course] }
        let success: Bool
        let data: Payload?
    }

    func searchCourses(_ text: String, semester: String, limit: Int = 40) async throws -> [Course] {
        let response: SearchResponse = try await get("search", query: [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "filters", value: "semester=\(semester)"),
        ])
        return response.data?.hits ?? []
    }

    // MARK: Academic calendar

    func fetchAcademicCalendar(from start: Date, to end: Date) async throws -> [SchoolEvent] {
        let raw: [RawAcademicEvent] = try await get("acacalendar", query: [
            URLQueryItem(name: "start", value: SchoolEvent.dayString(start)),
            URLQueryItem(name: "end", value: SchoolEvent.dayString(end)),
        ])
        return raw.map(SchoolEvent.init(raw:))
    }
}

/// Parses course IDs from an NTHUMods share / calendar link
/// (`…?semester_11510=11510CS%20135700,11510EE%20230100`) or from plain text (one ID per line or comma).
enum TimetableImport {
    static func parse(_ text: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let components = URLComponents(string: trimmed), let items = components.queryItems,
           items.contains(where: { $0.name.hasPrefix("semester_") }) {
            for item in items where item.name.hasPrefix("semester_") {
                let semester = String(item.name.dropFirst("semester_".count))
                let ids = (item.value ?? "").split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
                result[semester, default: []] += ids
            }
            return result
        }
        let separators = CharacterSet(charactersIn: ",\n;")
        for piece in trimmed.components(separatedBy: separators) {
            let id = piece.trimmingCharacters(in: .whitespaces)
            guard id.count >= 6, Int(id.prefix(5)) != nil else { continue }
            result[String(id.prefix(5)), default: []].append(id)
        }
        return result
    }
}
