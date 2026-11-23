import SwiftUI

// MARK: - Overview (weather + quick status)

struct CampusOverviewScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @ObservedObject private var laundry: LaundryLiveClient
    @AppStorage("laundry.myArea") private var myArea = ""

    init(campus: CampusModel) { _laundry = ObservedObject(wrappedValue: campus.laundry) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    weatherCard
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                        libraryCard
                        venuesCard
                        laundryCard
                        diningCard
                    }
                }
                .padding()
            }
            .navigationTitle(tr("校園總覽", "Campus Overview"))
            .sourceFooter(.openMeteo, .library, .peo, .wipepay, .nthusa)
            .polling(every: 60) { await campus.refreshOverview() }
            .onAppear { laundry.start() }
        }
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(tr("新竹市東區天氣", "Weather · Hsinchu East"), systemImage: "cloud.sun").font(.headline)
            if campus.weather.isEmpty {
                Text(campus.errors["weather"] ?? tr("載入中…", "Loading…")).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 0) {
                    ForEach(campus.weather.prefix(5)) { d in
                        VStack(spacing: 4) {
                            Text(AppConstants.campusCalendar.isDateInToday(d.day) ? tr("今天", "Today") : DayNames.short(d.day.campusWeekdayIndex))
                                .font(.caption.weight(.semibold))
                            Image(systemName: d.symbol).symbolRenderingMode(model.settings.monochrome ? .monochrome : .multicolor).font(.title2)
                            Text("\(d.minT.map(String.init) ?? "–")–\(d.maxT.map(String.init) ?? "–")°").font(.callout.monospacedDigit())
                            if let p = d.rainChance { Label("\(p)%", systemImage: "drop.fill").font(.caption2).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let today = campus.weather.first { Text(today.summary).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func card<Content: View>(_ title: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline)
            content()
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var libraryCard: some View {
        card(tr("圖書館座位", "Library seats"), "books.vertical") {
            let seats = campus.library.filter { !$0.isRooms }
            let rooms = campus.library.filter { $0.isRooms }
            Text(tr("空位 \(seats.reduce(0) { $0 + $1.count })", "\(seats.reduce(0) { $0 + $1.count }) seats free"))
                .font(.title2.weight(.bold)).monospacedDigit()
            Text(tr("可預約空間 \(rooms.reduce(0) { $0 + $1.count }) 間", "\(rooms.reduce(0) { $0 + $1.count }) rooms free"))
                .font(.callout).foregroundStyle(.secondary)
            let s = LibraryZone.Branch.main.openStatus()
            Text(tr("總圖：", "Main: ") + s.text).font(.caption).foregroundStyle(s.open ? .green : .secondary)
        }
    }

    private var venuesCard: some View {
        card(tr("運動場館人數", "Sports venues"), "figure.run") {
            ForEach(campus.venues.prefix(4)) { v in
                HStack {
                    Text(v.name(model.language)).font(.callout)
                    Spacer()
                    Text("\(v.entry_count_now)").font(.callout.weight(.semibold)).monospacedDigit()
                }
            }
            if campus.venues.isEmpty { Text(campus.errors["venues"] ?? tr("載入中…", "Loading…")).foregroundStyle(.secondary) }
        }
    }

    private var laundryCard: some View {
        card(tr("宿舍洗衣機", "Dorm laundry"), "washer") {
            let area = LaundryCatalog.shared.areas.first { $0.slug == myArea }
            if let area {
                let machines = area.machines
                let free = machines.filter { laundry.statuses[$0.mac]?.state == .available }
                Text(area.name(model.language)).font(.caption).foregroundStyle(.secondary)
                Text(tr("洗衣 \(free.filter(\.isWasher).count)/\(machines.filter(\.isWasher).count) · 烘衣 \(free.filter { !$0.isWasher }.count)/\(machines.filter { !$0.isWasher }.count) 可用",
                        "Washers \(free.filter(\.isWasher).count)/\(machines.filter(\.isWasher).count) · Dryers \(free.filter { !$0.isWasher }.count)/\(machines.filter { !$0.isWasher }.count) free"))
                    .font(.callout.weight(.semibold))
            } else {
                let free = laundry.statuses.values.filter { $0.state == .available }.count
                Text(tr("全校可用 \(free) 台", "\(free) machines free campus-wide")).font(.title3.weight(.semibold))
                Text(tr("到「宿舍洗衣機」設定我的宿舍", "Set your dorm in Dorm Laundry")).font(.caption).foregroundStyle(.secondary)
            }
            if !laundry.connected { Text(tr("連線中…", "Connecting…")).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var diningCard: some View {
        card(tr("餐廳營業", "Dining"), "fork.knife") {
            let shops = campus.dining.flatMap(\.restaurants)
            let open = shops.filter { $0.openStatus().isOpen }
            Text(tr("營業中 \(open.count) / \(shops.count)", "\(open.count) of \(shops.count) open")).font(.title3.weight(.semibold))
            Text(open.prefix(4).map(\.name).joined(separator: "、")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}

// MARK: - Library

struct LibraryScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @AppStorage("library.grouping") private var grouping = Grouping.branch
    @AppStorage("library.category") private var category = ""
    @AppStorage("library.availableOnly") private var availableOnly = false

    enum Grouping: String { case branch, type }

    private var zones: [LibraryZone] {
        campus.library.filter { z in
            (category.isEmpty || z.category.rawValue == category) && (!availableOnly || z.count > 0)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LibraryBookingCard().padding([.horizontal, .top])
                if grouping == .branch {
                    // Each branch: a header, then one small block per space type (研究小間, 討論室, 聆賞席…).
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(LibraryZone.Branch.allCases) { branch in
                            let list = zones.filter { $0.branch == branch }
                            if !list.isEmpty { LibraryBranchSection(branch: branch, zones: list) }
                        }
                    }
                    .padding()
                } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(LibraryZone.Category.allCases, id: \.self) { cat in
                            let list = zones.filter { $0.category == cat }
                            if !list.isEmpty {
                                LibraryBranchCard(title: cat.name, icon: cat.icon, status: nil, zones: list, showBranch: true)
                            }
                        }
                }
                .padding()
                }
                HStack {
                    Link(tr("前往圖書館空間預約系統", "Open the library booking system"), destination: URL(string: "https://libsms.lib.nthu.edu.tw")!)
                    Spacer()
                    UpdatedFooter(date: campus.libraryUpdated, source: tr("清華大學圖書館", "NTHU Library"))
                }
                .font(.caption)
                .padding(.horizontal)
                .padding(.bottom)
            }
            .overlay {
                if campus.library.isEmpty {
                    ContentUnavailableView(tr("載入中…", "Loading…"), systemImage: "books.vertical", description: Text(campus.errors["library"] ?? ""))
                } else if zones.isEmpty {
                    ContentUnavailableView(tr("沒有符合的空間", "No matching spaces"), systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                WrappingFilterBar {
                    Picker("", selection: $grouping) {
                        Text(tr("依館別", "By branch")).tag(Grouping.branch)
                        Text(tr("依空間類型", "By type")).tag(Grouping.type)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Picker(tr("類型", "Type"), selection: $category) {
                        Text(tr("全部類型", "All types")).tag("")
                        Divider()
                        ForEach(LibraryZone.Category.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0.rawValue) }
                    }
                    .fixedSize()
                    Toggle(tr("只看有空位", "Available only"), isOn: $availableOnly).toggleStyle(.checkbox)
                    let seats = campus.library.filter { !$0.isRooms }.reduce(0) { $0 + $1.count }
                    Text(tr("全館空位 \(seats)", "\(seats) seats free")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(tr("圖書館即時座位", "Library Seats"))
            .sourceFooter(.library)
            .polling(every: 30) { await campus.refreshLibrary() }
        }
    }
}

/// One library branch: header with opening status and totals, then a grid of space-type blocks.
struct LibraryBranchSection: View {
    @EnvironmentObject private var model: AppModel
    let branch: LibraryZone.Branch
    let zones: [LibraryZone]

    var body: some View {
        let status = branch.openStatus()
        let seats = zones.filter { !$0.isRooms }.reduce(0) { $0 + $1.count }
        let rooms = zones.filter { $0.isRooms }.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: branch == .moonlight ? "moon.stars" : "books.vertical").foregroundStyle(model.theme.accent)
                Text(branch.name).font(.title3.weight(.semibold))
                Text(status.text).font(.caption.weight(.medium))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((status.open ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                    .foregroundStyle(status.open ? .green : .secondary)
                Spacer()
                if zones.contains(where: { !$0.isRooms }) {
                    Text(tr("空座位 \(seats)", "\(seats) seats free")).font(.callout.weight(.semibold)).monospacedDigit()
                }
                if zones.contains(where: { $0.isRooms }) {
                    Text(tr("可預約 \(rooms) 間", "\(rooms) rooms free")).font(.callout.weight(.semibold)).monospacedDigit()
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(LibraryZone.Category.allCases, id: \.self) { cat in
                    let list = zones.filter { $0.category == cat }
                    if !list.isEmpty {
                        LibraryBranchCard(title: cat.name, icon: cat.icon, status: nil, zones: list, showBranch: false)
                    }
                }
            }
        }
    }
}

/// A block of library zones (a branch, or a space type across branches).
struct LibraryBranchCard: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let icon: String
    let status: (open: Bool, text: String)?
    let zones: [LibraryZone]
    let showBranch: Bool

    var body: some View {
        let seats = zones.filter { !$0.isRooms }.reduce(0) { $0 + $1.count }
        let rooms = zones.filter { $0.isRooms }.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: icon).foregroundStyle(model.theme.accent)
                Text(title).font(.headline)
                Spacer()
                if let status {
                    Text(status.text).font(.caption.weight(.medium))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background((status.open ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                        .foregroundStyle(status.open ? .green : .secondary)
                }
            }
            HStack(spacing: 18) {
                if zones.contains(where: { !$0.isRooms }) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(seats)").font(.title.weight(.bold)).monospacedDigit()
                        Text(tr("空座位", "free seats")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if zones.contains(where: { $0.isRooms }) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(rooms)").font(.title.weight(.bold)).monospacedDigit()
                        Text(tr("可預約空間", "rooms free")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            ForEach(zones) { z in
                HStack(spacing: 10) {
                    Image(systemName: showBranch ? "building.columns" : z.category.icon).frame(width: 18).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(z.name(model.language)).font(.callout).lineLimit(1)
                            if showBranch { Text(z.branch.name).font(.caption2).foregroundStyle(.secondary) }
                        }
                        if let cap = z.capacity {
                            LevelBar(ratio: Double(z.count) / Double(cap),
                                     colorHex: z.count == 0 ? "#E53935" : Double(z.count) / Double(cap) < 0.2 ? "#FB8C00" : "#43A047",
                                     theme: model.theme)
                        }
                    }
                    Text(z.isRooms ? tr("\(z.count) 間", "\(z.count)") : tr("\(z.count) 位", "\(z.count)"))
                        .font(.callout.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(z.count == 0 ? .red : .primary)
                        .frame(minWidth: 44, alignment: .trailing)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Sports venues

enum VenueCategory: String, CaseIterable, Identifiable {
    case ball, swim, fitness, other
    var id: String { rawValue }
    var name: String {
        switch self {
        case .ball: return tr("球類運動", "Ball sports")
        case .swim: return tr("游泳", "Swimming")
        case .fitness: return tr("健身重訓", "Fitness")
        case .other: return tr("其他", "Other")
        }
    }
    var icon: String {
        switch self {
        case .ball: return "figure.badminton"
        case .swim: return "figure.pool.swim"
        case .fitness: return "dumbbell"
        case .other: return "figure.run"
        }
    }
    static func of(_ v: VenueOccupancy) -> VenueCategory {
        let n = v.project_name
        if n.contains("游泳") { return .swim }
        if n.contains("重訓") || n.contains("健身") { return .fitness }
        if n.contains("球") { return .ball }
        return .other
    }
}

struct SportsVenuesScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @AppStorage("venues.category") private var category = ""
    @AppStorage("venues.sort") private var sortByBusy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(VenueCategory.allCases.filter { category.isEmpty || $0.rawValue == category }) { cat in
                        let list = campus.venues.filter { VenueCategory.of($0) == cat }
                            .sorted { sortByBusy ? $0.busyRatio < $1.busyRatio : $0.project_id < $1.project_id }
                        if !list.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label(cat.name, systemImage: cat.icon).font(.headline)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)], spacing: 14) {
                                    ForEach(list) { VenueCard(venue: $0) }
                                }
                            }
                        }
                    }
                    UpdatedFooter(date: campus.venuesUpdated, source: tr("清華大學體育室閘門", "NTHU PE Office gates"))
                }
                .padding()
            }
            .overlay { if campus.venues.isEmpty { ContentUnavailableView(tr("載入中…", "Loading…"), systemImage: "figure.run", description: Text(campus.errors["venues"] ?? "")) } }
            .safeAreaInset(edge: .top, spacing: 0) {
                WrappingFilterBar {
                    Picker(tr("分類", "Category"), selection: $category) {
                        Text(tr("全部場館", "All venues")).tag("")
                        Divider()
                        ForEach(VenueCategory.allCases) { Label($0.name, systemImage: $0.icon).tag($0.rawValue) }
                    }
                    .fixedSize()
                    Picker("", selection: $sortByBusy) {
                        Text(tr("依場館", "By venue")).tag(false)
                        Text(tr("人少優先", "Least busy first")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    let now = campus.venues.reduce(0) { $0 + $1.entry_count_now }
                    Text(tr("目前共 \(now) 人", "\(now) people now")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(tr("體育場館使用人數", "Sports Venues"))
            .sourceFooter(.peo, .nthumods)
            .polling(every: 30) { await campus.refreshVenues() }
        }
    }
}

struct VenueCard: View {
    @EnvironmentObject private var model: AppModel
    let venue: VenueOccupancy

    var body: some View {
        let r = venue.busyRatio
        let hex = r > 0.8 ? "#E53935" : r > 0.5 ? "#FB8C00" : "#43A047"
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: venue.icon).font(.title2).foregroundStyle(model.theme.accent)
                Text(venue.name(model.language)).font(.headline)
                Spacer()
                Text(r > 0.8 ? tr("擁擠", "Busy") : r > 0.5 ? tr("普通", "Moderate") : tr("寬鬆", "Quiet"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(model.theme.color(hex).opacity(0.15), in: Capsule())
                    .foregroundStyle(model.theme.color(hex))
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(venue.entry_count_now)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(tr("人", "inside")).foregroundStyle(.secondary)
                Spacer()
                Text(tr("約 \(venue.capacity) 人上限", "~\(venue.capacity) cap.")).font(.caption).foregroundStyle(.secondary)
            }
            LevelBar(ratio: r, colorHex: hex, theme: model.theme)
            Text(tr("今日累計 \(venue.entry_count_today) 人次", "\(venue.entry_count_today) visits today")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Laundry

struct LaundryScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var laundry: LaundryLiveClient
    @AppStorage("laundry.myArea") private var myArea = ""
    @AppStorage("laundry.dorm") private var dormFilter = ""

    private var areas: [LaundryCatalog.Area] {
        let list = LaundryCatalog.shared.areas.filter { dormFilter.isEmpty || $0.dorm == dormFilter }
        // My dorm first.
        return list.filter { $0.slug == myArea } + list.filter { $0.slug != myArea }
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 10)) { ctx in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(areas) { area in
                            LaundryAreaCard(area: area, laundry: laundry, now: ctx.date, isMine: area.slug == myArea,
                                            tileRows: LaundryAreaCard.maxTileRows) {
                                myArea = area.slug == myArea ? "" : area.slug
                            }
                        }
                    }
                    .padding()
                    Text(tr("資料來源：WipePay 洗衣機即時狀態", "Source: WipePay live machine status"))
                        .font(.caption2).foregroundStyle(.secondary).padding(.bottom)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    Picker(tr("宿舍", "Dorm"), selection: $dormFilter) {
                        Text(tr("全部宿舍", "All dorms")).tag("")
                        Divider()
                        ForEach(LaundryCatalog.shared.dorms, id: \.zh) { d in Text(model.language == .en ? d.en : d.zh).tag(d.zh) }
                    }
                    .frame(width: 200)
                    ConnectionBadge(connected: laundry.connected)
                    Spacer()
                    let free = laundry.statuses.values.filter { $0.state == .available }.count
                    Text(tr("全校可用 \(free) 台", "\(free) machines free")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(tr("宿舍洗衣機", "Dorm Laundry"))
            .sourceFooter(.wipepay)
            .onAppear { laundry.start() }
        }
    }
}

/// One laundry room: free counts plus a tile per machine.
struct LaundryAreaCard: View {
    @EnvironmentObject private var model: AppModel
    let area: LaundryCatalog.Area
    @ObservedObject var laundry: LaundryLiveClient
    let now: Date
    let isMine: Bool
    /// Rows of tiles every card reserves, so all cards are the same size.
    let tileRows: Int
    var toggleMine: () -> Void

    static let perRow = 5
    static let tileSize = CGSize(width: 52, height: 40)
    static let gap: CGFloat = 6

    static func rows(_ count: Int) -> Int { (count + perRow - 1) / perRow }

    static let maxTileRows: Int = LaundryCatalog.shared.areas.map { a in
        rows(a.machines.filter(\.isWasher).count) + rows(a.machines.filter { !$0.isWasher }.count)
    }.max() ?? 2

    private var tilesHeight: CGFloat {
        CGFloat(tileRows) * Self.tileSize.height + CGFloat(max(tileRows - 1, 0)) * Self.gap + 10
    }

    var body: some View {
        let washers = area.machines.filter(\.isWasher).sorted { $0.number < $1.number }
        let dryers = area.machines.filter { !$0.isWasher }.sorted { $0.number < $1.number }
        let free = { (list: [LaundryCatalog.Machine]) in list.filter { laundry.statuses[$0.mac]?.state == .available }.count }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: isMine ? "house.fill" : "building").foregroundStyle(model.theme.accent)
                Text(area.name(model.language)).font(.headline)
                Spacer()
                Button(action: toggleMine) {
                    Image(systemName: isMine ? "star.fill" : "star")
                }
                .buttonStyle(.borderless)
                .help(isMine ? tr("我的宿舍（點擊取消）", "My dorm (click to unset)") : tr("設為我的宿舍", "Set as my dorm"))
            }
            HStack(spacing: 16) {
                Label(tr("洗衣 \(free(washers))/\(washers.count)", "Wash \(free(washers))/\(washers.count)"), systemImage: "washer")
                Label(tr("烘衣 \(free(dryers))/\(dryers.count)", "Dry \(free(dryers))/\(dryers.count)"), systemImage: "dryer")
            }
            .font(.callout.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                machineRow(washers)
                if !dryers.isEmpty { machineRow(dryers) }
            }
            .frame(height: tilesHeight, alignment: .top)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isMine ? model.theme.accent.opacity(0.6) : .clear, lineWidth: 1.5))
    }

    private func machineRow(_ machines: [LaundryCatalog.Machine]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.tileSize.width), spacing: Self.gap), count: Self.perRow),
                  alignment: .leading, spacing: Self.gap) {
            ForEach(machines) { m in
                let s = laundry.statuses[m.mac]
                let state = s?.state ?? .unknown
                let left = s?.remainingSeconds(now: now)
                VStack(spacing: 1) {
                    HStack(spacing: 2) {
                        Image(systemName: m.isWasher ? "washer" : "dryer").font(.caption2)
                        Text("\(m.number)").font(.caption.weight(.bold)).monospacedDigit()
                    }
                    Text(left.map { tr("\($0 / 60 + ($0 % 60 > 0 ? 1 : 0))分", "\($0 / 60 + ($0 % 60 > 0 ? 1 : 0))m") } ?? (s == nil ? "…" : state.label))
                        .font(.system(size: 9, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: Self.tileSize.width - 6)
                }
                .frame(width: Self.tileSize.width, height: Self.tileSize.height)
                .foregroundStyle(model.theme.color(state.colorHex))
                .background(model.theme.color(state.colorHex).opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                .help("#\(m.number) \(state.label)")
            }
        }
    }
}

// MARK: - Announcements

struct AnnouncementsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @State private var query = ""
    @State private var showSources = false
    @AppStorage("announcements.scope") private var scope = Scope.all
    /// A whole college ("工學院") or one unit ("工學院工業工程與工程管理學系").
    @AppStorage("announcements.myDept") private var myDept = ""

    enum Scope: String { case all, offices, departments, mine }

    private var lang: String { model.language == .zh ? "zh-tw" : "en" }

    private var allSources: [AnnouncementSource] { (campus.announcements?.sources ?? []).filter { $0.language == lang } }

    /// Sources in the selected scope.
    private var sources: [AnnouncementSource] {
        switch scope {
        case .all: return allSources
        case .offices: return allSources.filter { !$0.isAcademic }
        case .departments: return allSources.filter(\.isAcademic)
        case .mine: return myDept.isEmpty ? [] : allSources.filter { $0.department == myDept || $0.department.hasPrefix(myDept) }
        }
    }

    /// Academic units grouped by college, for the "my department" picker.
    private var departmentTree: [(college: String, units: [String])] {
        let depts = Set((campus.announcements?.sources ?? []).filter(\.isAcademic).map(\.department))
        let grouped = Dictionary(grouping: depts, by: { AnnouncementSource.split($0).college })
        return grouped.map { ($0.key, $0.value.sorted()) }.sorted { $0.college < $1.college }
    }

    private var articles: [AnnouncementArticle] {
        // "Followed sources" only applies to the 全部 view; the other scopes are filters of their own.
        let followed = scope == .all ? campus.followedSources : []
        let ids = Set(sources.map(\.id))
        return (campus.announcements?.articles ?? [])
            .filter { a in a.sourceIds.contains { ids.contains($0) && (followed.isEmpty || followed.contains($0)) } }
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(articles.prefix(200)) { a in
                    if let url = a.url {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(a.title).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                HStack {
                                    Text(a.day.formattedDay(language: model.language))
                                    Text(sources.filter { a.sourceIds.contains($0.id) }.map(\.department).joined(separator: "、"))
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .overlay {
                if campus.announcements == nil {
                    ContentUnavailableView(tr("載入中…", "Loading…"), systemImage: "megaphone", description: Text(campus.errors["announcements"] ?? ""))
                } else if scope == .mine && myDept.isEmpty {
                    ContentUnavailableView(tr("選擇你的系所", "Choose your department"), systemImage: "graduationcap",
                                           description: Text(tr("用上方「我的系所」選單選擇系所或學院，之後就只會看到它的公告。", "Pick your department or college above to see only its announcements.")))
                } else if articles.isEmpty {
                    ContentUnavailableView(tr("沒有公告", "No announcements"), systemImage: "megaphone")
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                WrappingFilterBar {
                    FixedSegmented(selection: $scope, options: [(Scope.all, tr("全部", "All")), (.offices, tr("校務單位", "Offices")),
                                                                (.departments, tr("系所", "Departments")), (.mine, tr("我的系所", "My department"))],
                                   segmentWidth: 84)
                    if scope == .mine || scope == .departments {
                        Picker(tr("我的系所", "My department"), selection: $myDept) {
                            Text(tr("請選擇", "Choose…")).tag("")
                            ForEach(departmentTree, id: \.college) { group in
                                Section(group.college) {
                                    if AnnouncementSource.colleges.contains(group.college) {
                                        Text(tr("\(group.college)（全院）", "\(group.college) (whole college)")).tag(group.college)
                                    }
                                    ForEach(group.units, id: \.self) { d in
                                        Text(AnnouncementSource.split(d).unit).tag(d)
                                    }
                                }
                            }
                        }
                        .frame(width: 280)
                        .onChange(of: myDept) { _, v in if !v.isEmpty { scope = .mine } }
                    }
                    Text(tr("\(articles.count) 則", "\(articles.count) items")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: tr("搜尋公告", "Search announcements"))
            .navigationTitle(tr("校園公告", "Announcements"))
            .sourceFooter(.nthusa, .nthumods)
            .toolbar {
                ToolbarItem {
                    ToolbarIconButton(title: campus.followedSources.isEmpty ? tr("全部來源", "All sources") : tr("已追蹤 \(campus.followedSources.count) 個來源", "\(campus.followedSources.count) sources"),
                                      systemImage: campus.followedSources.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") { showSources = true }
                }
            }
            .sheet(isPresented: $showSources) { sourcePicker }
            .polling(every: 600) { await campus.refreshAnnouncements() }
        }
    }

    private var sourcePicker: some View {
        NavigationStack {
            List {
                Button(tr("追蹤全部", "Follow all")) { campus.followedSources = [] }
                ForEach(Dictionary(grouping: sources, by: \.department).sorted { $0.key < $1.key }, id: \.key) { dept, list in
                    Section(dept) {
                        ForEach(list) { s in
                            Toggle(s.title, isOn: Binding(
                                get: { campus.followedSources.contains(s.id) },
                                set: { on in
                                    var f = campus.followedSources
                                    if on { f.insert(s.id) } else { f.remove(s.id) }
                                    campus.followedSources = f
                                }))
                        }
                    }
                }
            }
            .navigationTitle(tr("公告來源", "Sources"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { showSources = false } } }
        }
        .frame(minWidth: 420, minHeight: 520)
    }
}

// MARK: - Dining

/// 餐廳及服務: one card per building, shops inside with live open/closed status.
struct DiningScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @State private var openOnly = false
    @State private var query = ""
    @AppStorage("dining.building") private var building = ""

    private func shops(in area: DiningArea, now: Date) -> [DiningShop] {
        area.restaurants.filter { s in
            (!openOnly || s.openStatus(now).isOpen)
                && (query.isEmpty || s.name.localizedCaseInsensitiveContains(query) || (s.note ?? "").localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(campus.dining.filter { building.isEmpty || $0.building == building }) { area in
                            let list = shops(in: area, now: ctx.date)
                            if !list.isEmpty { BuildingCard(area: area, shops: list, now: ctx.date) }
                        }
                    }
                    .padding()
                }
            }
            .overlay { if campus.dining.isEmpty { ContentUnavailableView(tr("載入中…", "Loading…"), systemImage: "fork.knife", description: Text(campus.errors["dining"] ?? "")) } }
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    Picker(tr("建築", "Building"), selection: $building) {
                        Text(tr("全部建築", "All buildings")).tag("")
                        Divider()
                        ForEach(campus.dining) { Text($0.building).tag($0.building) }
                    }
                    .frame(width: 260)
                    Toggle(tr("只看營業中", "Open now"), isOn: $openOnly).toggleStyle(.checkbox)
                    Spacer()
                    let all = campus.dining.flatMap(\.restaurants)
                    Text(tr("營業中 \(all.filter { $0.openStatus().isOpen }.count) / \(all.count)", "\(all.filter { $0.openStatus().isOpen }.count) of \(all.count) open"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: tr("搜尋店家", "Search shops"))
            .navigationTitle(tr("餐廳及服務", "Dining & Shops"))
            .sourceFooter(.nthusa, .nthumods)
            .polling(every: 300) { await campus.refreshDining() }
        }
    }
}

struct BuildingCard: View {
    @EnvironmentObject private var model: AppModel
    let area: DiningArea
    let shops: [DiningShop]
    let now: Date

    var body: some View {
        let open = area.restaurants.filter { $0.openStatus(now).isOpen }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "building.2").foregroundStyle(model.theme.accent)
                Text(area.building).font(.headline)
                Spacer()
                Text(tr("\(open)/\(area.restaurants.count) 營業中", "\(open)/\(area.restaurants.count) open"))
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((open > 0 ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                    .foregroundStyle(open > 0 ? .green : .secondary)
            }
            Divider()
            ForEach(shops) { shop in
                let st = shop.openStatus(now)
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(st.isOpen ? (st.kind == .closingSoon ? Color.orange : Color.green) : Color.secondary.opacity(0.4))
                        .frame(width: 8, height: 8).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shop.name).font(.callout.weight(.medium))
                        Text(shop.todaySchedule(now).isEmpty ? tr("今日休息", "Closed today") : shop.todaySchedule(now))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        if let note = shop.note, !note.isEmpty { Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(st.label).font(.caption.weight(.semibold))
                            .foregroundStyle(st.isOpen ? (st.kind == .closingSoon ? .orange : .green) : .secondary)
                        if let d = st.detail { Text(d).font(.caption2).foregroundStyle(.secondary) }
                        if let phone = shop.phone, !phone.isEmpty, let url = URL(string: "tel:" + phone.filter { $0.isNumber }) {
                            Link(destination: url) { Image(systemName: "phone") }.font(.caption).help(phone)
                        }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Small "live / connecting" pill for the laundry header.
struct ConnectionBadge: View {
    let connected: Bool
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(connected ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(connected ? tr("即時連線", "Live") : tr("連線中…", "Connecting…"))
                .font(.caption.weight(.medium))
                .fixedSize()
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((connected ? Color.green : Color.orange).opacity(0.12), in: Capsule())
        .foregroundStyle(connected ? Color.green : Color.orange)
    }
}
