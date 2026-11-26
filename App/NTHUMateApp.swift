import SwiftUI

@main
struct NTHUMateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var campus = CampusModel()

    var body: some Scene {
        WindowGroup("NTHUMate", id: "main") {
            LaunchGate { RootView() }
                .environmentObject(model)
                .environmentObject(campus)
                .themed(model.settings)
                .task { await model.bootstrapOnce() }
                .frame(minWidth: 820, minHeight: 560)
                // Widget / URL taps reuse the open window instead of spawning a new one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(replacing: .help) {
                Link(tr("NTHUMate GitHub 專案", "NTHUMate on GitHub"), destination: AppConstants.repoURL)
                Link(tr("回報問題或建議", "Report an issue"), destination: AppConstants.issuesURL)
                Link(tr("下載最新版本", "Latest releases"), destination: AppConstants.releasesURL)
            }
            CommandGroup(after: .newItem) {
                Button(tr("重新整理", "Refresh")) { Task { await model.bootstrap() } }
                    .keyboardShortcut("r")
            }
        }

        // 螢幕上方選單列小工具：目前／下一堂課、下一班公車、近期行事曆。
        MenuBarExtra {
            MenuBarContentView()
                .environmentObject(model)
                .environmentObject(campus)
                .themed(model.settings)
        } label: {
            MenuBarLabel()
                .environmentObject(model)
                // Loads data even when the app starts in the menu bar without a window.
                .task { await model.bootstrapOnce() }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsScreen()
                .environmentObject(model)
                .environmentObject(campus)
                .themed(model.settings)
                .frame(width: 560, height: 640)
        }
    }
}

extension View {
    /// Applies appearance, accent colour, language and 黑白模式 from settings.
    func themed(_ settings: AppSettings) -> some View {
        let theme = Theme(settings: settings)
        return self
            .preferredColorScheme(settings.appearance.colorScheme)
            .tint(theme.accent)
            .environment(\.locale, settings.language.resolved.locale)
            // Rebuild the tree when language changes so every `tr()` call is re-evaluated.
            .id(settings.language.resolved.rawValue)
    }
}

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case timetable, bus, transit, youbike, schedule
    case campus, library, sports, laundry, announcements, dining, nearbyFood
    case courseSearch, courseChanges, insights, modules, venues, community
    case grades, planner
    case map, directory
    case periods, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .timetable: return tr("課表", "Timetable")
        case .bus: return tr("校園公車", "Campus Shuttle")
        case .transit: return tr("校門口公車", "Gate Buses")
        case .youbike: return "YouBike"
        case .schedule: return tr("行事曆", "Schedule")
        case .campus: return tr("校園總覽", "Campus Overview")
        case .library: return tr("圖書館座位", "Library Seats")
        case .sports: return tr("體育場館", "Sports Venues")
        case .laundry: return tr("宿舍洗衣機", "Dorm Laundry")
        case .announcements: return tr("校園公告", "Announcements")
        case .dining: return tr("餐廳及服務", "Dining & Shops")
        case .nearbyFood: return tr("周邊美食", "Food Nearby")
        case .directory: return tr("校園通訊錄", "Directory")
        case .map: return tr("校園地圖", "Campus Map")
        case .grades: return tr("成績與 GPA", "Grades & GPA")
        case .planner: return tr("畢業規劃", "Graduation Planner")
        case .courseSearch: return tr("課程查詢", "Course Search")
        case .courseChanges: return tr("課程變更", "Course Changes")
        case .insights: return tr("課程洞察", "Course Insights")
        case .modules: return tr("課程模組", "Course Modules")
        case .venues: return tr("教室課表", "Room Timetables")
        case .community: return tr("社群課表", "Community")
        case .periods: return tr("節次時間表", "Period Times")
        case .settings: return tr("外觀與設定", "Appearance & Settings")
        }
    }

    var icon: String {
        switch self {
        case .timetable: return "calendar.day.timeline.left"
        case .bus: return "bus.fill"
        case .transit: return "bus.doubledecker"
        case .youbike: return "bicycle"
        case .schedule: return "calendar"
        case .campus: return "square.grid.2x2"
        case .library: return "books.vertical"
        case .sports: return "figure.run"
        case .laundry: return "washer"
        case .announcements: return "megaphone"
        case .dining: return "fork.knife"
        case .nearbyFood: return "takeoutbag.and.cup.and.straw"
        case .directory: return "phone"
        case .map: return "map"
        case .grades: return "graduationcap"
        case .planner: return "checklist"
        case .courseSearch: return "magnifyingglass"
        case .courseChanges: return "exclamationmark.arrow.triangle.2.circlepath"
        case .insights: return "chart.bar.xaxis"
        case .modules: return "square.stack.3d.up"
        case .venues: return "door.left.hand.open"
        case .community: return "person.3"
        case .periods: return "clock"
        case .settings: return "paintpalette"
        }
    }

    static let groups: [(title: String?, items: [SidebarItem])] = [
        (nil, [.timetable, .schedule]),
        ("課程工具", [.courseSearch, .courseChanges, .insights, .modules, .venues]),
        ("學業規劃", [.grades, .planner]),
        ("交通", [.bus, .transit, .youbike]),
        ("校園即時資訊", [.campus, .library, .sports, .laundry, .announcements, .dining, .nearbyFood]),
        ("地圖與通訊錄", [.map, .directory]),
        ("自訂", [.periods, .settings]),
    ]

    static func groupTitle(_ zh: String) -> String {
        switch zh {
        case "課程工具": return tr("課程工具", "Course Tools")
        case "學業規劃": return tr("學業規劃", "Planning")
        case "交通": return tr("交通", "Transport")
        case "校園即時資訊": return tr("校園即時資訊", "Campus Live")
        case "地圖與通訊錄": return tr("地圖與通訊錄", "Map & Directory")
        case "自訂": return tr("自訂", "Customize")
        default: return zh
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @State private var selection: SidebarItem? = .timetable

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(Array(SidebarItem.groups.enumerated()), id: \.offset) { _, group in
                    if let title = group.title {
                        Section(SidebarItem.groupTitle(title)) { rows(group.items) }
                    } else {
                        Section { rows(group.items) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            switch selection ?? .timetable {
            case .timetable: TimetableScreen()
            case .bus: BusScreen()
            case .transit: TransitScreen()
            case .youbike: BikeScreen()
            case .schedule: ScheduleScreen()
            case .campus: CampusOverviewScreen(campus: campus)
            case .library: LibraryScreen()
            case .sports: SportsVenuesScreen()
            case .laundry: LaundryScreen(laundry: campus.laundry)
            case .announcements: AnnouncementsScreen()
            case .dining: DiningScreen()
            case .nearbyFood: NearbyFoodScreen()
            case .directory: DirectoryScreen()
            case .map: CampusMapScreen()
            case .grades: GradesScreen()
            case .planner: PlannerScreen()
            case .courseSearch: CourseSearchScreen()
            case .courseChanges: CourseChangesScreen()
            case .insights: CourseInsightsScreen()
            case .modules: ModulesScreen()
            case .venues: VenueCoursesScreen()
            case .community: CommunityTimetablesScreen()
            case .periods: PeriodSettingsScreen()
            case .settings: SettingsScreen()
            }
        }
        .background(model.theme.background ?? .clear)
        // Apply a requested page after any state restoration (task runs once the window is on screen).
        .task(id: model.requestedRoute) {
            guard let url = model.requestedRoute else { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
            handle(url)
            model.requestedRoute = nil
        }
        .onOpenURL { url in handle(url) }
    }

    private func handle(_ url: URL) {
        WindowOpener.pendingURL = nil
        let host = (url.host ?? "").lowercased()
        // "nthumate://" with no page just brings the window forward.
        guard !host.isEmpty else { return }
        if host == "map", let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "venue" })?.value {
            model.pendingMapVenue = v
        }
        selection = SidebarItem.allCases.first { $0.rawValue.lowercased() == host } ?? .timetable
    }

    private func rows(_ items: [SidebarItem]) -> some View {
        ForEach(items) { item in Label(item.title, systemImage: item.icon).tag(item) }
    }
}
