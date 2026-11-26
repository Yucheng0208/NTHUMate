import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Single source of truth for the app UI. Persists everything to the App Group via `SharedStorage`
/// and asks WidgetKit to reload whenever data the widgets show changes.
@MainActor
final class AppModel: ObservableObject {
    private let api = APIClient()

    @Published var settings: AppSettings { didSet { if settings != oldValue { SharedStorage.saveSettings(settings); reloadWidgets() } } }

    // Timetable
    @Published private(set) var semesters: [Semester]
    @Published var semesterID: String { didSet { SharedStorage.saveSemesterID(semesterID); reloadWidgets() } }
    @Published private(set) var selections: [String: [String]]
    @Published private(set) var courseCache: [String: Course]
    @Published private(set) var customItems: [CustomTimetableItem]
    @Published var timetableError: String?

    // Bus
    @Published private(set) var busData: BusData?
    @Published private(set) var busUpdated: Date?
    @Published private(set) var busLoading = false
    @Published var busError: String?

    // Schedule
    @Published private(set) var schoolEvents: [SchoolEvent]
    @Published private(set) var customEvents: [SchoolEvent]
    @Published private(set) var hiddenEvents: Set<String>
    @Published private(set) var scheduleLoading = false
    @Published var scheduleError: String?

    /// Venue the map should focus on when it next appears (set from nthumate://map?venue=…).
    @Published var pendingMapVenue: String?

    /// Page requested by a widget tap or link; the main window applies it whenever it appears.
    @Published var requestedRoute: URL?

    /// The app's single model, so non-view code (URL routing) can reach it.
    static weak var current: AppModel?

    /// Current time, updated every 30 seconds; drives the menu bar label.
    @Published private(set) var clock = Date()
    private var clockTimer: Timer?

    init() {
        defer {
            let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.clock = Date() }
            }
            RunLoop.main.add(timer, forMode: .common)
            clockTimer = timer
        }
        SharedStorage.markAppLaunched()
        defer { AppModel.current = self }
        settings = SharedStorage.loadSettings()
        semesters = SharedStorage.loadSemesters()
        selections = SharedStorage.loadSelections()
        courseCache = SharedStorage.loadCourseCache()
        // One-off items more than a month old are cleaned up; talks are kept a year (they count as attended).
        let stale = Date().campusStartOfDay.addingTimeInterval(-30 * 86_400)
        let staleTalk = Date().campusStartOfDay.addingTimeInterval(-365 * 86_400)
        let storedItems = SharedStorage.loadCustomItems()
        let keptItems = storedItems.filter { ($0.date ?? .distantFuture) >= ($0.id.hasPrefix("talk-") ? staleTalk : stale) }
        if keptItems.count != storedItems.count { SharedStorage.saveCustomItems(keptItems) }
        customItems = keptItems
        semesterID = SharedStorage.loadSemesterID() ?? ""
        busData = SharedStorage.busDataOffline()
        busUpdated = SharedStorage.busCacheDate
        schoolEvents = SharedStorage.loadSchoolEvents()
        customEvents = SharedStorage.loadCustomEvents()
        hiddenEvents = SharedStorage.loadHiddenSchoolEvents()
    }

    var theme: Theme { Theme(settings: settings) }
    var language: ResolvedLanguage { settings.language.resolved }

    func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        scheduleClassNotifications()
    }

    private var notifyTask: Task<Void, Never>?

    /// Rebuilds 上課／下課 reminders shortly after the timetable or settings change.
    func scheduleClassNotifications() {
        notifyTask?.cancel()
        notifyTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard let self, !Task.isCancelled else { return }
            await ClassNotifier.shared.reschedule(entries: self.notificationEntries, settings: self.settings)
        }
    }

    // MARK: - Launch progress (drives the loading animation)

    @Published private(set) var launchProgress: Double = 0
    @Published private(set) var launchStep: String = ""
    @Published private(set) var launchFinished = false
    private var launchDone: Set<String> = []
    private let launchSteps = ["semesters", "bus", "calendar", "citybus", "youbike"]

    private func markLaunchStep(_ key: String, next: String) {
        launchDone.insert(key)
        launchProgress = Double(launchDone.count) / Double(launchSteps.count)
        launchStep = next
    }

    private var didBootstrap = false

    /// First load; safe to call from both the main window and the menu bar icon.
    func bootstrapOnce() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await bootstrap()
    }

    func bootstrap() async {
        if !launchFinished { launchStep = tr("讀取學期與課程…", "Loading semesters and courses…") }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                await self.refreshSemesters()
                self.markLaunchStep("semesters", next: tr("更新校園公車時刻表…", "Updating shuttle timetable…"))
            }
            group.addTask { @MainActor in
                await self.refreshBus()
                self.markLaunchStep("bus", next: tr("同步學校行事曆…", "Syncing academic calendar…"))
            }
            group.addTask { @MainActor in
                await self.refreshSchoolCalendar()
                self.markLaunchStep("calendar", next: tr("載入校門口公車…", "Loading gate buses…"))
            }
            group.addTask { @MainActor in
                await self.refreshCityRoutes()
                self.markLaunchStep("citybus", next: tr("取得 YouBike 站點…", "Fetching YouBike stations…"))
            }
            group.addTask { @MainActor in
                await self.refreshBikes()
                self.markLaunchStep("youbike", next: tr("準備完成", "Ready"))
            }
        }
        launchFinished = true
        await refreshPinnedStatuses()
        await refreshSelectedCourses()
        refreshLocalEvents()
        scheduleClassNotifications()
    }

    // MARK: - Timetable

    var currentSemester: Semester? { semesters.first { $0.id == semesterID } }

    var courses: [Course] { (selections[semesterID] ?? []).compactMap { courseCache[$0] } }

    var unresolvedIDs: [String] { (selections[semesterID] ?? []).filter { courseCache[$0] == nil } }

    var activeCustomItems: [CustomTimetableItem] {
        customItems.filter { $0.semester == nil || $0.semester == semesterID }
    }

    var entries: [TimetableEntry] {
        TimetableBuilder.entries(courses: courses, custom: activeCustomItems, settings: settings, language: language)
    }

    /// Recurring entries plus every upcoming one-off item (not just this week's), for reminders.
    private var notificationEntries: [TimetableEntry] {
        let now = Date()
        return TimetableBuilder.entries(courses: courses, custom: activeCustomItems, settings: settings, language: language,
                                        oneOffWindow: now.campusStartOfDay..<now.addingTimeInterval(60 * 86_400))
    }

    // MARK: Department talks in the timetable

    static func talkItemID(_ talk: DepartmentTalk) -> String { "talk-" + stableHash(talk.link) }

    func isInTimetable(_ talk: DepartmentTalk) -> Bool { customItems.contains { $0.id == Self.talkItemID(talk) } }

    /// A one-off timetable item for a talk, or nil when the talk has no date. Talks without a time get 12:00 as a
    /// placeholder for the editor.
    func timetableItem(for talk: DepartmentTalk) -> CustomTimetableItem? {
        guard let day = talk.day else { return nil }
        let start = talk.start ?? 12 * 60
        return CustomTimetableItem(id: Self.talkItemID(talk), title: talk.title, location: talk.location ?? "",
                                   note: talk.speaker ?? "", day: day.campusWeekdayIndex, start: start,
                                   end: talk.end ?? start + 90, semester: nil, date: day, link: talk.link)
    }

    func removeTalk(_ talk: DepartmentTalk) { deleteCustomItem(Self.talkItemID(talk)) }

    // MARK: Department talks in 行事曆 (record of talks attended)

    func isInSchedule(_ talk: DepartmentTalk) -> Bool { customEvents.contains { $0.id == Self.talkItemID(talk) } }

    /// A 行事曆 event for a talk; talks without a date use the day it was announced (the editor lets the user fix it).
    func scheduleEvent(for talk: DepartmentTalk) -> SchoolEvent {
        let day = SchoolEvent.dayString(talk.day ?? talk.posted)
        let note = [talk.timeText, talk.location, talk.speaker, talk.link].compactMap { $0 }.joined(separator: "\n")
        return SchoolEvent(id: Self.talkItemID(talk), titleZh: talk.title, titleEn: talk.title, startDay: day, endDay: day,
                           isCustom: true, colorHex: settings.resolvedAccentHex, note: note, startMinutes: talk.start)
    }

    func removeTalkFromSchedule(_ talk: DepartmentTalk) {
        if let e = customEvents.first(where: { $0.id == Self.talkItemID(talk) }) { deleteEvent(e) }
    }

    /// The semester containing `date`: its begins/ends dates when known, otherwise Aug–Jan (上學期) or Feb–Jul (下學期).
    func semesterRange(containing date: Date = .now) -> (name: String, range: ClosedRange<Date>) {
        let cal = AppConstants.campusCalendar
        for s in semesters {
            if let b = s.begins.flatMap({ SchoolEvent.day(String($0.prefix(10))) }),
               let e = s.ends.flatMap({ SchoolEvent.day(String($0.prefix(10))) }), b <= date, date <= e.addingTimeInterval(86_399) {
                return (s.shortName, b...e.addingTimeInterval(86_399))
            }
        }
        let y = cal.component(.year, from: date), m = cal.component(.month, from: date)
        let startYear = m >= 8 ? y : (m == 1 ? y - 1 : y)
        let fall = m >= 8 || m == 1
        let start = cal.date(from: DateComponents(year: startYear, month: fall ? 8 : 2, day: 1)) ?? date
        let end = (cal.date(from: DateComponents(year: fall ? startYear + 1 : startYear, month: fall ? 2 : 8, day: 1)) ?? date).addingTimeInterval(-1)
        let roc = (fall ? startYear : startYear - 1) - 1911
        return ("\(roc)-\(fall ? 1 : 2)", start...end)
    }

    /// Talks this semester that already happened and were added to the timetable or 行事曆.
    var attendedTalksThisSemester: Int {
        let range = semesterRange().range
        let today = Date().campusStartOfDay
        var ids = Set<String>()
        for item in customItems where item.id.hasPrefix("talk-") {
            if let d = item.date, range.contains(d), d <= today { ids.insert(item.id) }
        }
        for e in customEvents where e.id.hasPrefix("talk-") {
            if range.contains(e.startDate), e.startDate <= today { ids.insert(e.id) }
        }
        return ids.count
    }

    var totalCredits: Double { courses.reduce(0) { $0 + $1.credits } }

    func refreshSemesters() async {
        do {
            let list: [Semester]
            if settings.useNTHUModsAPI, let remote = try? await api.fetchSemesters().filter({ $0.hasCourses ?? true }), !remote.isEmpty {
                list = remote
            } else {
                // School open data: current semester, plus semesters the user already has courses in.
                let current = try await CourseCatalogStore.shared.openDataCurrent().semester
                list = OpenCourseData.semesters(current: current, extra: Array(selections.keys))
            }
            semesters = list
            SharedStorage.saveSemesters(list)
            if semesterID.isEmpty || !list.contains(where: { $0.id == semesterID }),
               let current = Semester.current(in: list) {
                semesterID = current.id
            }
        } catch {
            if semesterID.isEmpty, let current = Semester.current(in: semesters) { semesterID = current.id }
        }
    }

    /// Re-downloads selected courses so venue/time changes show up.
    func refreshSelectedCourses() async {
        let ids = Array(Set(selections[semesterID] ?? []))
        guard !ids.isEmpty else { return }
        do {
            let fresh = try await courses(ids: ids, semester: semesterID)
            for c in fresh { courseCache[c.rawID] = c }
            SharedStorage.saveCourseCache(courseCache)
            timetableError = nil
            reloadWidgets()
        } catch {
            timetableError = error.localizedDescription
        }
    }

    /// Courses by id: from the semester catalogue (school open data or NTHUMods), then NTHUMods by id.
    func courses(ids: [String], semester: String) async throws -> [Course] {
        var found: [Course] = []
        if let catalog = try? await CourseCatalogStore.shared.courses(semester: semester) {
            let wanted = Set(ids)
            found = catalog.map(\.course).filter { wanted.contains($0.rawID) }
        }
        let missing = Set(ids).subtracting(found.map(\.rawID))
        if !missing.isEmpty, settings.useNTHUModsAPI, let more = try? await api.fetchCourses(ids: Array(missing)) { found += more }
        if found.isEmpty && !ids.isEmpty { throw CourseCatalogStore.CatalogError.semesterUnavailable }
        return found
    }

    /// Local search over the semester catalogue (no search API needed).
    func search(_ text: String) async throws -> [Course] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        let all = try await CourseCatalogStore.shared.courses(semester: semesterID)
        let compact = q.replacingOccurrences(of: " ", with: "")
        return all.map(\.course).filter { c in
            ([c.rawID, c.code, c.nameZh, c.nameEn] + c.teacherZh + c.teacherEn).contains { $0.lowercased().contains(q) }
                || c.rawID.lowercased().replacingOccurrences(of: " ", with: "").contains(compact)
        }
        .prefix(60).map { $0 }
    }

    func isSelected(_ course: Course) -> Bool { selections[course.semester]?.contains(course.rawID) ?? false }

    func toggle(_ course: Course) {
        isSelected(course) ? remove(courseID: course.rawID, semester: course.semester) : add(course)
    }

    func add(_ course: Course) {
        courseCache[course.rawID] = course
        var list = selections[course.semester] ?? []
        if !list.contains(course.rawID) { list.append(course.rawID) }
        selections[course.semester] = list
        persistTimetable()
    }

    func remove(courseID: String, semester: String? = nil) {
        let s = semester ?? semesterID
        selections[s]?.removeAll { $0 == courseID }
        settings.courseColors[courseID] = nil
        persistTimetable()
    }

    func moveCourses(from offsets: IndexSet, to destination: Int) {
        var list = selections[semesterID] ?? []
        list.move(fromOffsets: offsets, toOffset: destination)
        selections[semesterID] = list
        persistTimetable()
    }

    /// Imports a share link or a list of course IDs. Returns how many courses were added.
    func importCourses(from text: String) async -> Int {
        let parsed = TimetableImport.parse(text)
        let ids = parsed.values.flatMap { $0 }
        guard !ids.isEmpty else { return 0 }
        do {
            var fetched: [Course] = []
            for (semester, list) in parsed { fetched += (try? await courses(ids: list, semester: semester)) ?? [] }
            if fetched.isEmpty { throw CourseCatalogStore.CatalogError.semesterUnavailable }
            fetched.forEach(add)
            if let first = parsed.keys.sorted().last, semesters.contains(where: { $0.id == first }) { semesterID = first }
            return fetched.count
        } catch {
            timetableError = error.localizedDescription
            return 0
        }
    }

    func upsert(_ item: CustomTimetableItem) {
        if let i = customItems.firstIndex(where: { $0.id == item.id }) { customItems[i] = item } else { customItems.append(item) }
        persistTimetable()
    }

    func deleteCustomItem(_ id: String) {
        customItems.removeAll { $0.id == id }
        settings.courseColors[id] = nil
        persistTimetable()
    }

    private func persistTimetable() {
        SharedStorage.saveSelections(selections)
        SharedStorage.saveCourseCache(courseCache)
        SharedStorage.saveCustomItems(customItems)
        reloadWidgets()
    }

    func setColor(_ hex: String?, for id: String) { settings.courseColors[id] = hex }

    // MARK: - Bus

    func refreshBus() async {
        busLoading = true
        defer { busLoading = false }
        do {
            // Parse the General Affairs pages directly; NTHUMods only as a fallback.
            let data: BusData
            if let direct = try? await CampusBusScraper.fetch() { data = direct }
            else if settings.useNTHUModsAPI { data = try await api.fetchBus() }
            else { throw APIError.invalidResponse }
            busData = data
            SharedStorage.saveBusCache(data)
            busUpdated = SharedStorage.busCacheDate
            busError = nil
            reloadWidgets()
        } catch {
            busError = error.localizedDescription
            if busData == nil { busData = SharedStorage.busDataOffline() }
        }
    }

    // MARK: - City / intercity buses at the gate

    @Published private(set) var cityRoutes: [CityBusRoute] = {
        let cached = SharedStorage.loadCityBusRoutes()
        return cached.isEmpty ? BundledCityBus.routes : cached
    }()
    @Published private(set) var pinnedLines: [CityBusStopLine] = SharedStorage.loadCityBusPins()
    @Published private(set) var cityStatuses: [String: CityBusStatus] = [:]
    @Published var cityBusError: String?
    private var cityLoading: Set<String> = []

    var cityStopLines: [CityBusStopLine] { CityBusCatalog.stopLines(from: cityRoutes) }

    func refreshCityRoutes() async {
        // The route list ships with the app; NTHUMods only refreshes it when enabled.
        guard settings.useNTHUModsAPI else { cityRoutes = BundledCityBus.routes; cityBusError = nil; return }
        do {
            let routes = try await api.fetchCityBusRoutes()
            cityRoutes = routes
            SharedStorage.saveCityBusRoutes(routes)
            cityBusError = nil
        } catch {
            cityBusError = error.localizedDescription
        }
    }

    /// Loads departures for a stop line, reusing results younger than 60 seconds.
    private var etaCache: [String: (at: Date, eta: CityBusETAResponse?)] = [:]
    private var etaInFlight: [String: Task<CityBusETAResponse?, Never>] = [:]

    /// Live ETA for a route direction, shared by every stop on it and reused for 25 seconds.
    private func eta(for line: CityBusStopLine) async -> CityBusETAResponse? {
        guard line.category != .intercity, settings.useNTHUModsAPI else { return nil }
        let key = "\(line.routeID)|\(line.directionID)"
        if let c = etaCache[key], Date().timeIntervalSince(c.at) < 25 { return c.eta }
        if let task = etaInFlight[key] { return await task.value }
        let api = self.api
        let task = Task { await api.fetchCityBusETA(routeID: line.routeID, directionID: line.directionID) }
        etaInFlight[key] = task
        let result = await task.value
        etaInFlight[key] = nil
        etaCache[key] = (Date(), result)
        return result
    }

    /// Timetable + live ETA for a stop line, refreshed at most every 30 seconds.
    func loadStatus(_ line: CityBusStopLine, force: Bool = false) async {
        if !force, let s = cityStatuses[line.id], Date().timeIntervalSince(s.fetchedAt) < 30 { return }
        guard cityLoading.insert(line.id).inserted else { return }
        defer { cityLoading.remove(line.id) }
        let live = await eta(for: line)
        cityStatuses[line.id] = await api.fetchLiveCityBusStatus(line, eta: .some(live))
    }

    /// Refreshes many lines with limited concurrency (used by the live board).
    func loadStatuses(_ lines: [CityBusStopLine], force: Bool = false) async {
        var index = 0
        while index < lines.count {
            let chunk = lines[index..<min(index + 6, lines.count)]
            await withTaskGroup(of: Void.self) { group in
                for line in chunk { group.addTask { await self.loadStatus(line, force: force) } }
            }
            index += 6
        }
    }

    func refreshPinnedStatuses() async {
        await withTaskGroup(of: Void.self) { group in
            for line in pinnedLines { group.addTask { await self.loadStatus(line, force: true) } }
        }
    }

    func isPinned(_ line: CityBusStopLine) -> Bool { pinnedLines.contains { $0.id == line.id } }

    func togglePin(_ line: CityBusStopLine) {
        if isPinned(line) { pinnedLines.removeAll { $0.id == line.id } } else { pinnedLines.append(line) }
        SharedStorage.saveCityBusPins(pinnedLines)
        reloadWidgets()
    }

    func movePins(from offsets: IndexSet, to destination: Int) {
        pinnedLines.move(fromOffsets: offsets, toOffset: destination)
        SharedStorage.saveCityBusPins(pinnedLines)
        reloadWidgets()
    }

    // MARK: - Bike share (YouBike)

    @Published private(set) var bikeStations: [BikeStation] = SharedStorage.loadBikeStations()
    @Published private(set) var bikeUpdated: Date? = SharedStorage.bikeStationsDate
    @Published private(set) var bikePins: [String] = SharedStorage.loadBikePins()
    @Published private(set) var bikeLoading = false
    @Published var bikeError: String?

    func refreshBikes() async {
        bikeLoading = true
        defer { bikeLoading = false }
        do {
            let list = try await BikeShareClient.fetchYouBike()
            bikeStations = list
            SharedStorage.saveBikeStations(list)
            bikeUpdated = SharedStorage.bikeStationsDate
            bikeError = nil
            reloadWidgets()
        } catch {
            bikeError = error.localizedDescription
        }
    }

    func isPinned(_ station: BikeStation) -> Bool { bikePins.contains(station.key) }

    func togglePin(_ station: BikeStation) {
        if isPinned(station) { bikePins.removeAll { $0 == station.key } } else { bikePins.append(station.key) }
        SharedStorage.saveBikePins(bikePins)
        reloadWidgets()
    }

    var pinnedBikeStations: [BikeStation] {
        bikePins.compactMap { key in bikeStations.first { $0.key == key } }
    }

    // MARK: - Schedule

    var visibleSchoolEvents: [SchoolEvent] { schoolEvents.filter { !hiddenEvents.contains($0.id) } }
    var allEvents: [SchoolEvent] { visibleSchoolEvents + customEvents + localEvents + timetableEvents }

    /// Timetable items the user chose to also show in 行事曆 (e.g. a weekly Group Meeting).
    var timetableEvents: [SchoolEvent] { CustomTimetableItem.scheduleEvents(activeCustomItems, settings: settings) }

    /// Events from the Mac Calendar app (read-only).
    @Published private(set) var localEvents: [SchoolEvent] = SharedStorage.loadLocalEvents()
    private var localObserver: NSObjectProtocol?

    func refreshLocalEvents() {
        let list = LocalCalendarStore.shared.events()
        localEvents = list
        SharedStorage.saveLocalEvents(list)
        reloadWidgets()
        if localObserver == nil {
            localObserver = NotificationCenter.default.addObserver(forName: .localCalendarsChanged, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshLocalEvents() }
            }
        }
    }

    func refreshSchoolCalendar() async {
        scheduleLoading = true
        defer { scheduleLoading = false }
        let cal = AppConstants.campusCalendar
        let start = cal.date(byAdding: .month, value: -2, to: .now) ?? .now
        let end = cal.date(byAdding: .month, value: 10, to: .now) ?? .now
        do {
            // Public Google Calendar of the Academic Affairs office; NTHUMods as a fallback.
            let events: [SchoolEvent]
            if let direct = try? await AcademicCalendarICS.fetch(from: start, to: end), !direct.isEmpty { events = direct }
            else if settings.useNTHUModsAPI { events = try await api.fetchAcademicCalendar(from: start, to: end) }
            else { throw APIError.invalidResponse }
            schoolEvents = events
            SharedStorage.saveSchoolEvents(events)
            scheduleError = nil
            reloadWidgets()
        } catch {
            scheduleError = error.localizedDescription
        }
    }

    func upsert(event: SchoolEvent) {
        var e = event
        e.isCustom = true
        if let i = customEvents.firstIndex(where: { $0.id == e.id }) { customEvents[i] = e } else { customEvents.append(e) }
        SharedStorage.saveCustomEvents(customEvents)
        reloadWidgets()
    }

    func deleteEvent(_ event: SchoolEvent) {
        if event.isCustom {
            customEvents.removeAll { $0.id == event.id }
            SharedStorage.saveCustomEvents(customEvents)
        } else {
            hiddenEvents.insert(event.id)
            SharedStorage.saveHiddenSchoolEvents(hiddenEvents)
        }
        reloadWidgets()
    }

    func restoreHiddenEvents() {
        hiddenEvents = []
        SharedStorage.saveHiddenSchoolEvents(hiddenEvents)
        reloadWidgets()
    }
}
