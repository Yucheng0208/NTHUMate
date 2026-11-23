import SwiftUI

/// Week grid. The vertical axis is clock time, so edited period times and free-form
/// custom items are positioned exactly; period labels sit at each period's start.
struct TimetableGridView: View {
    let entries: [TimetableEntry]
    let settings: AppSettings
    var minuteHeight: CGFloat = 1.05
    var onSelect: (TimetableEntry) -> Void = { _ in }

    private var theme: Theme { Theme(settings: settings) }
    private let timeColumnWidth: CGFloat = 40
    private let headerHeight: CGFloat = 28

    private var periods: [PeriodTime] { settings.visiblePeriods }
    private var days: [Int] { TimetableBuilder.visibleDays(for: entries, showWeekend: settings.showWeekend) }

    private var range: (start: Int, end: Int) {
        let starts = periods.map(\.start) + entries.map(\.start)
        let ends = periods.map(\.end) + entries.map(\.end)
        let s = (starts.min() ?? 480) / 30 * 30
        let e = ((ends.max() ?? 1080) + 29) / 30 * 30
        return (s, max(e, s + 60))
    }

    private func y(_ minutes: Int) -> CGFloat { CGFloat(minutes - range.start) * minuteHeight }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            GeometryReader { geo in
                let columnWidth = (geo.size.width - timeColumnWidth) / CGFloat(max(days.count, 1))
                let today = context.date.campusWeekdayIndex
                let nowMinutes = context.date.campusMinutesOfDay

                ZStack(alignment: .topLeading) {
                    // Day headers
                    ForEach(Array(days.enumerated()), id: \.element) { i, day in
                        Text(DayNames.short(day))
                            .font(.caption.weight(day == today ? .bold : .medium))
                            .foregroundStyle(day == today ? theme.accent : .secondary)
                            .frame(width: columnWidth, height: headerHeight)
                            .offset(x: timeColumnWidth + CGFloat(i) * columnWidth)
                    }

                    // Today column highlight
                    if let i = days.firstIndex(of: today) {
                        Rectangle()
                            .fill(theme.accent.opacity(0.06))
                            .frame(width: columnWidth, height: y(range.end))
                            .offset(x: timeColumnWidth + CGFloat(i) * columnWidth, y: headerHeight)
                    }

                    // Period rows
                    ForEach(periods) { p in
                        Rectangle()
                            .fill(Color.secondary.opacity(0.07))
                            .frame(width: geo.size.width - timeColumnWidth, height: max(y(p.end) - y(p.start), 1))
                            .offset(x: timeColumnWidth, y: headerHeight + y(p.start))
                        VStack(spacing: 0) {
                            Text(p.label).font(.caption2.weight(.bold))
                            Text(clockString(fromMinutes: p.start)).font(.system(size: 8)).monospacedDigit()
                        }
                        .foregroundStyle(.secondary)
                        .frame(width: timeColumnWidth)
                        .offset(y: headerHeight + y(p.start) + 2)
                    }

                    // Blocks
                    ForEach(entries.filter { days.contains($0.day) }) { entry in
                        let col = CGFloat(days.firstIndex(of: entry.day) ?? 0)
                        let hex = theme.courseHex(id: entry.sourceID, index: entry.colorIndex)
                        Button { onSelect(entry) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(4)
                                    .minimumScaleFactor(0.7)
                                if !entry.location.isEmpty {
                                    Text(entry.location).font(.system(size: 9)).lineLimit(2).opacity(0.85)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(4)
                            .frame(width: columnWidth - 3, height: max(y(entry.end) - y(entry.start) - 2, 18), alignment: .topLeading)
                            .foregroundStyle(theme.onColor(hex))
                            .background(theme.color(hex), in: RoundedRectangle(cornerRadius: 6))
                            .overlay {
                                if entry.isCustom {
                                    RoundedRectangle(cornerRadius: 6).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3]))
                                        .foregroundStyle(theme.onColor(hex).opacity(0.5))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .offset(x: timeColumnWidth + col * columnWidth + 1.5, y: headerHeight + y(entry.start) + 1)
                    }

                    // Now indicator
                    if let i = days.firstIndex(of: today), nowMinutes >= range.start, nowMinutes <= range.end {
                        HStack(spacing: 0) {
                            Circle().frame(width: 7, height: 7)
                            Rectangle().frame(height: 1.5)
                        }
                        .foregroundStyle(theme.accent)
                        .frame(width: columnWidth + 4)
                        .offset(x: timeColumnWidth + CGFloat(i) * columnWidth - 4, y: headerHeight + y(nowMinutes) - 3.5)
                    }
                }
            }
            .frame(height: headerHeight + y(range.end) + 4)
        }
    }
}
