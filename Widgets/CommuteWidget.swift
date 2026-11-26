import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 課程＋交通: next class together with the next shuttles (and pinned gate buses)

struct CommuteWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Classes & Transit"
    static var description = IntentDescription("Your next class with upcoming shuttles and pinned buses.")

    @Parameter(title: "Shuttle line", default: .allCampus)
    var line: BusLineOption

    @Parameter(title: "Direction", default: .up)
    var direction: BusDirectionOption

    @Parameter(title: "Show pinned gate buses (large)", default: true)
    var showPinnedBuses: Bool

    init() {}
}

struct CommuteEntry: TimelineEntry {
    let date: Date
    let classes: [TimetableEntry]
    let option: BusLineOption
    let direction: BusDirection
    let departures: [BusDeparture]
    let hasBusData: Bool
    let cityBuses: [(line: CityBusStopLine, status: CityBusStatus)]
    let settings: AppSettings
    var appDataVisible: Bool = SharedStorage.appHasWrittenData
}

struct CommuteProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CommuteEntry {
        let data = SharedStorage.busDataOffline()
        return CommuteEntry(date: .now, classes: SharedStorage.activeEntries(), option: .allCampus, direction: .up,
                            departures: data.map { BusSchedule.upcoming($0, lines: [.red, .green], direction: .up, limit: 4) } ?? [],
                            hasBusData: data != nil, cityBuses: [], settings: SharedStorage.loadSettings())
    }

    func snapshot(for configuration: CommuteWidgetIntent, in context: Context) async -> CommuteEntry {
        let data = context.isPreview ? SharedStorage.busDataOffline() : await APIClient().busDataWithFallback(timeout: 6)
        return entry(at: .now, data: data, cityBuses: [], configuration: configuration)
    }

    func timeline(for configuration: CommuteWidgetIntent, in context: Context) async -> Timeline<CommuteEntry> {
        let api = APIClient()
        let data = await api.busDataWithFallback(timeout: 8)
        var cityBuses: [(CityBusStopLine, CityBusStatus)] = []
        if configuration.showPinnedBuses, context.family == .systemLarge {
            let pins = Array(SharedStorage.loadCityBusPins().prefix(3))
            await withTaskGroup(of: (Int, CityBusStopLine, CityBusStatus).self) { group in
                for (i, line) in pins.enumerated() {
                    group.addTask { (i, line, await api.fetchLiveCityBusStatus(line, limit: 3, timeout: 8)) }
                }
                var results: [(Int, CityBusStopLine, CityBusStatus)] = []
                for await r in group { results.append(r) }
                cityBuses = results.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
            }
        }
        let now = Date()
        // One entry a minute keeps both countdowns right; refetch live buses after 15 minutes.
        let start = now.addingTimeInterval(-TimeInterval(Int(now.timeIntervalSince1970) % 60))
        let entries = (0..<60).map { entry(at: start.addingTimeInterval(TimeInterval($0 * 60)), data: data, cityBuses: cityBuses, configuration: configuration) }
        return Timeline(entries: entries, policy: .after(start.addingTimeInterval(cityBuses.isEmpty ? 3600 : 900)))
    }

    private func entry(at date: Date, data: BusData?, cityBuses: [(line: CityBusStopLine, status: CityBusStatus)],
                       configuration: CommuteWidgetIntent) -> CommuteEntry {
        let settings = SharedStorage.loadSettings()
        let direction = configuration.direction.direction
        return CommuteEntry(date: date, classes: SharedStorage.activeEntries(settings: settings), option: configuration.line,
                            direction: direction,
                            departures: data.map { BusSchedule.upcoming($0, lines: configuration.line.lines, direction: direction, now: date, limit: 6) } ?? [],
                            hasBusData: data != nil, cityBuses: cityBuses, settings: settings)
    }
}

struct CommuteWidgetView: View {
    let entry: CommuteEntry
    /// For previews / snapshot rendering outside WidgetKit.
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var environmentFamily
    private var family: WidgetFamily { familyOverride ?? environmentFamily }
    private var theme: Theme { Theme(settings: entry.settings) }
    private var lang: ResolvedLanguage { entry.settings.language.resolved }

    private var today: [TimetableEntry] { TimetableBuilder.entries(on: entry.date, from: entry.classes) }
    private var next: (entry: TimetableEntry, start: Date, end: Date, status: TimetableBuilder.Status)? {
        TimetableBuilder.currentOrNext(from: entry.classes, now: entry.date)
    }

    var body: some View {
        Group {
            if !entry.appDataVisible {
                AppGroupNotice()
            } else if family == .systemLarge {
                large
            } else {
                medium
            }
        }
        .widgetURL(URL(string: "nthumate://timetable"))
        .widgetThemed(entry.settings)
    }

    // MARK: Layouts

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            classBlock.frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            shuttleList(limit: 3).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            classBlock
            let later = today.filter { $0.startDate(on: entry.date) > entry.date && $0.id != next?.entry.id }
            if !later.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(later.prefix(2)) { e in
                        HStack(spacing: 6) {
                            Text(clockString(fromMinutes: e.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(e.title).font(.caption).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(e.location).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Divider()
            shuttleList(limit: entry.cityBuses.isEmpty ? 8 : 3)
            if !entry.cityBuses.isEmpty {
                Divider()
                WidgetHeader(icon: "bus.doubledecker", title: tr("校門口公車", "Gate Buses"), color: theme.accent)
                ForEach(entry.cityBuses, id: \.line.id) { cityBusRow($0.line, $0.status) }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Class

    @ViewBuilder
    private var classBlock: some View {
        let finishedToday = !today.isEmpty && today.allSatisfy { $0.endDate(on: entry.date) <= entry.date }
        VStack(alignment: .leading, spacing: 3) {
            if let next, next.status == .ongoing || AppConstants.campusCalendar.isDate(next.start, inSameDayAs: entry.date) {
                let hex = theme.courseHex(id: next.entry.sourceID, index: next.entry.colorIndex)
                WidgetHeader(icon: "graduationcap.fill", title: next.status == .ongoing ? tr("進行中", "Now") : tr("下一堂", "Up next"),
                             trailing: next.status == .ongoing
                                ? tr("剩 \(Int(next.end.timeIntervalSince(entry.date) / 60)) 分", "\(Int(next.end.timeIntervalSince(entry.date) / 60)) min left")
                                : relativeMinutes(until: next.start, from: entry.date),
                             color: theme.color(hex))
                Text(next.entry.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                Text("\(next.entry.timeText)  \(next.entry.location)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if family != .systemLarge,
                   let after = today.first(where: { $0.start >= next.entry.end && $0.id != next.entry.id }) {
                    Spacer(minLength: 2)
                    Text(tr("接著 ", "Then ") + "\(clockString(fromMinutes: after.start)) \(after.title)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                WidgetHeader(icon: finishedToday ? "checkmark.seal.fill" : "sun.max.fill",
                             title: tr("今天", "Today"), color: theme.accent)
                Text(finishedToday ? tr("今天的課程結束了，辛苦了！", "All done for today — well done!")
                                   : tr("今天沒有課", "No classes today"))
                    .font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if let next {
                    Text(tr("下一堂：", "Next: ") + "\(dayPrefix(next.start))\(clockString(fromMinutes: next.entry.start)) \(next.entry.title)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    // MARK: Transit

    private func shuttleList(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(icon: "bus.fill", title: entry.direction.name(campus: entry.option.isCampus),
                         trailing: family == .systemLarge ? entry.option.title : nil,
                         color: entry.option.lines.count == 1 ? theme.lineColor(entry.option.lines.first!) : theme.accent)
            if entry.departures.isEmpty {
                Text(entry.hasBusData ? tr("近期沒有班次", "No upcoming buses") : tr("請開啟 App 載入資料", "Open the app to load data"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(entry.departures.prefix(limit).enumerated()), id: \.element.id) { i, d in
                HStack(spacing: 6) {
                    Text(d.time.clockText).font((i == 0 ? Font.callout : .caption).monospacedDigit().weight(i == 0 ? .bold : .semibold))
                    LineBadge(line: d.line, theme: theme, compact: true)
                    if family == .systemLarge {
                        Text(d.startStopName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(relativeMinutes(until: d.time, from: entry.date)).font(.caption2).foregroundStyle(i == 0 ? theme.accent : .secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func cityBusRow(_ line: CityBusStopLine, _ status: CityBusStatus) -> some View {
        let hex = entry.settings.busLineColors["cat-\(line.category.rawValue)"] ?? line.category.defaultColorHex
        let next = status.arrivals.filter { $0.date > entry.date.addingTimeInterval(-60) }
        return HStack(spacing: 6) {
            Text(line.routeName(lang)).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                .frame(minWidth: 34).padding(.horizontal, 4).padding(.vertical, 2)
                .foregroundStyle(theme.onColor(hex)).background(theme.color(hex), in: RoundedRectangle(cornerRadius: 4))
            Text(tr("往", "→ ") + line.destination(lang)).font(.caption).lineLimit(1)
            Spacer(minLength: 0)
            if let first = next.first {
                Text(first.approaching ? tr("進站", "Now") : relativeMinutes(until: first.date, from: entry.date))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(first.realtime ? Color.green : Color.primary)
            } else {
                Text(status.message ?? "—").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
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

struct CommuteWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "CommuteWidget", intent: CommuteWidgetIntent.self, provider: CommuteProvider()) { entry in
            CommuteWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("課程＋交通", "Classes & Transit"))
        .description(tr("下一堂課和接下來的校園公車；大尺寸再加上釘選的校門口公車。可編輯小工具選擇路線與方向。",
                        "Your next class and upcoming shuttles; the large size adds pinned gate buses. Edit the widget to choose line and direction."))
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
