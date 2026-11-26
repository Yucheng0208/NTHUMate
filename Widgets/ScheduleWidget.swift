import SwiftUI
import WidgetKit

struct ScheduleWidgetEntry: TimelineEntry {
    let date: Date
    let events: [SchoolEvent]
    let settings: AppSettings
}

struct ScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        ScheduleWidgetEntry(date: .now, events: SchoolEvent.upcoming(SharedStorage.allEvents(), limit: 8),
                            settings: SharedStorage.loadSettings())
    }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleWidgetEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleWidgetEntry>) -> Void) {
        let entry = placeholder(in: context)
        let midnight = AppConstants.campusCalendar.date(byAdding: .day, value: 1, to: Date().campusStartOfDay) ?? .now.addingTimeInterval(86_400)
        completion(Timeline(entries: [entry], policy: .after(midnight)))
    }
}

struct ScheduleWidgetView: View {
    let entry: ScheduleWidgetEntry
    @Environment(\.widgetFamily) private var family
    private var theme: Theme { Theme(settings: entry.settings) }
    private var lang: ResolvedLanguage { entry.settings.language.resolved }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "calendar", title: tr("行事曆", "Schedule"), color: theme.accent)
            if !SharedStorage.appHasWrittenData {
                AppGroupNotice()
            } else if entry.events.isEmpty {
                Spacer()
                Text(tr("沒有近期事件", "Nothing coming up")).font(.caption).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.events.prefix(limit)) { e in
                    HStack(alignment: .top, spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(e.isCustom ? theme.color(e.colorHex ?? entry.settings.resolvedAccentHex) : Color.secondary.opacity(0.5))
                            .frame(width: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(dateLabel(e)).font(.caption2.monospacedDigit())
                                .foregroundStyle(e.covers(entry.date) ? theme.accent : .secondary)
                            Text(e.title(lang)).font(.caption).lineLimit(family == .systemSmall ? 2 : 1)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "nthumate://schedule"))
        .widgetThemed(entry.settings)
    }

    private var limit: Int {
        switch family {
        case .systemSmall: return 2
        case .systemLarge: return 8
        default: return 3
        }
    }

    private func dateLabel(_ e: SchoolEvent) -> String {
        if e.covers(entry.date) { return tr("今天", "Today") + (e.isMultiDay ? " – \(e.endDate.formattedDay(language: lang))" : "") }
        let days = AppConstants.campusCalendar.dateComponents([.day], from: entry.date.campusStartOfDay, to: e.startDate).day ?? 0
        let suffix = days <= 30 ? tr("（\(days) 天後）", " (in \(days)d)") : ""
        return e.startDate.formattedDay(language: lang) + suffix
    }
}

struct ScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScheduleWidget", provider: ScheduleProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("行事曆", "Schedule"))
        .description(tr("學校行事曆與你的自訂事件。", "School calendar and your own events."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct NTHUMateWidgetBundle: WidgetBundle {
    var body: some Widget {
        MyCampusWidget()
        BusWidget()
        TimetableWidget()
        CommuteWidget()
        ScheduleWidget()
        TransitWidget()
        BikeWidget()
    }
}
