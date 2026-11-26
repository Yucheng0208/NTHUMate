import Foundation

/// JSON-in-UserDefaults storage inside the App Group, readable from the app and the widgets.
enum SharedStorage {
    private enum Key {
        static let settings = "settings.v1"
        static let selections = "timetable.selections.v1"     // [semester: [raw_id]]
        static let courseCache = "timetable.courseCache.v1"    // [raw_id: Course]
        static let customItems = "timetable.customItems.v1"    // [CustomTimetableItem]
        static let semester = "timetable.semester.v1"          // String
        static let semesters = "semesters.cache.v1"            // [Semester]
        static let busCache = "bus.cache.v1"                   // BusData
        static let busCacheDate = "bus.cacheDate.v1"
        static let schoolEvents = "schedule.school.v1"         // [SchoolEvent]
        static let customEvents = "schedule.custom.v1"         // [SchoolEvent]
        static let hiddenSchoolEvents = "schedule.hidden.v1"   // [String]
        static let localEvents = "schedule.local.v1"           // [SchoolEvent] from the Mac Calendar app
        static let cityBusRoutes = "citybus.routes.v1"         // [CityBusRoute]
        static let cityBusPins = "citybus.pins.v1"             // [CityBusStopLine]
        static let bikeStations = "bike.stations.v1"           // [BikeStation]
        static let bikeStationsDate = "bike.stationsDate.v1"
        static let bikePins = "bike.pins.v1"                   // [String] station keys
        static let talks = "talks.v1"                          // [DepartmentTalk] for the chosen department
    }

    // MARK: Bike share

    static func loadBikeStations() -> [BikeStation] { load([BikeStation].self, Key.bikeStations) ?? [] }
    static func saveBikeStations(_ v: [BikeStation]) {
        save(v, Key.bikeStations)
        defaults.set(Date(), forKey: Key.bikeStationsDate)
    }
    static var bikeStationsDate: Date? { defaults.object(forKey: Key.bikeStationsDate) as? Date }

    static func loadBikePins() -> [String] { load([String].self, Key.bikePins) ?? [] }
    static func saveBikePins(_ v: [String]) { save(v, Key.bikePins) }

    // MARK: Department talks (for widgets)

    static func loadTalks() -> [DepartmentTalk] { load([DepartmentTalk].self, Key.talks) ?? [] }
    static func saveTalks(_ v: [DepartmentTalk]) { save(v, Key.talks) }

    // MARK: City / intercity buses

    static func loadCityBusRoutes() -> [CityBusRoute] { load([CityBusRoute].self, Key.cityBusRoutes) ?? [] }
    static func saveCityBusRoutes(_ v: [CityBusRoute]) { save(v, Key.cityBusRoutes) }

    /// Pinned stop lines, in the user's order.
    static func loadCityBusPins() -> [CityBusStopLine] { load([CityBusStopLine].self, Key.cityBusPins) ?? [] }
    static func saveCityBusPins(_ v: [CityBusStopLine]) { save(v, Key.cityBusPins) }

    private static var defaults: SharedDefaults { AppConstants.defaults }
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? encoder.encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: Health check

    /// The app stamps this on every launch. If a widget cannot see it, the App Group is not shared
    /// (usually because the build is ad-hoc signed without a development team).
    static func markAppLaunched() { defaults.set(Date(), forKey: "app.lastLaunch.v1") }
    static var appHasWrittenData: Bool { defaults.isShared && defaults.object(forKey: "app.lastLaunch.v1") != nil }

    // MARK: Settings

    static func loadSettings() -> AppSettings { load(AppSettings.self, Key.settings) ?? AppSettings() }
    static func saveSettings(_ s: AppSettings) { save(s, Key.settings) }

    // MARK: Timetable

    static func loadSelections() -> [String: [String]] { load([String: [String]].self, Key.selections) ?? [:] }
    static func saveSelections(_ v: [String: [String]]) { save(v, Key.selections) }

    static func loadCourseCache() -> [String: Course] { load([String: Course].self, Key.courseCache) ?? [:] }
    static func saveCourseCache(_ v: [String: Course]) { save(v, Key.courseCache) }

    static func loadCustomItems() -> [CustomTimetableItem] { load([CustomTimetableItem].self, Key.customItems) ?? [] }
    static func saveCustomItems(_ v: [CustomTimetableItem]) { save(v, Key.customItems) }

    static func loadSemesterID() -> String? { defaults.string(forKey: Key.semester) }
    static func saveSemesterID(_ id: String) { defaults.set(id, forKey: Key.semester) }

    static func loadSemesters() -> [Semester] { load([Semester].self, Key.semesters) ?? [] }
    static func saveSemesters(_ v: [Semester]) { save(v, Key.semesters) }

    /// Courses selected for the active semester, in the user's order.
    static func activeCourses() -> [Course] {
        guard let semester = loadSemesterID() else { return [] }
        let cache = loadCourseCache()
        return (loadSelections()[semester] ?? []).compactMap { cache[$0] }
    }

    static func activeCustomItems() -> [CustomTimetableItem] {
        let semester = loadSemesterID()
        return loadCustomItems().filter { $0.semester == nil || $0.semester == semester }
    }

    /// Ready-to-draw entries for the active semester, used by widgets.
    static func activeEntries(settings: AppSettings = loadSettings()) -> [TimetableEntry] {
        TimetableBuilder.entries(courses: activeCourses(), custom: activeCustomItems(),
                                 settings: settings, language: settings.language.resolved)
    }

    // MARK: Bus

    static func loadBusCache() -> BusData? { load(BusData.self, Key.busCache) }
    static func saveBusCache(_ data: BusData) {
        save(data, Key.busCache)
        defaults.set(Date(), forKey: Key.busCacheDate)
    }
    static var busCacheDate: Date? { defaults.object(forKey: Key.busCacheDate) as? Date }

    /// Cached data, else the copy bundled with the app.
    static func busDataOffline() -> BusData? {
        if let cached = loadBusCache() { return cached }
        guard let url = Bundle.main.url(forResource: "bus_fallback", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(BusData.self, from: data)
    }

    // MARK: Schedule

    static func loadSchoolEvents() -> [SchoolEvent] { load([SchoolEvent].self, Key.schoolEvents) ?? [] }
    static func saveSchoolEvents(_ v: [SchoolEvent]) { save(v, Key.schoolEvents) }

    static func loadCustomEvents() -> [SchoolEvent] { load([SchoolEvent].self, Key.customEvents) ?? [] }
    static func saveCustomEvents(_ v: [SchoolEvent]) { save(v, Key.customEvents) }

    static func loadHiddenSchoolEvents() -> Set<String> { Set(load([String].self, Key.hiddenSchoolEvents) ?? []) }
    static func saveHiddenSchoolEvents(_ v: Set<String>) { save(Array(v), Key.hiddenSchoolEvents) }

    static func loadLocalEvents() -> [SchoolEvent] { load([SchoolEvent].self, Key.localEvents) ?? [] }
    static func saveLocalEvents(_ v: [SchoolEvent]) { save(v, Key.localEvents) }

    /// Official events (minus hidden ones), the user's own events and imported Mac calendar events.
    static func allEvents() -> [SchoolEvent] {
        let hidden = loadHiddenSchoolEvents()
        return loadSchoolEvents().filter { !hidden.contains($0.id) } + loadCustomEvents() + loadLocalEvents()
            + CustomTimetableItem.scheduleEvents(activeCustomItems(), settings: loadSettings())
    }
}
