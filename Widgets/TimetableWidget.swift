import SwiftUI
import WidgetKit

struct TimetableWidgetEntry: TimelineEntry {
    let date: Date
    let entries: [TimetableEntry]
    let settings: AppSettings
    var appDataVisible: Bool = SharedStorage.appHasWrittenData
}

struct TimetableProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimetableWidgetEntry {
        TimetableWidgetEntry(date: .now, entries: SharedStorage.activeEntries(), settings: SharedStorage.loadSettings())
    }

    func getSnapshot(in context: Context, completion: @escaping (TimetableWidgetEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimetableWidgetEntry>) -> Void) {
        let settings = SharedStorage.loadSettings()
        let all = SharedStorage.activeEntries(settings: settings)
        let now = Date()
        // Entries every 5 minutes for 12 hours, plus exact class boundaries.
        var dates = (0..<144).map { now.addingTimeInterval(TimeInterval($0 * 300)) }
        let cal = AppConstants.campusCalendar
        for offset in 0...1 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now.campusStartOfDay) else { continue }
            for e in TimetableBuilder.entries(on: day, from: all) {
                dates += [e.startDate(on: day), e.endDate(on: day)].filter { $0 > now }
            }
        }
        let horizon = now.addingTimeInterval(12 * 3600)
        let entries = Set(dates).filter { $0 <= horizon }.sorted().map {
            TimetableWidgetEntry(date: $0, entries: all, settings: settings)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct TimetableWidgetView: View {
    let entry: TimetableWidgetEntry
    @Environment(\.widgetFamily) private var family
    private var theme: Theme { Theme(settings: entry.settings) }

    var body: some View {
        Group {
            if !entry.appDataVisible {
                AppGroupNotice()
            } else {
                content
            }
        }
        .widgetURL(URL(string: "nthumate://timetable"))
        .widgetThemed(entry.settings)
    }

    @ViewBuilder
    private var content: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemLarge: large
            default: medium
            }
        }
    }

    private var next: (entry: TimetableEntry, start: Date, end: Date, status: TimetableBuilder.Status)? {
        TimetableBuilder.currentOrNext(from: entry.entries, now: entry.date)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(icon: "graduationcap.fill",
                         title: next?.status == .ongoing ? tr("進行中", "Now") : tr("下一堂", "Up next"),
                         color: theme.accent)
            Spacer(minLength: 0)
            if let next {
                let hex = theme.courseHex(id: next.entry.sourceID, index: next.entry.colorIndex)
                RoundedRectangle(cornerRadius: 2).fill(theme.color(hex)).frame(width: 28, height: 4)
                Text(next.entry.title).font(.headline).lineLimit(3).minimumScaleFactor(0.8)
                Text(next.entry.location).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Text(dayPrefix(next.start) + next.entry.timeText).font(.caption.monospacedDigit())
                if next.status == .ongoing {
                    Text(tr("剩 ", "") + "\(Int(next.end.timeIntervalSince(entry.date) / 60))" + tr(" 分鐘", " min left"))
                        .font(.caption2).foregroundStyle(theme.accent)
                } else {
                    Text(relativeMinutes(until: next.start, from: entry.date)).font(.caption2).foregroundStyle(theme.accent)
                }
            } else {
                Text(entry.entries.isEmpty ? tr("尚未加入課程", "No courses yet") : tr("一週內沒有課", "No classes this week"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
    }

    private var medium: some View {
        let today = TimetableBuilder.entries(on: entry.date, from: entry.entries)
        let remaining = today.filter { $0.endDate(on: entry.date) > entry.date }
        return VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "calendar.day.timeline.left",
                         title: tr("今天 ", "Today · ") + entry.date.formattedDay(language: entry.settings.language.resolved),
                         trailing: today.isEmpty ? nil : tr("\(today.count) 堂", "\(today.count) classes"),
                         color: theme.accent)
            if remaining.isEmpty {
                Spacer()
                if let next {
                    Text(today.isEmpty ? tr("今天沒有課。下一堂：", "No classes today. Next: ") : tr("今天的課程結束了，辛苦了！下一堂：", "All done today — well done! Next: "))
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(dayPrefix(next.start))\(clockString(fromMinutes: next.entry.start)) \(next.entry.title)").font(.callout.weight(.medium)).lineLimit(1)
                } else {
                    Text(tr("今天沒課", "No classes today")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ForEach(remaining.prefix(3)) { e in
                    EntryRow(entry: e, theme: theme)
                        .overlay(alignment: .trailing) {
                            if e.startDate(on: entry.date) <= entry.date {
                                Text(tr("進行中", "Now")).font(.caption2.weight(.bold)).foregroundStyle(theme.accent)
                            }
                        }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(icon: "calendar.day.timeline.left", title: tr("本週課表", "This week"), color: theme.accent)
            WeekMiniGrid(entries: entry.entries, settings: entry.settings, now: entry.date)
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

/// Compact week grid for the large widget.
struct WeekMiniGrid: View {
    let entries: [TimetableEntry]
    let settings: AppSettings
    let now: Date
    private var theme: Theme { Theme(settings: settings) }

    var body: some View {
        let days = TimetableBuilder.visibleDays(for: entries, showWeekend: settings.showWeekend)
        let periods = settings.visiblePeriods
        let start = min(periods.map(\.start).min() ?? 480, entries.map(\.start).min() ?? 480)
        let end = max(periods.map(\.end).max() ?? 1080, entries.map(\.end).max() ?? 1080)
        let today = now.campusWeekdayIndex
        GeometryReader { geo in
            let labelW: CGFloat = 16, headerH: CGFloat = 14
            let colW = (geo.size.width - labelW) / CGFloat(days.count)
            let scale = (geo.size.height - headerH) / CGFloat(max(end - start, 60))
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.enumerated()), id: \.element) { i, d in
                    Text(DayNames.short(d)).font(.system(size: 9, weight: d == today ? .bold : .regular))
                        .foregroundStyle(d == today ? theme.accent : .secondary)
                        .frame(width: colW).offset(x: labelW + CGFloat(i) * colW)
                }
                ForEach(periods) { p in
                    Text(p.label).font(.system(size: 7)).foregroundStyle(.tertiary)
                        .offset(y: headerH + CGFloat(p.start - start) * scale)
                    Rectangle().fill(Color.secondary.opacity(0.08)).frame(width: geo.size.width - labelW, height: 0.5)
                        .offset(x: labelW, y: headerH + CGFloat(p.start - start) * scale)
                }
                ForEach(entries.filter { days.contains($0.day) }) { e in
                    let hex = theme.courseHex(id: e.sourceID, index: e.colorIndex)
                    Text(e.title)
                        .font(.system(size: 8, weight: .semibold)).lineLimit(3)
                        .padding(2)
                        .frame(width: colW - 2, height: max(CGFloat(e.end - e.start) * scale - 1, 8), alignment: .topLeading)
                        .foregroundStyle(theme.onColor(hex))
                        .background(theme.color(hex), in: RoundedRectangle(cornerRadius: 3))
                        .offset(x: labelW + CGFloat(days.firstIndex(of: e.day) ?? 0) * colW + 1,
                                y: headerH + CGFloat(e.start - start) * scale)
                }
                if let i = days.firstIndex(of: today) {
                    let m = now.campusMinutesOfDay
                    if m >= start && m <= end {
                        Rectangle().fill(theme.accent).frame(width: colW, height: 1.5)
                            .offset(x: labelW + CGFloat(i) * colW, y: headerH + CGFloat(m - start) * scale)
                    }
                }
            }
        }
    }
}

struct TimetableWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TimetableWidget", provider: TimetableProvider()) { entry in
            TimetableWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("課表", "Timetable"))
        .description(tr("下一堂課、今日課程或整週課表。", "Next class, today's classes or the whole week."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
