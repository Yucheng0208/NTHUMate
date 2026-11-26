import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 我的校園: one widget, sections chosen by the user (校內公車、校外公車、YouBike、行事曆、課表、系所演講)
// Strings in the Edit Widget screen are English keys translated in Widgets/Localizable.xcstrings.

enum CampusSectionOption: String, AppEnum {
    case none, campusBus, gateBus, youbike, schedule, timetable, talks

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Section"
    static var caseDisplayRepresentations: [CampusSectionOption: DisplayRepresentation] = [
        .none: "None",
        .campusBus: "Campus shuttle",
        .gateBus: "Gate buses (pinned)",
        .youbike: "YouBike",
        .schedule: "Schedule",
        .timetable: "Timetable",
        .talks: "Department talks",
    ]
}

struct MyCampusWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "My Campus"
    static var description = IntentDescription("Pick the sections to show and their order.")

    @Parameter(title: "Section 1", default: .timetable)
    var slot1: CampusSectionOption

    @Parameter(title: "Section 2", default: .campusBus)
    var slot2: CampusSectionOption

    @Parameter(title: "Section 3 (large)", default: .talks)
    var slot3: CampusSectionOption

    @Parameter(title: "Section 4 (large)", default: .schedule)
    var slot4: CampusSectionOption

    @Parameter(title: "Shuttle line", default: .allCampus)
    var busLine: BusLineOption

    @Parameter(title: "Shuttle direction", default: .up)
    var busDirection: BusDirectionOption

    init() {}

    /// Chosen sections in order, without blanks or repeats.
    var sections: [CampusSectionOption] {
        var seen = Set<CampusSectionOption>()
        return [slot1, slot2, slot3, slot4].filter { $0 != .none && seen.insert($0).inserted }
    }
}

struct MyCampusEntry: TimelineEntry {
    let date: Date
    let sections: [CampusSectionOption]
    let option: BusLineOption
    let direction: BusDirection
    let departures: [BusDeparture]
    let hasBusData: Bool
    let cityBuses: [(line: CityBusStopLine, status: CityBusStatus)]
    let hasPins: Bool
    let bikes: [BikeStation]
    let bikesPinned: Bool
    let events: [SchoolEvent]
    let classes: [TimetableEntry]
    let talks: [DepartmentTalk]
    let settings: AppSettings
    var appDataVisible: Bool = SharedStorage.appHasWrittenData
}

struct MyCampusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MyCampusEntry {
        offline(MyCampusWidgetIntent(), at: .now)
    }

    func snapshot(for configuration: MyCampusWidgetIntent, in context: Context) async -> MyCampusEntry {
        if context.isPreview { return offline(configuration, at: .now) }
        let live = await loadLive(configuration)
        return entry(configuration, at: .now, live: live)
    }

    func timeline(for configuration: MyCampusWidgetIntent, in context: Context) async -> Timeline<MyCampusEntry> {
        let live = await loadLive(configuration)
        let now = Date()
        let start = now.addingTimeInterval(-TimeInterval(Int(now.timeIntervalSince1970) % 60))
        // One entry a minute keeps countdowns right. Live sources (gate buses, YouBike) refetch after 15 minutes.
        let liveSections = configuration.sections.contains(.gateBus) || configuration.sections.contains(.youbike)
        let minutes = liveSections ? 15 : 60
        let entries = (0..<minutes).map { entry(configuration, at: start.addingTimeInterval(TimeInterval($0 * 60)), live: live) }
        return Timeline(entries: entries, policy: .after(start.addingTimeInterval(TimeInterval(minutes * 60))))
    }

    // MARK: Loading

    private struct Live {
        var busData: BusData?
        var cityBuses: [(line: CityBusStopLine, status: CityBusStatus)] = []
        var hasPins = false
        var bikes: [BikeStation] = []
        var bikesPinned = false
    }

    private func loadLive(_ configuration: MyCampusWidgetIntent) async -> Live {
        let sections = configuration.sections
        let api = APIClient()
        var live = Live()
        if sections.contains(.campusBus) {
            live.busData = await api.busDataWithFallback(timeout: 8)
        }
        if sections.contains(.gateBus) {
            let pins = Array(SharedStorage.loadCityBusPins().prefix(4))
            live.hasPins = !pins.isEmpty
            await withTaskGroup(of: (Int, CityBusStopLine, CityBusStatus).self) { group in
                for (i, line) in pins.enumerated() {
                    group.addTask { (i, line, await api.fetchLiveCityBusStatus(line, limit: 3, timeout: 8)) }
                }
                var results: [(Int, CityBusStopLine, CityBusStatus)] = []
                for await r in group { results.append(r) }
                live.cityBuses = results.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
            }
        }
        if sections.contains(.youbike) {
            var stations = SharedStorage.loadBikeStations()
            if let fresh = try? await BikeShareClient.fetchYouBike(timeout: 8) {
                stations = fresh
                SharedStorage.saveBikeStations(fresh)
            }
            (live.bikes, live.bikesPinned) = Self.bikeList(stations)
        }
        return live
    }

    /// Pinned stations first; with no pins, the stations with the most bikes.
    private static func bikeList(_ stations: [BikeStation]) -> ([BikeStation], Bool) {
        let pinned = SharedStorage.loadBikePins().compactMap { k in stations.first { $0.key == k } }
        return pinned.isEmpty ? (stations.sorted { $0.available > $1.available }, false) : (pinned, true)
    }

    private func offline(_ configuration: MyCampusWidgetIntent, at date: Date) -> MyCampusEntry {
        var live = Live(busData: SharedStorage.busDataOffline())
        (live.bikes, live.bikesPinned) = Self.bikeList(SharedStorage.loadBikeStations())
        live.hasPins = !SharedStorage.loadCityBusPins().isEmpty
        return entry(configuration, at: date, live: live)
    }

    private func entry(_ configuration: MyCampusWidgetIntent, at date: Date, live: Live) -> MyCampusEntry {
        let settings = SharedStorage.loadSettings()
        let direction = configuration.busDirection.direction
        let departures = live.busData.map {
            BusSchedule.upcoming($0, lines: configuration.busLine.lines, direction: direction, now: date, limit: 8)
        } ?? []
        return MyCampusEntry(date: date, sections: configuration.sections, option: configuration.busLine, direction: direction,
                             departures: departures, hasBusData: live.busData != nil,
                             cityBuses: live.cityBuses, hasPins: live.hasPins,
                             bikes: live.bikes, bikesPinned: live.bikesPinned,
                             events: SchoolEvent.upcoming(SharedStorage.allEvents(), from: date, limit: 10),
                             classes: SharedStorage.activeEntries(settings: settings),
                             talks: SharedStorage.loadTalks().filter { $0.isUpcoming(date) }
                                .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) },
                             settings: settings)
    }
}

// MARK: - View

struct MyCampusWidgetView: View {
    let entry: MyCampusEntry
    @Environment(\.widgetFamily) private var family
    private var theme: Theme { Theme(settings: entry.settings) }
    private var lang: ResolvedLanguage { entry.settings.language.resolved }

    /// Sections that fit this size.
    private var shown: [CampusSectionOption] {
        switch family {
        case .systemSmall: return Array(entry.sections.prefix(1))
        case .systemMedium: return Array(entry.sections.prefix(2))
        default: return Array(entry.sections.prefix(4))
        }
    }

    /// Rows per section, so the chosen sections share the height evenly.
    private var rows: Int {
        switch family {
        case .systemSmall: return 2
        case .systemMedium: return 3
        default:
            switch shown.count {
            case 1: return 9
            case 2: return 5
            case 3: return 3
            default: return 2
            }
        }
    }

    var body: some View {
        Group {
            if !entry.appDataVisible {
                AppGroupNotice()
            } else if shown.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(icon: "square.grid.2x2", title: tr("我的校園", "My Campus"), color: theme.accent)
                    Spacer(minLength: 0)
                    Text(tr("按右鍵 → 編輯小工具，選擇要顯示的區塊", "Right-click → Edit Widget to pick sections"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            } else if family == .systemMedium && shown.count == 2 {
                HStack(alignment: .top, spacing: 12) {
                    block(shown[0]).frame(maxWidth: .infinity, alignment: .topLeading)
                    Divider()
                    block(shown[1]).frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(shown.enumerated()), id: \.element) { i, s in
                        if i > 0 { Divider() }
                        block(s)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .widgetURL(URL(string: "nthumate://" + (shown.first.map(Self.page) ?? "")))
        .widgetThemed(entry.settings)
    }

    /// Each block opens its own page (medium and large widgets accept several links).
    @ViewBuilder
    private func block(_ section: CampusSectionOption) -> some View {
        let content = VStack(alignment: .leading, spacing: 3) { sectionView(section) }
        if family == .systemSmall {
            content
        } else if let url = URL(string: "nthumate://" + Self.page(section)) {
            Link(destination: url) { content }
        }
    }

    private static func page(_ section: CampusSectionOption) -> String {
        switch section {
        case .campusBus: return "bus"
        case .gateBus: return "transit"
        case .youbike: return "youbike"
        case .schedule: return "schedule"
        case .timetable, .talks: return "timetable"
        case .none: return ""
        }
    }

    @ViewBuilder
    private func sectionView(_ section: CampusSectionOption) -> some View {
        switch section {
        case .campusBus: campusBus
        case .gateBus: gateBus
        case .youbike: youbike
        case .schedule: schedule
        case .timetable: timetable
        case .talks: talks
        case .none: EmptyView()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
    }

    // MARK: 校內公車

    @ViewBuilder
    private var campusBus: some View {
        let color = entry.option.lines.count == 1 ? theme.lineColor(entry.option.lines.first!) : theme.accent
        WidgetHeader(icon: "bus.fill", title: entry.direction.name(campus: entry.option.isCampus),
                     trailing: family == .systemSmall ? nil : entry.option.title, color: color)
        if entry.departures.isEmpty {
            note(entry.hasBusData ? tr("近期沒有班次", "No upcoming buses") : tr("請開啟 App 載入資料", "Open the app to load data"))
        }
        ForEach(Array(entry.departures.prefix(rows).enumerated()), id: \.element.id) { i, d in
            HStack(spacing: 6) {
                Text(d.time.clockText).font((i == 0 ? Font.callout : .caption).monospacedDigit().weight(i == 0 ? .bold : .semibold))
                LineBadge(line: d.line, theme: theme, compact: true)
                if family == .systemLarge {
                    Text(d.startStopName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(relativeMinutes(until: d.time, from: entry.date)).font(.caption2)
                    .foregroundStyle(i == 0 ? color : .secondary).lineLimit(1)
            }
        }
    }

    // MARK: 校外公車

    @ViewBuilder
    private var gateBus: some View {
        WidgetHeader(icon: "bus.doubledecker", title: tr("校外公車", "Gate Buses"), color: theme.accent)
        if !entry.hasPins {
            note(tr("在 App「校門口公車」釘選路線", "Pin routes in the app’s Gate Buses page"))
        } else if entry.cityBuses.isEmpty {
            note(tr("載入中…", "Loading…"))
        }
        ForEach(entry.cityBuses.prefix(rows), id: \.line.id) { item in
            let line = item.line
            let hex = entry.settings.busLineColors["cat-\(line.category.rawValue)"] ?? line.category.defaultColorHex
            let next = item.status.arrivals.filter { $0.date > entry.date.addingTimeInterval(-60) }
            HStack(spacing: 6) {
                Text(line.routeName(lang)).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(minWidth: 34).padding(.horizontal, 4).padding(.vertical, 2)
                    .foregroundStyle(theme.onColor(hex)).background(theme.color(hex), in: RoundedRectangle(cornerRadius: 4))
                if family != .systemSmall {
                    Text(tr("往", "→ ") + line.destination(lang)).font(.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let first = next.first {
                    Text(first.approaching ? tr("進站", "Now") : relativeMinutes(until: first.date, from: entry.date))
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(first.realtime ? Color.green : Color.primary).lineLimit(1)
                } else {
                    Text(item.status.message ?? "—").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    // MARK: YouBike

    @ViewBuilder
    private var youbike: some View {
        WidgetHeader(icon: "bicycle", title: entry.bikesPinned ? tr("YouBike 釘選", "YouBike pinned") : "YouBike",
                     color: theme.color("#FFB300"))
        if entry.bikes.isEmpty { note(tr("無法取得站點資料", "No station data")) }
        ForEach(entry.bikes.prefix(rows)) { s in
            HStack(spacing: 6) {
                Text("\(s.available)").font(.callout.weight(.bold)).monospacedDigit().frame(minWidth: 22, alignment: .leading)
                    .foregroundStyle(s.available == 0 ? theme.color("#E53935") : .primary)
                Text(s.name(lang)).font(.caption).lineLimit(1)
                Spacer(minLength: 0)
                if family == .systemLarge {
                    Text(tr("空位 \(s.emptyDocks)", "\(s.emptyDocks) docks")).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 行事曆

    @ViewBuilder
    private var schedule: some View {
        WidgetHeader(icon: "calendar", title: tr("行事曆", "Schedule"), color: theme.accent)
        if entry.events.isEmpty { note(tr("沒有近期事件", "Nothing coming up")) }
        ForEach(entry.events.prefix(rows)) { e in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(e.isCustom ? theme.color(e.colorHex ?? entry.settings.resolvedAccentHex) : Color.secondary.opacity(0.5))
                    .frame(width: 3, height: 10)
                Text(eventDate(e)).font(.caption2.monospacedDigit())
                    .foregroundStyle(e.covers(entry.date) ? theme.accent : .secondary)
                Text(e.title(lang)).font(.caption).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }

    private func eventDate(_ e: SchoolEvent) -> String {
        if e.covers(entry.date) { return tr("今天", "Today") }
        let c = AppConstants.campusCalendar.dateComponents([.month, .day], from: e.startDate)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }

    // MARK: 系所演講

    @ViewBuilder
    private var talks: some View {
        WidgetHeader(icon: "person.wave.2", title: tr("系所演講", "Department talks"),
                     trailing: entry.talks.isEmpty ? nil : tr("\(entry.talks.count) 場", "\(entry.talks.count)"),
                     color: .orange)
        if entry.talks.isEmpty {
            note(SharedStorage.loadTalks().isEmpty ? tr("在 App 課表頁的「系所演講」選擇系所", "Choose a department under Department talks in the app")
                                                   : tr("近期沒有演講", "No upcoming talks"))
        }
        ForEach(entry.talks.prefix(rows)) { t in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(talkDate(t)).font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(t.isOn(entry.date) ? Color.orange : .secondary)
                    .frame(minWidth: 30, alignment: .leading)
                Text(t.title).font(.caption).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }

    private func talkDate(_ t: DepartmentTalk) -> String {
        guard let day = t.day else { return "—" }
        let time = t.start.map { " " + clockString(fromMinutes: $0) } ?? ""
        if t.isOn(entry.date) { return tr("今天", "Today") + time }
        let c = AppConstants.campusCalendar.dateComponents([.month, .day], from: day)
        return "\(c.month ?? 0)/\(c.day ?? 0)" + (family == .systemLarge ? time : "")
    }

    // MARK: 課表

    @ViewBuilder
    private var timetable: some View {
        let today = TimetableBuilder.entries(on: entry.date, from: entry.classes)
        let next = TimetableBuilder.currentOrNext(from: entry.classes, now: entry.date)
        if let next {
            let hex = theme.courseHex(id: next.entry.sourceID, index: next.entry.colorIndex)
            let ongoing = next.status == .ongoing
            WidgetHeader(icon: "graduationcap.fill", title: ongoing ? tr("進行中", "Now") : tr("下一堂", "Up next"),
                         trailing: ongoing
                            ? tr("剩 \(Int(next.end.timeIntervalSince(entry.date) / 60)) 分", "\(Int(next.end.timeIntervalSince(entry.date) / 60)) min left")
                            : relativeMinutes(until: next.start, from: entry.date),
                         color: theme.color(hex))
            Text(next.entry.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text("\(dayPrefix(next.start))\(next.entry.timeText)  \(next.entry.location)")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            let later = today.filter { $0.startDate(on: entry.date) > entry.date && $0.id != next.entry.id }
            ForEach(later.prefix(max(0, rows - 2))) { e in
                HStack(spacing: 6) {
                    Text(clockString(fromMinutes: e.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(e.title).font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        } else {
            WidgetHeader(icon: "graduationcap.fill", title: tr("課表", "Timetable"), color: theme.accent)
            note(entry.classes.isEmpty ? tr("尚未加入課程", "No courses yet") : tr("一週內沒有課", "No classes this week"))
        }
    }

    private func dayPrefix(_ date: Date) -> String {
        let cal = AppConstants.campusCalendar
        if cal.isDate(date, inSameDayAs: entry.date) { return "" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: entry.date), cal.isDate(date, inSameDayAs: tomorrow) {
            return tr("明天 ", "Tmrw ")
        }
        return DayNames.short(date.campusWeekdayIndex) + " "
    }
}

struct MyCampusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "MyCampusWidget", intent: MyCampusWidgetIntent.self, provider: MyCampusProvider()) { entry in
            MyCampusWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("我的校園", "My Campus"))
        .description(tr("自己選配課表、系所演講、行事曆、校內公車、校外公車、YouBike 與排列順序。按右鍵 → 編輯小工具即可更改。",
                        "Mix timetable, talks, schedule, campus shuttle, gate buses and YouBike in the order you like. Right-click → Edit Widget to change."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
