import SwiftUI

/// Sections the user can show, hide and reorder in the menu bar panel.
enum MenuBarSection: String, CaseIterable, Identifiable {
    case classes, talks, campusBus, gateBus, youbike, laundry, libraryBooking, events, weather
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classes: return tr("今日課程", "Today's classes")
        case .talks: return tr("系所演講", "Department talks")
        case .campusBus: return tr("校園公車", "Campus shuttle")
        case .gateBus: return tr("校門口公車（釘選）", "Gate buses (pinned)")
        case .youbike: return "YouBike"
        case .laundry: return tr("我的宿舍洗衣機", "My dorm laundry")
        case .libraryBooking: return tr("圖書館預約倒數", "Library booking countdown")
        case .events: return tr("近期行事曆", "Upcoming events")
        case .weather: return tr("天氣", "Weather")
        }
    }

    var icon: String {
        switch self {
        case .classes: return "graduationcap"
        case .talks: return "person.wave.2"
        case .campusBus: return "bus.fill"
        case .gateBus: return "bus.doubledecker"
        case .youbike: return "bicycle"
        case .laundry: return "washer"
        case .libraryBooking: return "timer"
        case .events: return "calendar"
        case .weather: return "cloud.sun"
        }
    }
}

enum MenuBarLabelMode: String, CaseIterable, Identifiable {
    case classOrIcon, nextBus, classThenBus, iconOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classOrIcon: return tr("下一堂課（一小時內）", "Next class (within 1 h)")
        case .nextBus: return tr("下一班校園公車", "Next campus shuttle")
        case .classThenBus: return tr("有課顯示課，否則顯示公車", "Class, otherwise shuttle")
        case .iconOnly: return tr("只顯示圖示", "Icon only")
        }
    }
}

/// Text in the menu bar. Driven by `model.clock` (ticks every 30 s): a TimelineView inside a
/// MenuBarExtra label makes SwiftUI rebuild the status item in a tight loop.
struct MenuBarLabel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage("bus.group") private var group = BusGroup.campus
    @AppStorage("bus.direction") private var direction = BusDirection.up

    var body: some View {
        let now = model.clock
        let mode = MenuBarLabelMode(rawValue: model.settings.menuBarLabel) ?? .classOrIcon
        let text: String? = {
            switch mode {
            case .iconOnly: return nil
            case .classOrIcon: return classText(now)
            case .nextBus: return busText(now)
            case .classThenBus: return classText(now) ?? busText(now)
            }
        }()
        HStack(spacing: 4) {
            // App logo as a template image, so it follows the light/dark menu bar.
            let _ = { WindowOpener.openWindow = openWindow }()
            Image("MenuBarIcon").renderingMode(.template)
            if let text { Text(text) }
        }
    }

    private func classText(_ now: Date) -> String? {
        guard let next = TimetableBuilder.currentOrNext(from: model.entries, now: now),
              next.status == .ongoing || next.start.timeIntervalSince(now) < 3600 else { return nil }
        return "\(next.status == .ongoing ? "▶︎" : next.start.clockText) \(next.entry.title.prefix(8))"
    }

    private func busText(_ now: Date) -> String? {
        guard let data = model.busData,
              let d = BusSchedule.upcoming(data, lines: Set(group.lines), direction: direction, now: now, limit: 1).first,
              d.time.timeIntervalSince(now) < 3 * 3600 else { return nil }
        return "\(d.time.clockText) \(d.line.shortName)"
    }
}

/// Panel shown from the menu bar icon at the top of the screen.
struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @AppStorage(myDepartmentKey) private var myDept = ""
    @Environment(\.openWindow) private var openWindow
    @AppStorage("bus.group") private var group = BusGroup.campus
    @AppStorage("bus.direction") private var direction = BusDirection.up
    @AppStorage("laundry.myArea") private var myArea = ""
    /// 自訂 mode: choose and reorder sections right in the panel.
    @State private var editing = false

    private var sections: [MenuBarSection] { model.settings.menuBarSections.compactMap(MenuBarSection.init(rawValue:)) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            VStack(alignment: .leading, spacing: 12) {
                if editing {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(tr("自訂選單列面板", "Customize the panel"), systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(tr("勾選要顯示的區塊，用箭頭調整順序。", "Tick the sections to show; use the arrows to reorder."))
                            .font(.caption2).foregroundStyle(.secondary)
                        MenuBarSectionRows()
                        Picker(tr("選單列文字", "Menu bar text"), selection: $model.settings.menuBarLabel) {
                            ForEach(MenuBarLabelMode.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .font(.callout)
                        HStack {
                            Button(tr("恢復預設", "Restore defaults")) {
                                model.settings.menuBarSections = AppSettings().menuBarSections
                                model.settings.menuBarLabel = AppSettings().menuBarLabel
                            }
                            Spacer()
                            Button(tr("更多設定…", "More settings…")) { open("settings") }
                        }
                        .buttonStyle(.borderless).font(.callout)
                    }
                } else {
                    if sections.isEmpty {
                        Text(tr("沒有顯示任何區塊，按「自訂」選擇要顯示的內容。", "No sections shown. Press Customize to choose some."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(sections.enumerated()), id: \.element) { i, section in
                        if i > 0 { Divider() }
                        view(for: section, now: ctx.date)
                    }
                }
                Divider()
                HStack {
                    if editing {
                        Button(tr("完成", "Done")) { editing = false }.keyboardShortcut(.defaultAction)
                    } else {
                        Button(tr("自訂…", "Customize…")) { editing = true }
                    }
                    Spacer()
                    Button(tr("開啟 NTHUMate", "Open NTHUMate")) { open(nil) }
                    Button { DockController.quit() } label: { Label(tr("結束", "Quit"), systemImage: "power") }
                        .help(tr("結束 NTHUMate", "Quit NTHUMate"))
                }
                .buttonStyle(.borderless)
            }
            .padding(14)
            .frame(width: 340)
        }
        .task(id: sections) {
            // Also runs when a section is switched on in 自訂, so its data is ready.
            if sections.contains(.laundry) { campus.laundry.start() }
            if sections.contains(.weather) && campus.weather.isEmpty { await campus.refreshWeather() }
            if sections.contains(.youbike) && model.bikeStations.isEmpty { await model.refreshBikes() }
        }
    }

    private func open(_ page: String?) {
        WindowOpener.openWindow = WindowOpener.openWindow ?? openWindow
        WindowOpener.route(URL(string: "nthumate://\(page ?? "")")!)
    }

    @ViewBuilder
    private func view(for section: MenuBarSection, now: Date) -> some View {
        switch section {
        case .classes: classSection(now)
        case .talks: talkSection(now)
        case .campusBus: busSection(now)
        case .gateBus: gateSection(now)
        case .youbike: bikeSection
        case .laundry: laundrySection(now)
        case .libraryBooking: bookingSection(now)
        case .events: eventSection(now)
        case .weather: weatherSection
        }
    }

    private func header(_ s: MenuBarSection, _ text: String? = nil) -> some View {
        Label(text ?? s.title, systemImage: s.icon).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func classSection(_ now: Date) -> some View {
        let today = TimetableBuilder.entries(on: now, from: model.entries)
        VStack(alignment: .leading, spacing: 8) {
            header(.classes, tr("今天 · \(now.formattedDay(language: model.language))", "Today · \(now.formattedDay(language: model.language))"))
            if today.isEmpty {
                if let next = TimetableBuilder.currentOrNext(from: model.entries, now: now) {
                    Text(tr("今天沒課。下一堂：", "No classes today. Next: ") + "\(next.start.formattedDay(language: model.language)) \(next.entry.title)")
                        .font(.callout)
                } else {
                    Text(tr("今天沒課", "No classes today")).font(.callout)
                }
            } else {
                if today.allSatisfy({ $0.endDate(on: now) <= now }) {
                    Text(tr("今天的課程結束了，辛苦了！", "All done for today — well done!")).font(.callout.weight(.medium))
                        .foregroundStyle(model.theme.accent)
                }
                ForEach(today) { e in
                    EntryRow(entry: e, theme: model.theme).opacity(e.endDate(on: now) < now ? 0.4 : 1)
                }
            }
            let talks = campus.talks.filter { $0.isOn(now) && $0.isUpcoming(now) }
            if !talks.isEmpty {
                Label(tr("今天的系所演講", "Department talks today"), systemImage: "person.wave.2")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange).padding(.top, 2)
                ForEach(talks.prefix(3)) { TalkRow(talk: $0, now: now, compact: true) }
            }
        }
        .task(id: myDept) { await campus.refreshTalks(department: myDept) }
    }

    @ViewBuilder
    private func talkSection(_ now: Date) -> some View {
        let upcoming = campus.talks.filter { $0.isUpcoming(now) }
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
        VStack(alignment: .leading, spacing: 8) {
            header(.talks, upcoming.isEmpty ? nil : tr("系所演講 · \(upcoming.count) 場", "Department talks · \(upcoming.count)"))
            if myDept.isEmpty {
                Text(tr("在課表頁的「系所演講」選擇你的系所", "Choose your department under Department talks on the Timetable page"))
                    .font(.callout).foregroundStyle(.secondary)
            } else if upcoming.isEmpty {
                Text(campus.talksLoading ? tr("載入中…", "Loading…") : tr("近期沒有演講", "No upcoming talks"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(upcoming.prefix(3)) { TalkRow(talk: $0, now: now, compact: true) }
        }
        .task(id: myDept) { await campus.refreshTalks(department: myDept) }
    }

    @ViewBuilder
    private func busSection(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                header(.campusBus)
                Spacer()
                Picker("", selection: $group) { ForEach(BusGroup.allCases) { Text($0.name).tag($0) } }
                    .labelsHidden().pickerStyle(.menu).fixedSize()
                Picker("", selection: $direction) {
                    ForEach(BusDirection.allCases) { Text($0.name(campus: group == .campus)).tag($0) }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
            }
            if let data = model.busData {
                let list = BusSchedule.upcoming(data, lines: Set(group.lines), direction: direction, now: now, limit: 4)
                if list.isEmpty { Text(tr("近期沒有班次", "No upcoming buses")).font(.callout) }
                ForEach(list) { d in
                    HStack {
                        Text(d.time.clockText).font(.body.monospacedDigit().weight(.semibold))
                        LineBadge(line: d.line, theme: model.theme, compact: true)
                        Text(d.startStopName).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(relativeMinutes(until: d.time, from: now)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(tr("載入中…", "Loading…")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func gateSection(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(.gateBus)
            if model.pinnedLines.isEmpty {
                Text(tr("在「校門口公車」釘選路線", "Pin routes in Gate Buses")).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.pinnedLines.prefix(5)) { line in
                let next = model.cityStatuses[line.id]?.arrivals.first { $0.date > now }
                HStack {
                    Text(line.routeName(model.language)).font(.callout.weight(.bold)).frame(minWidth: 44, alignment: .leading)
                    Text(tr("往", "→ ") + line.destination(model.language)).font(.caption).lineLimit(1)
                    Spacer()
                    if let next {
                        Text(relativeMinutes(until: next.date, from: now)).font(.caption.monospacedDigit())
                            .foregroundStyle(next.realtime ? Color.green : Color.secondary)
                    } else {
                        Text(model.cityStatuses[line.id]?.message ?? "…").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .task { await model.loadStatus(line) }
            }
        }
    }

    @ViewBuilder
    private var bikeSection: some View {
        let list = model.pinnedBikeStations.isEmpty ? Array(model.bikeStations.sorted { $0.available > $1.available }.prefix(3))
                                                    : Array(model.pinnedBikeStations.prefix(4))
        VStack(alignment: .leading, spacing: 6) {
            header(.youbike, model.pinnedBikeStations.isEmpty ? nil : tr("YouBike（釘選）", "YouBike (pinned)"))
            if list.isEmpty { Text(tr("載入中…", "Loading…")).font(.callout).foregroundStyle(.secondary) }
            ForEach(list) { s in
                HStack {
                    Text(s.name(model.language)).font(.callout).lineLimit(1)
                    Spacer()
                    Text(tr("可借 \(s.available)・空 \(s.emptyDocks)", "\(s.available) bikes · \(s.emptyDocks) docks"))
                        .font(.caption.monospacedDigit()).foregroundStyle(s.available == 0 ? .red : .secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func laundrySection(_ now: Date) -> some View {
        let laundry = campus.laundry
        VStack(alignment: .leading, spacing: 6) {
            header(.laundry)
            if let area = LaundryCatalog.shared.areas.first(where: { $0.slug == myArea }) {
                let washers = area.machines.filter(\.isWasher), dryers = area.machines.filter { !$0.isWasher }
                let free = { (l: [LaundryCatalog.Machine]) in l.filter { laundry.statuses[$0.mac]?.state == .available }.count }
                let soonest = area.machines.compactMap { laundry.statuses[$0.mac]?.remainingSeconds(now: now) }.min()
                HStack {
                    Text(area.name(model.language)).font(.callout)
                    Spacer()
                    Text(tr("洗 \(free(washers))/\(washers.count)・烘 \(free(dryers))/\(dryers.count)", "W \(free(washers))/\(washers.count) · D \(free(dryers))/\(dryers.count)"))
                        .font(.callout.monospacedDigit().weight(.semibold))
                }
                if let soonest, free(washers) == 0 {
                    Text(tr("最快 \(soonest / 60 + 1) 分鐘後有洗衣機", "A washer frees up in ~\(soonest / 60 + 1) min")).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(tr("到「宿舍洗衣機」設定我的宿舍", "Set your dorm in Dorm Laundry")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func bookingSection(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(.libraryBooking)
            if let b = LibraryBookingStore.shared.current {
                HStack {
                    Text(b.space.isEmpty ? tr("圖書館空間", "Library space") : b.space).font(.callout).lineLimit(1)
                    Spacer()
                    Text(now >= b.start ? LibraryBooking.remainingText(b.remaining(at: now))
                                        : tr("\(b.start.formatted(date: .omitted, time: .shortened)) 開始", "Starts \(b.start.formatted(date: .omitted, time: .shortened))"))
                        .font(.callout.weight(.semibold)).monospacedDigit()
                }
                ProgressView(value: 1 - b.progress(at: now)).tint(model.theme.accent)
            } else {
                Button(tr("記錄圖書館預約…", "Record a library booking…")) { open("library") }.buttonStyle(.link).font(.callout)
            }
        }
    }

    @ViewBuilder
    private func eventSection(_ now: Date) -> some View {
        let events = SchoolEvent.upcoming(model.allEvents, from: now, limit: 3)
        VStack(alignment: .leading, spacing: 6) {
            header(.events)
            if events.isEmpty { Text(tr("沒有近期事件", "Nothing coming up")).font(.callout) }
            ForEach(events) { e in
                HStack(alignment: .firstTextBaseline) {
                    Text(e.startDate.formattedDay(language: model.language)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .leading)
                    Text(e.title(model.language)).font(.callout).lineLimit(2)
                }
            }
        }
    }

    @ViewBuilder
    private var weatherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(.weather)
            if let today = campus.weather.first {
                HStack(spacing: 10) {
                    Image(systemName: today.symbol).symbolRenderingMode(model.settings.monochrome ? .monochrome : .multicolor).font(.title2)
                    VStack(alignment: .leading) {
                        Text("\(today.minT.map(String.init) ?? "–")–\(today.maxT.map(String.init) ?? "–")°C" + (today.rainChance.map { tr("・降雨 \($0)%", " · rain \($0)%") } ?? ""))
                            .font(.callout.weight(.semibold))
                        Text(today.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else {
                Text(tr("載入中…", "Loading…")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// Settings block: choose, order and hide menu bar panel sections, and the menu bar text.
struct MenuBarSettingsSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Section {
            Picker(tr("選單列文字", "Menu bar text"), selection: $model.settings.menuBarLabel) {
                ForEach(MenuBarLabelMode.allCases) { Text($0.title).tag($0.rawValue) }
            }
            MenuBarSectionRows()
            Button(tr("恢復預設", "Restore defaults")) {
                model.settings.menuBarSections = AppSettings().menuBarSections
                model.settings.menuBarLabel = AppSettings().menuBarLabel
            }
        } header: {
            Text(tr("選單列小工具", "Menu bar panel"))
        } footer: {
            Text(tr("勾選要顯示在螢幕上方選單列面板的區塊，用箭頭調整順序。", "Tick the sections to show in the menu bar panel and use the arrows to reorder them."))
        }
    }
}

/// Tick boxes and up/down arrows for the menu bar panel sections (used in the panel's 自訂 mode and in Settings).
struct MenuBarSectionRows: View {
    @EnvironmentObject private var model: AppModel

    private var enabled: [MenuBarSection] { model.settings.menuBarSections.compactMap(MenuBarSection.init(rawValue:)) }
    private var disabled: [MenuBarSection] { MenuBarSection.allCases.filter { !enabled.contains($0) } }

    var body: some View {
        ForEach(Array(enabled.enumerated()), id: \.element) { i, s in
            HStack {
                Toggle(isOn: Binding(get: { true }, set: { _ in model.settings.menuBarSections.removeAll { $0 == s.rawValue } })) {
                    Label(s.title, systemImage: s.icon)
                }
                Spacer()
                Button { move(i, by: -1) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless).disabled(i == 0).help(tr("上移", "Move up"))
                Button { move(i, by: 1) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless).disabled(i == enabled.count - 1).help(tr("下移", "Move down"))
            }
        }
        ForEach(disabled) { s in
            Toggle(isOn: Binding(get: { false }, set: { _ in model.settings.menuBarSections.append(s.rawValue) })) {
                Label(s.title, systemImage: s.icon).foregroundStyle(.secondary)
            }
        }
    }

    private func move(_ index: Int, by offset: Int) {
        var list = model.settings.menuBarSections.filter { MenuBarSection(rawValue: $0) != nil }
        let j = index + offset
        guard list.indices.contains(index), list.indices.contains(j) else { return }
        list.swapAt(index, j)
        model.settings.menuBarSections = list
    }
}
