import SwiftUI

/// 校門口公車: city + intercity (國道) buses at campus stops. Lines can be pinned.
struct TransitScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            CityBusList()
                .navigationTitle(tr("校門口公車", "Gate Buses"))
            .sourceFooter(.tdx, .operatorTimetable, .nthumods)
                .toolbar {
                    ToolbarItem {
                        Button { Task { await model.refreshCityRoutes(); await model.refreshPinnedStatuses() } } label: {
                            Label(tr("重新整理", "Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                        }
                    }
                }
        }
    }
}

/// YouBike 2.0 stations around campus, as its own section.
struct BikeScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            BikeList()
                .navigationTitle("YouBike 2.0")
            .sourceFooter(.youbike, .nthumods)
                .toolbar {
                    ToolbarItem {
                        Button { Task { await model.refreshBikes() } } label: {
                            Label(tr("重新整理", "Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                        }
                        .disabled(model.bikeLoading)
                    }
                }
        }
    }
}

// MARK: - City / intercity buses

struct CityBusList: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("transit.scope") private var gateOnly = true
    @AppStorage("transit.mode") private var mode = Mode.board
    @State private var category: CityBusCategory?
    @State private var query = ""
    @State private var detail: CityBusStopLine?

    enum Mode: String { case board, routes }

    private var lines: [CityBusStopLine] {
        model.cityStopLines.filter { line in
            (!gateOnly || line.isAtGate)
                && (category == nil || line.category == category)
                && (query.isEmpty || [line.routeNameZh, line.routeNameEn, line.directionZh, line.directionEn,
                                      line.destinationZh, line.destinationEn, line.stopNameZh]
                    .contains { $0.localizedCaseInsensitiveContains(query) })
        }
        .sorted { a, b in
            let order = CityBusCategory.allCases
            let ai = order.firstIndex(of: a.category) ?? 0, bi = order.firstIndex(of: b.category) ?? 0
            if ai != bi { return ai < bi }
            let byName = a.routeNameZh.localizedStandardCompare(b.routeNameZh)
            if byName != .orderedSame { return byName == .orderedAscending }
            return a.stopNameZh < b.stopNameZh
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            List {
                if !model.pinnedLines.isEmpty {
                    Section(tr("已釘選", "Pinned")) {
                        ForEach(model.pinnedLines) { line in
                            CityBusRow(line: line, now: ctx.date, expanded: true) { detail = line }
                        }
                        .onMove(perform: model.movePins)
                    }
                }
                Section {
                    filters
                    if lines.isEmpty {
                        Text(model.cityRoutes.isEmpty ? (model.cityBusError ?? tr("載入中…", "Loading…")) : tr("沒有符合的路線", "No matching routes"))
                            .foregroundStyle(.secondary)
                    } else if mode == .board {
                        LiveBoard(lines: lines, now: ctx.date) { detail = $0 }
                    } else {
                        ForEach(lines) { line in CityBusRow(line: line, now: ctx.date, expanded: false) { detail = line } }
                    }
                } header: {
                    Text(gateOnly ? tr("停靠校門口的路線", "Routes stopping at the gate") : tr("停靠校園的路線", "Routes stopping on campus"))
                } footer: {
                    Text(tr("每 30 秒自動更新。綠色「即時」為公車動態（TDX）預估到站，其餘為時刻表。國道客運目前沒有即時動態，只顯示時刻表。",
                            "Updates every 30 s. Green “Live” times come from real-time bus tracking (TDX); others are timetable. Intercity routes have timetables only."))
                }
            }
            .searchable(text: $query, prompt: tr("搜尋路線或目的地", "Search route or destination"))
            .listStyle(.inset)
        }
        // Keep the board live while this view is on screen.
        .task(id: "\(gateOnly)-\(category?.rawValue ?? "all")-\(mode.rawValue)") {
            while !Task.isCancelled {
                await model.loadStatuses(model.pinnedLines + lines, force: true)
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .sheet(item: $detail) { CityBusDetailSheet(line: $0) }
    }

    private var filters: some View {
        HStack {
            Picker("", selection: $mode) {
                Text(tr("即時看板", "Live board")).tag(Mode.board)
                Text(tr("依路線", "By route")).tag(Mode.routes)
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
            Picker("", selection: $category) {
                Text(tr("全部", "All")).tag(CityBusCategory?.none)
                ForEach(CityBusCategory.allCases) { Text($0.name).tag(Optional($0)) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 340)
            Spacer()
            Toggle(tr("只顯示校門口站", "Gate stops only"), isOn: $gateOnly).toggleStyle(.checkbox)
        }
    }
}

/// Every upcoming arrival at the selected stops in one chronological list, like a station display.
struct LiveBoard: View {
    @EnvironmentObject private var model: AppModel
    let lines: [CityBusStopLine]
    let now: Date
    var onSelect: (CityBusStopLine) -> Void

    private struct Row: Identifiable {
        let line: CityBusStopLine
        let arrival: CityBusArrival
        var id: String { "\(line.id)-\(arrival.date.timeIntervalSince1970)" }
    }

    var body: some View {
        let horizon = now.addingTimeInterval(3 * 3600)
        let rows = lines.flatMap { line in
            (model.cityStatuses[line.id]?.arrivals ?? [])
                .filter { $0.date > now.addingTimeInterval(-45) && $0.date < horizon }
                .prefix(3)
                .map { Row(line: line, arrival: $0) }
        }
        .sorted { $0.arrival.date < $1.arrival.date }
        let loaded = lines.filter { model.cityStatuses[$0.id] != nil }.count

        if rows.isEmpty {
            Text(loaded < lines.count ? tr("載入中… (\(loaded)/\(lines.count))", "Loading… (\(loaded)/\(lines.count))")
                                      : tr("三小時內沒有班次", "No buses in the next 3 hours"))
                .foregroundStyle(.secondary)
        }
        ForEach(rows.prefix(40)) { row in
            Button { onSelect(row.line) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.arrival.approaching ? tr("進站中", "Arriving") : relativeMinutes(until: row.arrival.date, from: now))
                            .font(.callout.weight(.bold)).monospacedDigit()
                            .foregroundStyle(row.arrival.realtime ? Color.green : Color.primary)
                        Text(row.arrival.date.clockText).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(width: 92, alignment: .leading)
                    RouteBadge(line: row.line)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("往 ", "To ") + row.line.destination(model.language)).font(.body.weight(.medium)).lineLimit(1)
                        Text(row.line.stopName(model.language) + " · " + row.line.category.name).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    LiveTag(arrival: row.arrival)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if loaded < lines.count && !rows.isEmpty {
            Text(tr("仍在載入其他路線 (\(loaded)/\(lines.count))", "Still loading routes (\(loaded)/\(lines.count))"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct RouteBadge: View {
    @EnvironmentObject private var model: AppModel
    let line: CityBusStopLine

    var body: some View {
        let hex = model.settings.busLineColors["cat-\(line.category.rawValue)"] ?? line.category.defaultColorHex
        Text(line.routeName(model.language))
            .font(.callout.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            .frame(minWidth: 54)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .foregroundStyle(model.theme.onColor(hex))
            .background(model.theme.color(hex), in: RoundedRectangle(cornerRadius: 6))
    }
}

struct LiveTag: View {
    let arrival: CityBusArrival
    var body: some View {
        HStack(spacing: 4) {
            if arrival.isLastBus { Text(tr("末班", "Last")).font(.caption2.weight(.bold)).foregroundStyle(.orange) }
            if arrival.realtime {
                Label(arrival.isExpectedDeparture ? tr("預計發車", "Exp. dep.") : tr("即時", "Live"),
                      systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption2.weight(.bold)).foregroundStyle(.green)
                if let plate = arrival.plate { Text(plate).font(.caption2.monospaced()).foregroundStyle(.secondary) }
            } else if arrival.isEstimated {
                Text(tr("推估", "Est.")).font(.caption2.weight(.semibold)).foregroundStyle(.orange)
            } else {
                Text(tr("時刻表", "Timetable")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct CityBusRow: View {
    @EnvironmentObject private var model: AppModel
    let line: CityBusStopLine
    let now: Date
    let expanded: Bool
    var onSelect: () -> Void = {}

    var body: some View {
        let status = model.cityStatuses[line.id]
        HStack(alignment: .center, spacing: 12) {
            RouteBadge(line: line)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("往 ", "To ") + line.destination(model.language)).font(.body.weight(.medium)).lineLimit(1)
                Text("\(line.category.name) · \(line.stopName(model.language)) · \(line.direction(model.language))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            arrivals(status)
            Button { model.togglePin(line) } label: {
                Image(systemName: model.isPinned(line) ? "pin.fill" : "pin")
                    .foregroundStyle(model.isPinned(line) ? model.theme.accent : .secondary)
            }
            .buttonStyle(.plain)
            .help(model.isPinned(line) ? tr("取消釘選", "Unpin") : tr("釘選", "Pin"))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .task(id: line.id) { await model.loadStatus(line) }
    }

    @ViewBuilder
    private func arrivals(_ status: CityBusStatus?) -> some View {
        if let status {
            let upcoming = status.arrivals.filter { $0.date > now.addingTimeInterval(-45) }
            if let first = upcoming.first {
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 4) {
                        if first.realtime {
                            Text(first.isExpectedDeparture ? tr("預計", "Exp.") : tr("即時", "Live"))
                                .font(.caption2.weight(.bold)).foregroundStyle(.green)
                        }
                        Text(first.approaching ? tr("進站中", "Arriving") : relativeMinutes(until: first.date, from: now))
                            .font(.callout.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(first.realtime ? Color.green : Color.primary)
                    }
                    Text((first.isEstimated ? "≈ " : "") + upcoming.prefix(expanded ? 4 : 3).map(\.date.clockText).joined(separator: "  "))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if let f = first.frequencyText { Text(f).font(.caption2).foregroundStyle(.secondary) }
                }
            } else {
                Text(status.message ?? "").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

/// Live timetable for one route at one stop.
struct CityBusDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let line: CityBusStopLine
    @State private var status: CityBusStatus?

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                Form {
                    Section {
                        HStack(spacing: 12) {
                            RouteBadge(line: line)
                            VStack(alignment: .leading) {
                                Text(tr("往 ", "To ") + line.destination(model.language)).font(.headline)
                                Text("\(line.category.name) · \(line.direction(model.language))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { model.togglePin(line) } label: {
                                Label(model.isPinned(line) ? tr("已釘選", "Pinned") : tr("釘選", "Pin"),
                                      systemImage: model.isPinned(line) ? "pin.fill" : "pin")
                            }
                        }
                        LabeledContent(tr("上車站", "Stop"), value: line.stopName(model.language))
                        if let n = status?.activeBuses, n > 0 {
                            LabeledContent(tr("行駛中車輛", "Buses running"), value: "\(n)")
                        }
                        if let note = status?.liveNote { Text(note).foregroundStyle(.orange) }
                    }
                    Section(tr("即時時刻表", "Live timetable")) {
                        if let status {
                            let list = status.arrivals.filter { $0.date > ctx.date.addingTimeInterval(-45) }
                            if list.isEmpty { Text(status.message ?? tr("近期沒有班次", "No upcoming buses")).foregroundStyle(.secondary) }
                            ForEach(list) { a in
                                HStack {
                                    Text(a.date.clockText).font(.title3.monospacedDigit().weight(.semibold))
                                    Text(a.approaching ? tr("進站中", "Arriving") : relativeMinutes(until: a.date, from: ctx.date))
                                        .foregroundStyle(a.realtime ? Color.green : Color.secondary)
                                    Spacer()
                                    LiveTag(arrival: a)
                                }
                            }
                        } else {
                            ProgressView()
                        }
                    }
                    Section {
                        if let note = status?.sourceNote {
                            Text(note).font(.caption).foregroundStyle(.orange)
                            if let op = OperatorTimetable.forLine(line) {
                                Link(tr("查看\(op.operatorName)官方時刻表", "Open \(op.operatorName) timetable"), destination: op.sourceURL)
                                    .font(.caption)
                            }
                        }
                        Text(tr("資料來源：交通部 TDX 運輸資料流通服務。每 30 秒更新。", "Source: MOTC TDX. Updates every 30 seconds."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
            .navigationTitle(line.routeName(model.language))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { dismiss() } } }
            .task {
                while !Task.isCancelled {
                    status = await APIClient().fetchLiveCityBusStatus(line, limit: 10)
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}

// MARK: - Bikes

struct BikeList: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    private var stations: [BikeStation] {
        model.bikeStations
            .filter { query.isEmpty || $0.nameZh.localizedCaseInsensitiveContains(query) || $0.nameEn.localizedCaseInsensitiveContains(query) }
            .sorted { $0.nameZh < $1.nameZh }
    }

    var body: some View {
        List {
            if !model.pinnedBikeStations.isEmpty {
                Section(tr("已釘選", "Pinned")) {
                    ForEach(model.pinnedBikeStations) { BikeRow(station: $0) }
                }
            }
            Section {
                if stations.isEmpty {
                    Text(model.bikeLoading ? tr("載入中…", "Loading…") : (model.bikeError ?? tr("沒有站點", "No stations")))
                        .foregroundStyle(.secondary)
                }
                ForEach(stations) { BikeRow(station: $0) }
            } header: {
                Text(tr("YouBike 2.0 校園周邊站點", "YouBike 2.0 stations near campus"))
            } footer: {
                if let updated = model.bikeUpdated {
                    Text(tr("更新於 ", "Updated ") + updated.formatted(date: .omitted, time: .shortened) + tr("・資料來源：YouBike 微笑單車", " · Source: YouBike"))
                }
            }
        }
        .listStyle(.inset)
        .searchable(text: $query, prompt: tr("搜尋站點", "Search stations"))
        .task { if model.bikeStations.isEmpty || (model.bikeUpdated.map { Date().timeIntervalSince($0) > 60 } ?? true) { await model.refreshBikes() } }
    }
}

struct BikeRow: View {
    @EnvironmentObject private var model: AppModel
    let station: BikeStation

    var body: some View {
        HStack(spacing: 12) {
            BikeGauge(station: station, theme: model.theme)
            VStack(alignment: .leading, spacing: 2) {
                Text(station.name(model.language)).font(.body.weight(.medium)).lineLimit(1)
                Text(station.addressZh).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(tr("可借 \(station.available)", "\(station.available) bikes")).font(.callout.weight(.semibold)).monospacedDigit()
                Text(tr("電輔 \(station.electric)・空位 \(station.emptyDocks)", "\(station.electric) e-bikes · \(station.emptyDocks) docks"))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if !station.isActive { Text(tr("暫停營運", "Suspended")).font(.caption2).foregroundStyle(.orange) }
            }
            Button { model.togglePin(station) } label: {
                Image(systemName: model.isPinned(station) ? "pin.fill" : "pin")
                    .foregroundStyle(model.isPinned(station) ? model.theme.accent : .secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }
}

/// Ring showing how full a station is; red when nearly empty.
struct BikeGauge: View {
    let station: BikeStation
    let theme: Theme

    var body: some View {
        let hex = station.available == 0 ? "#E53935" : station.available <= 3 ? "#FB8C00" : "#FFB300"
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 4)
            Circle().trim(from: 0, to: max(station.fillRatio, 0.02))
                .stroke(theme.color(hex), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(station.available)").font(.caption.weight(.bold)).monospacedDigit()
        }
        .frame(width: 34, height: 34)
    }
}
