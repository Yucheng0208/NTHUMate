import SwiftUI

struct BusScreen: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("bus.group") private var group = BusGroup.campus
    @AppStorage("bus.direction") private var direction = BusDirection.up
    @AppStorage("bus.showPast") private var showPast = false
    @State private var lineFilter: BusLine?
    @State private var day = DayMode.today
    @State private var selected: BusDeparture?

    enum DayMode: String, CaseIterable { case today, weekday, weekend }

    private var lines: Set<BusLine> { lineFilter.map { [$0] } ?? Set(group.lines) }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        controls
                        if let data = model.busData {
                            content(data: data, now: ctx.date)
                        } else if model.busLoading {
                            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ContentUnavailableView(tr("無法取得公車資料", "Bus data unavailable"),
                                                   systemImage: "bus", description: Text(model.busError ?? ""))
                        }
                    }
                    .padding()
                    .frame(minWidth: 380, maxWidth: .infinity)

                    if let selected {
                        Divider()
                        BusDepartureDetail(departure: selected, now: ctx.date) { self.selected = nil }
                            .frame(width: 300)
                    }
                }
            }
            .navigationTitle(tr("公車", "Bus"))
            .sourceFooter(.affairsBus, .nthumods)
            .toolbar {
                ToolbarItem {
                    Button { Task { await model.refreshBus() } } label: {
                        Label(tr("重新整理", "Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .disabled(model.busLoading)
                }
            }
            .onChange(of: group) { _, _ in lineFilter = nil; selected = nil }
            .onChange(of: direction) { _, _ in selected = nil }
        }
    }

    /// Every control has a fixed width and a fixed slot, so switching 校園公車 ↔ 南大區間車
    /// (whose direction and line names differ in length) never moves anything.
    private var controls: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text(tr("路線", "Service")).font(.caption).foregroundStyle(.secondary)
                FixedSegmented(selection: $group, options: BusGroup.allCases.map { ($0, $0.name) }, segmentWidth: 118)
                Text(tr("日期", "Day")).font(.caption).foregroundStyle(.secondary)
                FixedSegmented(selection: $day, options: [(DayMode.today, tr("今天", "Today")), (.weekday, tr("平日", "Weekday")), (.weekend, tr("假日", "Weekend"))],
                               segmentWidth: 66)
            }
            GridRow {
                Text(tr("方向", "Direction")).font(.caption).foregroundStyle(.secondary)
                FixedSegmented(selection: $direction, options: BusDirection.allCases.map { ($0, $0.name(campus: group == .campus)) },
                               segmentWidth: 118)
                Text(tr("線別", "Line")).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    FilterChip(title: tr("全部", "All"), active: lineFilter == nil, color: model.theme.accent) { lineFilter = nil }
                    ForEach(group.lines) { line in
                        FilterChip(title: line.name, active: lineFilter == line, color: model.theme.lineColor(line)) {
                            lineFilter = lineFilter == line ? nil : line
                        }
                    }
                }
                .frame(width: 210, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func content(data: BusData, now: Date) -> some View {
        let all: [BusDeparture] = {
            switch day {
            case .today: return BusSchedule.departures(data, lines: lines, direction: direction, on: now)
            case .weekday: return BusSchedule.departures(data, lines: lines, direction: direction, on: now, weekendOverride: false)
            case .weekend: return BusSchedule.departures(data, lines: lines, direction: direction, on: now, weekendOverride: true)
            }
        }()
        let upcoming = all.filter { $0.time > now }
        let shown = (day != .today || showPast) ? all : upcoming

        if day == .today {
            NextBusHero(next: BusSchedule.upcoming(data, lines: lines, direction: direction, now: now, limit: 3), now: now)
        }

        HStack {
            if let info = BusSchedule.serviceInfo(data, group: group, direction: direction), let d = info.duration {
                Text(tr("適用期間 \(d)", "Valid \(d)")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if day == .today { Toggle(tr("顯示已發車", "Show departed"), isOn: $showPast).toggleStyle(.checkbox).font(.caption) }
        }

        if shown.isEmpty {
            ContentUnavailableView(tr("今日已無班次", "No more buses today"), systemImage: "moon.zzz")
        } else {
            List(shown, selection: Binding(get: { selected?.id }, set: { id in selected = shown.first { $0.id == id } })) { dep in
                BusRow(departure: dep, now: now, dimmed: day == .today && dep.time <= now).tag(dep.id)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }

        HStack {
            if let updated = model.busUpdated {
                Text(tr("資料更新：", "Updated: ") + updated.formatted(date: .abbreviated, time: .shortened))
            }
            Text(tr("資料來源：清華大學事務處", "Source: NTHU General Affairs"))
        }
        .font(.caption2).foregroundStyle(.tertiary)
    }
}

struct FilterChip: View {
    let title: String
    let active: Bool
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 64)
                .padding(.vertical, 4)
                .background(active ? color.opacity(0.9) : Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(active ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct NextBusHero: View {
    @EnvironmentObject private var model: AppModel
    let next: [BusDeparture]
    let now: Date

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            if let first = next.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("下一班", "Next bus")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(first.time.clockText).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        LineBadge(line: first.line, theme: model.theme)
                    }
                    Text("\(relativeMinutes(until: first.time, from: now)) · \(first.startStopName)\(first.notes.isEmpty ? "" : " · " + first.notes.joined(separator: "、"))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(next.dropFirst()) { d in
                        HStack(spacing: 6) {
                            LineBadge(line: d.line, theme: model.theme, compact: true)
                            Text(d.time.clockText).monospacedDigit().font(.title3.weight(.medium))
                        }
                    }
                }
            } else {
                Text(tr("近期沒有班次", "No upcoming buses")).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct BusRow: View {
    @EnvironmentObject private var model: AppModel
    let departure: BusDeparture
    let now: Date
    let dimmed: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(departure.time.clockText).font(.body.monospacedDigit().weight(.semibold)).frame(width: 56, alignment: .leading)
            LineBadge(line: departure.line, theme: model.theme)
            Text(departure.startStopName).font(.callout).foregroundStyle(.secondary)
            ForEach(departure.notes, id: \.self) { note in
                Text(note).font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
            }
            Spacer()
            if !dimmed && departure.time > now && departure.time.timeIntervalSince(now) < 3 * 3600 {
                Text(relativeMinutes(until: departure.time, from: now)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .opacity(dimmed ? 0.4 : 1)
        .padding(.vertical, 2)
    }
}

struct BusDepartureDetail: View {
    @EnvironmentObject private var model: AppModel
    let departure: BusDeparture
    let now: Date
    var onClose: () -> Void

    var body: some View {
        let route = departure.route
        let stops = route.stops(model.language)
        let color = model.theme.lineColor(departure.line)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    LineBadge(line: departure.line, theme: model.theme)
                    Text(departure.direction.name(campus: departure.line.isCampus)).font(.headline)
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Text(departure.line.viaText).font(.caption).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { i, stop in
                        let arrival = departure.arrival(atStop: i)
                        HStack(alignment: .center, spacing: 10) {
                            ZStack {
                                Rectangle().fill(color.opacity(i == 0 ? 0 : 1)).frame(width: 3).frame(maxHeight: .infinity, alignment: .top)
                                    .offset(y: -14).frame(height: 28)
                                Circle().strokeBorder(color, lineWidth: 3).background(Circle().fill(.background)).frame(width: 14, height: 14)
                            }
                            .frame(width: 16, height: 36)
                            Text(stop).font(.callout).foregroundStyle(arrival == nil ? .tertiary : .primary)
                            Spacer()
                            if let arrival {
                                Text(arrival.clockText).font(.callout.monospacedDigit())
                                    .foregroundStyle(arrival < now ? .secondary : .primary)
                            }
                        }
                    }
                }
                if !departure.notes.isEmpty {
                    Text(departure.notes.joined(separator: "、")).font(.caption).foregroundStyle(.secondary)
                }
                Text(tr("各站時間為依路線估算，實際以現場為準。", "Stop times are estimates based on typical travel time."))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding()
        }
    }
}
