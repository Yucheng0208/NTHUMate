import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Live campus information: library seats, sports venues, weather, announcements, dining, laundry.
@MainActor
final class CampusModel: ObservableObject {
    private let api = APIClient()

    @Published private(set) var library: [LibraryZone] = []
    @Published private(set) var libraryUpdated: Date?
    @Published private(set) var venues: [VenueOccupancy] = []
    @Published private(set) var venuesUpdated: Date?
    @Published private(set) var weather: [WeatherDay] = []
    @Published private(set) var announcements: AnnouncementsResponse?
    @Published private(set) var dining: [DiningArea] = []
    @Published private(set) var directory: [DirectoryUnit] = []
    @Published var errors: [String: String] = [:]
    /// Talks (演講／書報討論) announced by the user's department, see `refreshTalks`.
    @Published private(set) var talks: [DepartmentTalk] = []
    @Published private(set) var talksDepartment = ""
    @Published private(set) var talksLoading = false
    private var talksUpdated: Date?
    /// Announcement articles the current `talks` were built from; a newer feed triggers a rebuild.
    private var talksBuiltFrom = 0
    private var announcementsTask: Task<Void, Never>?

    let laundry = LaundryLiveClient()

    /// Followed announcement source IDs (empty = follow all of the current language).
    @AppStorage("announcements.followed") private var followedRaw = ""
    var followedSources: Set<String> {
        get { Set(followedRaw.split(separator: ",").map(String.init)) }
        set { followedRaw = newValue.sorted().joined(separator: ","); objectWillChange.send() }
    }

    private func run(_ key: String, _ body: () async throws -> Void) async {
        do { try await body(); errors[key] = nil } catch { errors[key] = error.localizedDescription }
    }

    func refreshLibrary() async { await run("library") { library = try await api.fetchLibraryZones(); libraryUpdated = .now } }
    /// Direct source first; NTHUMods only as a fallback when enabled.
    private func direct<T>(_ primary: () async throws -> T, fallback: () async throws -> T) async throws -> T {
        do { return try await primary() } catch {
            guard nthumodsEnabled else { throw error }
            return try await fallback()
        }
    }

    func refreshVenues() async { await run("venues") { venues = try await direct(PEOOccupancy.fetch, fallback: api.fetchVenueOccupancy); venuesUpdated = .now } }
    func refreshWeather() async { await run("weather") { weather = try await direct(OpenMeteo.fetch, fallback: api.fetchWeather) } }
    /// Shares one in-flight announcements load between callers (timetable card, menu bar).
    private func loadAnnouncementsOnce() async {
        if let t = announcementsTask { await t.value; return }
        let t = Task { await refreshAnnouncements() }
        announcementsTask = t
        await t.value
        announcementsTask = nil
    }

    func refreshAnnouncements() async {
        await run("announcements") {
            let feed = try await direct(NTHUSA.announcements, fallback: api.fetchAnnouncements)
            // Departments the NTHUSA feed doesn't carry (e.g. 資工系、電機系), read from their own sites.
            announcements = await DepartmentLists.merge(into: feed)
        }
    }
    func refreshDining() async { await run("dining") { dining = try await direct(NTHUSA.dining, fallback: api.fetchDining) } }
    func refreshDirectory() async { await run("directory") { directory = try await direct(NTHUSA.directory, fallback: api.fetchDirectory) } }

    /// Academic units grouped by college, for "my department" pickers.
    var departmentTree: [(college: String, units: [String])] {
        let depts = Set((announcements?.sources ?? []).filter(\.isAcademic).map(\.department))
        let grouped = Dictionary(grouping: depts, by: { AnnouncementSource.split($0).college })
        return grouped.map { ($0.key, $0.value.sorted()) }.sorted { $0.college < $1.college }
    }

    // MARK: Department talks

    private static let talkCacheKey = "talks.detailCache"
    private lazy var talkDetailCache: [String: TalkDetail] = {
        guard let data = UserDefaults.standard.data(forKey: Self.talkCacheKey) else { return [:] }
        return (try? JSONDecoder().decode([String: TalkDetail].self, from: data)) ?? [:]
    }()

    /// Builds `talks` from the department's announcement sources (and its college's). Times and places come
    /// from the announcement title, or from the announcement page when the title doesn't say.
    func refreshTalks(department: String, force: Bool = false) async {
        guard !department.isEmpty else { talks = []; talksDepartment = ""; shareTalks([]); return }
        if announcements == nil || force { await loadAnnouncementsOnce() }
        guard let ann = announcements else { return }
        if !force, department == talksDepartment, talksBuiltFrom == ann.articles.count,
           let u = talksUpdated, Date().timeIntervalSince(u) < 1800 { return }
        talksBuiltFrom = ann.articles.count
        talksLoading = true
        defer { talksLoading = false }

        let college = AnnouncementSource.split(department).college
        let mine = ann.sources.filter { $0.department == department || $0.department.hasPrefix(department) || $0.department == college }
        let lang = currentLanguage == .zh ? "zh-tw" : "en"
        let inLang = mine.filter { $0.language == lang }
        let byID = Dictionary((inLang.isEmpty ? mine : inLang).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let now = Date()
        let cutoff = now.addingTimeInterval(-120 * 86_400)
        var list: [DepartmentTalk] = []
        for a in ann.articles where a.day >= cutoff {
            let sources = a.sourceIds.compactMap { byID[$0] }
            guard let src = sources.first(where: { TalkParser.isTalk(sourceTitle: $0.title, articleTitle: a.title) }) else { continue }
            let t = TalkParser.merge(TalkParser.parseTitle(a.title, posted: a.day), talkDetailCache[a.link])
            list.append(DepartmentTalk(title: a.title, link: a.link, department: src.department, posted: a.day,
                                       day: t.day, start: t.start, end: t.end, location: t.location, speaker: t.speaker))
        }
        // Keep talks seen before (older than the feed keeps) so past talks can be looked back on.
        let seenLinks = Set(list.map(\.link))
        list += archivedTalks(department).filter { !seenLinks.contains($0.link) }
        // Show what the titles say right away, then fill in from the pages.
        talks = sorted(list)
        talksDepartment = department

        let today = now.campusStartOfDay
        let toFetch = list.filter { $0.needsDetail && talkDetailCache[$0.link] == nil && ($0.day.map { $0 >= today } ?? ($0.posted >= today.addingTimeInterval(-30 * 86_400))) }
        let fetched: [(String, TalkDetail)] = await withTaskGroup(of: (String, TalkDetail)?.self) { group in
            var results: [(String, TalkDetail)] = []
            var iterator = toFetch.prefix(40).makeIterator()
            func add(_ talk: DepartmentTalk) {
                group.addTask {
                    guard let url = talk.url, let text = try? await AnnouncementPage.text(url) else { return nil }
                    return (talk.link, TalkParser.parseBody(text, posted: talk.posted))
                }
            }
            for _ in 0..<6 { if let t = iterator.next() { add(t) } }
            while let r = await group.next() {
                if let r { results.append(r) }
                if let t = iterator.next() { add(t) }
            }
            return results
        }
        guard department == talksDepartment else { return }
        for (link, detail) in fetched { talkDetailCache[link] = detail }
        if !fetched.isEmpty {
            let keep = Set(list.map(\.link))
            talkDetailCache = talkDetailCache.filter { keep.contains($0.key) }
            if let data = try? JSONEncoder().encode(talkDetailCache) { UserDefaults.standard.set(data, forKey: Self.talkCacheKey) }
            talks = sorted(list.map { talk in
                guard let body = talkDetailCache[talk.link] else { return talk }
                let t = TalkParser.merge(TalkParser.parseTitle(talk.title, posted: talk.posted), body)
                var updated = talk
                updated.day = t.day; updated.start = t.start; updated.end = t.end
                updated.location = t.location; updated.speaker = t.speaker
                return updated
            })
        }
        archive(talks, for: department)
        shareTalks(talks)
        talksUpdated = .now
    }

    /// Hands the talk list to the widgets, refreshing them only when it changed.
    private func shareTalks(_ list: [DepartmentTalk]) {
        guard list != SharedStorage.loadTalks() else { return }
        SharedStorage.saveTalks(list)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: "MyCampusWidget")
        #endif
    }

    // MARK: Talk history (per department, one year)

    private static let talkArchiveKey = "talks.archive"

    private func archivedTalks(_ department: String) -> [DepartmentTalk] {
        guard let data = UserDefaults.standard.data(forKey: Self.talkArchiveKey),
              let all = try? JSONDecoder().decode([String: [DepartmentTalk]].self, from: data) else { return [] }
        return all[department] ?? []
    }

    private func archive(_ list: [DepartmentTalk], for department: String) {
        var all: [String: [DepartmentTalk]] = [:]
        if let data = UserDefaults.standard.data(forKey: Self.talkArchiveKey) {
            all = (try? JSONDecoder().decode([String: [DepartmentTalk]].self, from: data)) ?? [:]
        }
        let yearAgo = Date().addingTimeInterval(-365 * 86_400)
        all[department] = Array(list.filter { ($0.day ?? $0.posted) >= yearAgo }
            .sorted { ($0.day ?? $0.posted) > ($1.day ?? $1.posted) }.prefix(400))
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: Self.talkArchiveKey) }
    }

    private func sorted(_ list: [DepartmentTalk]) -> [DepartmentTalk] {
        list.sorted { a, b in
            switch (a.startDate, b.startDate) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.posted > b.posted
            }
        }
    }

    func refreshOverview() async {
        async let a: Void = refreshWeather()
        async let b: Void = refreshLibrary()
        async let c: Void = refreshVenues()
        async let d: Void = refreshDining()
        _ = await (a, b, c, d)
    }
}

/// Re-runs `action` every `seconds` while the view is visible.
struct PollingModifier: ViewModifier {
    let seconds: Double
    let action: () async -> Void
    func body(content: Content) -> some View {
        content.task {
            while !Task.isCancelled {
                await action()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }
}

extension View {
    func polling(every seconds: Double, _ action: @escaping () async -> Void) -> some View {
        modifier(PollingModifier(seconds: seconds, action: action))
    }
}

/// Simple meter used for seats / occupancy.
struct LevelBar: View {
    let ratio: Double
    let colorHex: String
    let theme: Theme
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(theme.color(colorHex)).frame(width: max(4, g.size.width * min(max(ratio, 0), 1)))
            }
        }
        .frame(height: 6)
    }
}

struct UpdatedFooter: View {
    let date: Date?
    let source: String
    var body: some View {
        HStack {
            if let date { Text(tr("更新於 ", "Updated ") + date.formatted(date: .omitted, time: .shortened)) }
            Text(tr("資料來源：", "Source: ") + source)
        }
        .font(.caption2).foregroundStyle(.secondary)
    }
}
