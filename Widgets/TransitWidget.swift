import SwiftUI
import WidgetKit

struct TransitWidgetEntry: TimelineEntry {
    let date: Date
    let buses: [(line: CityBusStopLine, status: CityBusStatus)]
    let bikes: [BikeStation]
    let settings: AppSettings
    let hasPins: Bool
    let appDataVisible: Bool
}

/// Pinned city / intercity buses and YouBike stations.
struct TransitProvider: TimelineProvider {
    func placeholder(in context: Context) -> TransitWidgetEntry {
        TransitWidgetEntry(date: .now, buses: [], bikes: [], settings: SharedStorage.loadSettings(),
                           hasPins: true, appDataVisible: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (TransitWidgetEntry) -> Void) {
        Task { completion(await load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TransitWidgetEntry>) -> Void) {
        Task {
            let first = await load()
            // Re-render every minute from the same data so countdowns stay right; refetch after 10 minutes.
            let entries = (0..<10).map { i in
                TransitWidgetEntry(date: first.date.addingTimeInterval(TimeInterval(i * 60)), buses: first.buses,
                                   bikes: first.bikes, settings: first.settings, hasPins: first.hasPins,
                                   appDataVisible: first.appDataVisible)
            }
            completion(Timeline(entries: entries, policy: .after(first.date.addingTimeInterval(600))))
        }
    }

    private func load() async -> TransitWidgetEntry {
        let settings = SharedStorage.loadSettings()
        let pins = Array(SharedStorage.loadCityBusPins().prefix(4))
        let api = APIClient()

        var buses: [(CityBusStopLine, CityBusStatus)] = []
        await withTaskGroup(of: (Int, CityBusStopLine, CityBusStatus).self) { group in
            for (i, line) in pins.enumerated() {
                group.addTask { (i, line, await api.fetchLiveCityBusStatus(line, limit: 4, timeout: 8)) }
            }
            var results: [(Int, CityBusStopLine, CityBusStatus)] = []
            for await r in group { results.append(r) }
            buses = results.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
        }

        return TransitWidgetEntry(date: .now, buses: buses, bikes: [], settings: settings,
                                  hasPins: !pins.isEmpty,
                                  appDataVisible: SharedStorage.appHasWrittenData)
    }
}

struct TransitWidgetView: View {
    let entry: TransitWidgetEntry
    @Environment(\.widgetFamily) private var family
    private var theme: Theme { Theme(settings: entry.settings) }
    private var lang: ResolvedLanguage { entry.settings.language.resolved }

    private var rowLimit: Int {
        switch family {
        case .systemSmall: return 2
        case .systemLarge: return 8
        default: return 3
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "bus.doubledecker", title: tr("校門口公車", "Gate Buses"), color: theme.accent)
            if !entry.appDataVisible {
                AppGroupNotice()
            } else if !entry.hasPins {
                Spacer()
                Text(tr("在 App「校門口公車」釘選路線", "Pin routes in the app’s Gate Buses page"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            } else {
                let busRows = Array(entry.buses.prefix(rowLimit))
                ForEach(busRows, id: \.line.id) { item in busRow(item.line, item.status) }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "nthumate://transit"))
        .widgetThemed(entry.settings)
    }

    private func busRow(_ line: CityBusStopLine, _ status: CityBusStatus) -> some View {
        let hex = entry.settings.busLineColors["cat-\(line.category.rawValue)"] ?? line.category.defaultColorHex
        let next = status.arrivals.filter { $0.date > entry.date.addingTimeInterval(-60) }
        return HStack(spacing: 6) {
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
                    .foregroundStyle(first.realtime ? Color.green : Color.primary)
            } else {
                Text(status.message ?? "—").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

}

struct TransitWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TransitWidget", provider: TransitProvider()) { entry in
            TransitWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("校門口公車（釘選）", "Gate Buses (Pinned)"))
        .description(tr("釘選的市區公車與國道客運即時時刻。", "Live times for your pinned city and intercity buses."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - YouBike widget

struct BikeWidgetEntry: TimelineEntry {
    let date: Date
    let stations: [BikeStation]
    let pinnedOnly: Bool
    let settings: AppSettings
}

struct BikeProvider: TimelineProvider {
    func placeholder(in context: Context) -> BikeWidgetEntry {
        BikeWidgetEntry(date: .now, stations: Array(SharedStorage.loadBikeStations().prefix(4)), pinnedOnly: false,
                        settings: SharedStorage.loadSettings())
    }
    func getSnapshot(in context: Context, completion: @escaping (BikeWidgetEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BikeWidgetEntry>) -> Void) {
        Task {
            var stations = SharedStorage.loadBikeStations()
            if let fresh = try? await BikeShareClient.fetchYouBike(timeout: 8) {
                stations = fresh
                SharedStorage.saveBikeStations(fresh)
            }
            let keys = SharedStorage.loadBikePins()
            let pinned = keys.compactMap { k in stations.first { $0.key == k } }
            let list = pinned.isEmpty ? stations.sorted { $0.available > $1.available } : pinned
            let entry = BikeWidgetEntry(date: .now, stations: list, pinnedOnly: !pinned.isEmpty, settings: SharedStorage.loadSettings())
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(600))))
        }
    }
}

struct BikeWidgetView: View {
    let entry: BikeWidgetEntry
    @Environment(\.widgetFamily) private var family
    private var theme: Theme { Theme(settings: entry.settings) }
    private var lang: ResolvedLanguage { entry.settings.language.resolved }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "bicycle", title: entry.pinnedOnly ? tr("YouBike 釘選", "YouBike pinned") : "YouBike 2.0",
                         trailing: entry.date.clockText, color: theme.color("#FFB300"))
            if entry.stations.isEmpty {
                Spacer(); Text(tr("無法取得站點資料", "No station data")).font(.caption).foregroundStyle(.secondary); Spacer()
            } else {
                ForEach(entry.stations.prefix(family == .systemSmall ? 2 : family == .systemLarge ? 8 : 3)) { s in
                    HStack(spacing: 6) {
                        Text("\(s.available)").font(.callout.weight(.bold)).monospacedDigit().frame(minWidth: 24)
                            .foregroundStyle(s.available == 0 ? theme.color("#E53935") : .primary)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(s.name(lang)).font(.caption).lineLimit(1)
                            if family != .systemSmall {
                                Text(tr("電輔 \(s.electric)・空位 \(s.emptyDocks)", "\(s.electric) e-bikes · \(s.emptyDocks) docks"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "nthumate://youbike"))
        .widgetThemed(entry.settings)
    }
}

struct BikeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BikeWidget", provider: BikeProvider()) { BikeWidgetView(entry: $0) }
            .configurationDisplayName("YouBike")
            .description(tr("校園周邊 YouBike 可借車數，優先顯示釘選站點。", "Bikes available near campus; pinned stations first."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
