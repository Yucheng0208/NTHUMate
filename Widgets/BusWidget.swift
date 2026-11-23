import SwiftUI
import WidgetKit
import AppIntents

struct BusEntry: TimelineEntry {
    let date: Date
    let option: BusLineOption
    let direction: BusDirection
    let departures: [BusDeparture]
    let settings: AppSettings
    let hasData: Bool
}

struct BusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BusEntry {
        let data = SharedStorage.busDataOffline()
        let deps = data.map { BusSchedule.upcoming($0, lines: [.red, .green], direction: .up, limit: 5) } ?? []
        return BusEntry(date: .now, option: .allCampus, direction: .up, departures: deps,
                        settings: SharedStorage.loadSettings(), hasData: data != nil)
    }

    func snapshot(for configuration: BusWidgetIntent, in context: Context) async -> BusEntry {
        let data = context.isPreview ? SharedStorage.busDataOffline() : await APIClient().busDataWithFallback(timeout: 6)
        return entry(data: data, configuration: configuration, at: .now)
    }

    func timeline(for configuration: BusWidgetIntent, in context: Context) async -> Timeline<BusEntry> {
        let data = await APIClient().busDataWithFallback(timeout: 8)
        let now = Date()
        // One entry per minute for the next hour keeps the "in N min" text exact.
        let start = now.addingTimeInterval(-TimeInterval(Int(now.timeIntervalSince1970) % 60))
        let entries = (0..<60).map { entry(data: data, configuration: configuration, at: start.addingTimeInterval(TimeInterval($0 * 60))) }
        return Timeline(entries: entries, policy: .after(start.addingTimeInterval(3600)))
    }

    private func entry(data: BusData?, configuration: BusWidgetIntent, at date: Date) -> BusEntry {
        let direction = configuration.direction.direction
        let deps = data.map { BusSchedule.upcoming($0, lines: configuration.line.lines, direction: direction, now: date, limit: 6) } ?? []
        return BusEntry(date: date, option: configuration.line, direction: direction, departures: deps,
                        settings: SharedStorage.loadSettings(), hasData: data != nil)
    }
}

struct BusWidgetView: View {
    let entry: BusEntry
    @Environment(\.widgetFamily) private var family

    private var theme: Theme { Theme(settings: entry.settings) }
    private var header: String { "\(entry.option.title) · \(entry.direction.name(campus: entry.option.isCampus))" }
    private var headerColor: Color {
        entry.option.lines.count == 1 ? theme.lineColor(entry.option.lines.first!) : theme.accent
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            default: list(limit: family == .systemLarge ? 6 : 3)
            }
        }
        .widgetURL(URL(string: "nthumate://bus"))
        .widgetThemed(entry.settings)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(icon: "bus.fill", title: entry.direction.name(campus: entry.option.isCampus), color: headerColor)
            Spacer(minLength: 0)
            if let first = entry.departures.first {
                HStack(spacing: 4) {
                    LineBadge(line: first.line, theme: theme, compact: true)
                    Text(first.startStopName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(first.time.clockText)
                    .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.7)
                Text(relativeMinutes(until: first.time, from: entry.date)).font(.caption.weight(.medium)).foregroundStyle(headerColor)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(entry.departures.dropFirst().prefix(2)) { d in
                        Text(d.time.clockText).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            } else {
                emptyText
                Spacer(minLength: 0)
            }
        }
    }

    private func list(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "bus.fill", title: header, color: headerColor)
            if entry.departures.isEmpty {
                Spacer(); emptyText; Spacer()
            } else {
                ForEach(Array(entry.departures.prefix(limit).enumerated()), id: \.element.id) { i, d in
                    HStack(spacing: 8) {
                        Text(d.time.clockText)
                            .font(i == 0 ? .title3.monospacedDigit().weight(.bold) : .body.monospacedDigit().weight(.semibold))
                        LineBadge(line: d.line, theme: theme, compact: family != .systemLarge)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(d.startStopName).font(.caption).lineLimit(1)
                            if !d.notes.isEmpty, family == .systemLarge {
                                Text(d.notes.joined(separator: "、")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Text(relativeMinutes(until: d.time, from: entry.date))
                            .font(.caption).foregroundStyle(i == 0 ? headerColor : .secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var emptyText: some View {
        Text(entry.hasData ? tr("近期沒有班次", "No upcoming buses") : tr("請開啟 App 載入資料", "Open the app to load data"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct BusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BusWidget", intent: BusWidgetIntent.self, provider: BusProvider()) { entry in
            BusWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("公車", "Bus"))
        .description(tr("顯示下一班校園公車或南大區間車。可編輯小工具選擇路線與方向。",
                        "Next campus or Nanda shuttle. Edit the widget to choose line and direction."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
