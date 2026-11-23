import SwiftUI

/// Small pill showing a bus line in its (customisable) colour.
struct LineBadge: View {
    let line: BusLine
    let theme: Theme
    var compact = false

    var body: some View {
        let hex = theme.lineHex(line)
        Text(compact ? line.shortName : line.name)
            .font(compact ? .caption2.weight(.bold) : .caption.weight(.semibold))
            .padding(.horizontal, compact ? 5 : 8)
            .padding(.vertical, 2)
            .foregroundStyle(theme.onColor(hex))
            .background(theme.color(hex), in: Capsule())
    }
}

/// Coloured left bar + title used for course rows in the app and widgets.
struct EntryRow: View {
    let entry: TimetableEntry
    let theme: Theme
    var showDay = false

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(theme.courseColor(id: entry.sourceID, index: entry.colorIndex))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text((showDay ? DayNames.short(entry.day) + " " : "") + entry.timeText)
                        .monospacedDigit()
                    if !entry.location.isEmpty { Text(entry.location).lineLimit(1) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
