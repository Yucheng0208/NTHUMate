import Foundation

// MARK: - Library seats (https://libsms.lib.nthu.edu.tw/RWDAPI_New/GetDevUseStatus.aspx)

struct LibraryZone: Codable, Hashable, Identifiable {
    let spacetype: Int
    let spacetypename: String
    let zoneid: String
    let zonename: String
    let count: Int
    var id: String { zoneid }

    enum Branch: String, CaseIterable, Identifiable {
        case main, moonlight, hss, ctm
        var id: String { rawValue }
        var name: String {
            switch self {
            case .main: return tr("總圖", "Main Library")
            case .moonlight: return tr("夜讀區", "Moonlight Area")
            case .hss: return tr("人社分館", "HSS Library")
            case .ctm: return tr("科管院分館", "CTM Library")
            }
        }
        /// (weekday, saturday, sunday) opening hours in minutes; nil = closed; (0, 1440) = 24h.
        var hours: [(Int, Int)?] {
            switch self {
            case .moonlight: return [(0, 1440), (0, 1440), (0, 1440)]
            case .main: return [(480, 1320), (540, 1020), (540, 1020)]
            case .hss, .ctm: return [(510, 1290), (540, 1020), nil]
            }
        }
        func openStatus(at now: Date = .now) -> (open: Bool, text: String) {
            let wd = now.campusWeekdayIndex
            guard let h = hours[wd == 5 ? 1 : wd == 6 ? 2 : 0] else { return (false, tr("今日休館", "Closed today")) }
            if h == (0, 1440) { return (true, tr("24 小時開放", "Open 24 h")) }
            let m = now.campusMinutesOfDay
            if m >= h.0 && m < h.1 { return (true, tr("開放至 \(clockString(fromMinutes: h.1))", "Open until \(clockString(fromMinutes: h.1))")) }
            return (false, m < h.0 ? tr("\(clockString(fromMinutes: h.0)) 開館", "Opens \(clockString(fromMinutes: h.0))") : tr("已閉館", "Closed"))
        }
    }

    enum Category: String, CaseIterable {
        case moonlight, discussion, carrel, workstation, av, group
        var name: String {
            switch self {
            case .moonlight: return tr("夜讀區", "Night reading")
            case .discussion: return tr("討論室", "Discussion rooms")
            case .carrel: return tr("研究小間", "Study carrels")
            case .workstation: return tr("資訊島", "Workstations")
            case .av: return tr("聆賞席", "AV seats")
            case .group: return tr("團體室", "Group rooms")
            }
        }
        var icon: String {
            switch self {
            case .moonlight: return "moon.stars"
            case .discussion: return "person.3"
            case .carrel: return "door.left.hand.closed"
            case .workstation: return "desktopcomputer"
            case .av: return "headphones"
            case .group: return "rectangle.3.group"
            }
        }
    }

    /// Ported from apps/web/src/lib/library.ts.
    var branch: Branch {
        if spacetype == 8 || zonename.contains("夜讀區") { return .moonlight }
        if zonename.hasPrefix("人社") { return .hss }
        if zonename.hasPrefix("科管院") { return .ctm }
        return .main
    }

    var category: Category {
        switch spacetype {
        case 8: return .moonlight
        case 2, 4: return .discussion
        case 1, 7, 14: return .carrel
        case 9, 10: return .workstation
        case 3: return .av
        case 5, 6: return .group
        default: return .discussion
        }
    }

    private static let capacities: [String: Int] = [
        "4F-夜讀區A": 45, "4F-夜讀區B": 35, "4F-夜讀區C": 55, "4F-夜讀區D": 50, "4F-夜讀區E": 65,
        "3F-單人聆賞席": 50, "3F-雙人聆賞席": 20, "3F-多人聆賞席": 10, "1F-資訊島": 40, "2F-資訊島": 30,
        "3F-資訊島": 25, "4F-資訊島": 20, "5F-資訊島": 20, "6F-資訊島": 20, "2F-學習教室": 40,
        "人社1F-資訊島": 20, "人社2F-資訊島": 25,
    ]

    var capacity: Int? {
        if let c = Self.capacities[zonename] { return c }
        switch spacetype {
        case 1, 7, 14: return 15
        case 2, 4: return 8
        case 5, 6: return 5
        default: return nil
        }
    }

    /// Rooms are counted per room, seats per seat.
    var isRooms: Bool { [1, 2, 4, 5, 6, 7, 14].contains(spacetype) }

    func name(_ l: ResolvedLanguage = currentLanguage) -> String {
        guard l == .en else { return zonename }
        return zonename
            .replacingOccurrences(of: "人社", with: "HSS ").replacingOccurrences(of: "科管院", with: "CTM ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "研究小間", with: "Study Carrels").replacingOccurrences(of: "討論室", with: "Discussion Rooms")
            .replacingOccurrences(of: "夜讀區", with: "Night Reading ").replacingOccurrences(of: "資訊島", with: "Workstations")
            .replacingOccurrences(of: "單人聆賞席", with: "Single AV Seats").replacingOccurrences(of: "雙人聆賞席", with: "Double AV Seats")
            .replacingOccurrences(of: "多人聆賞席", with: "Group AV Seats").replacingOccurrences(of: "學習教室", with: "Learning Room")
            .replacingOccurrences(of: "享時小間", with: "Pods").replacingOccurrences(of: "簡報室", with: "Presentation Room")
            .replacingOccurrences(of: "團體室", with: "Group Room")
    }
}

private struct LibraryResponse: Decodable { let rescode: Int; let resmsg: String; let rows: [LibraryZone]? }

// MARK: - Sports venues (GET /venue/occupancy)

struct VenueOccupancy: Codable, Hashable, Identifiable {
    let project_id: String
    let project_name: String
    let entry_count_now: Int
    let entry_count_today: Int
    var id: String { project_id }

    /// "羽球館閘門" → "羽球館".
    func name(_ l: ResolvedLanguage = currentLanguage) -> String {
        let zh = project_name.replacingOccurrences(of: "閘門", with: "").trimmingCharacters(in: .whitespaces)
        guard l == .en else { return zh }
        let map = ["羽球館": "Badminton Hall", "網球場": "Tennis Courts", "桌球館": "Table Tennis Hall", "游泳池": "Swimming Pool",
                   "重訓室": "Weight Room", "健身房": "Fitness Center", "體育館": "Gymnasium", "健身中心": "Fitness Center"]
        return map.first { zh.contains($0.key) }?.value ?? zh
    }

    /// Same keyword table as sports-venues/page.tsx.
    var capacity: Int {
        let n = project_name
        if n.contains("游泳池") { return 120 }
        if n.contains("羽球") { return 80 }
        if n.contains("桌球") { return 60 }
        if n.contains("重訓") { return 100 }
        if n.contains("健身") { return 50 }
        if n.contains("網球") { return 40 }
        return 100
    }

    var busyRatio: Double { min(1, Double(entry_count_now) / Double(max(capacity, 1))) }

    var icon: String {
        let n = project_name
        if n.contains("游泳") { return "figure.pool.swim" }
        if n.contains("羽球") { return "figure.badminton" }
        if n.contains("桌球") { return "figure.table.tennis" }
        if n.contains("網球") { return "figure.tennis" }
        if n.contains("重訓") || n.contains("健身") { return "dumbbell" }
        return "figure.run"
    }
}

// MARK: - Weather (GET /weather, CWA 新竹市東區)

struct WeatherDay: Codable, Hashable, Identifiable {
    struct Data: Codable, Hashable {
        let MinT: String?
        let MaxT: String?
        let PoP12h: String?
        let Wx: String?
        let WeatherDescription: String?
    }
    let date: String
    let weatherData: Data
    /// WMO weather code when the forecast comes from Open-Meteo instead of CWA.
    var wmoCode: Int? = nil
    var id: String { date }

    var day: Date { SchoolEvent.day(date) ?? .now }
    var minT: Int? { weatherData.MinT.flatMap { Int($0) } }
    var maxT: Int? { weatherData.MaxT.flatMap { Int($0) } }
    var rainChance: Int? { weatherData.PoP12h.flatMap { Int($0) } }

    /// CWA Wx code → SF Symbol (same buckets as components/Today/WeatherIcon.tsx).
    var symbol: String {
        if let w = wmoCode {
            switch w {
            case 0: return "sun.max.fill"
            case 1, 2: return "cloud.sun.fill"
            case 3: return "cloud.fill"
            case 45, 48: return "cloud.fog.fill"
            case 51...67, 80...82: return "cloud.rain.fill"
            case 71...77, 85, 86: return "cloud.snow.fill"
            case 95...99: return "cloud.bolt.rain.fill"
            default: return "cloud.fill"
            }
        }
        guard let code = weatherData.Wx.flatMap({ Int($0) }) else { return "cloud" }
        switch code {
        case 1: return "sun.max.fill"
        case 2, 3: return "cloud.sun.fill"
        case 4...7: return "cloud.fill"
        case 8...14, 19, 20, 29...32, 38, 39: return "cloud.rain.fill"
        case 15...18, 21, 22, 33...36, 41: return "cloud.bolt.rain.fill"
        case 23, 37, 42: return "cloud.snow.fill"
        case 24...28: return "cloud.fog.fill"
        default: return "cloud.fill"
        }
    }

    /// Short description (text before the first 。).
    var summary: String {
        if let w = wmoCode { return Self.wmoText(w) }
        return (weatherData.WeatherDescription ?? "").split(separator: "。").first.map(String.init) ?? ""
    }

    static func wmoText(_ w: Int) -> String {
        switch w {
        case 0: return tr("晴天", "Clear")
        case 1: return tr("大致晴朗", "Mostly clear")
        case 2: return tr("多雲時晴", "Partly cloudy")
        case 3: return tr("陰天", "Overcast")
        case 45, 48: return tr("有霧", "Fog")
        case 51...57: return tr("毛毛雨", "Drizzle")
        case 61...67: return tr("下雨", "Rain")
        case 71...77: return tr("下雪", "Snow")
        case 80...82: return tr("陣雨", "Showers")
        case 85, 86: return tr("陣雪", "Snow showers")
        case 95...99: return tr("雷雨", "Thunderstorms")
        default: return ""
        }
    }
}

// MARK: - Announcements (GET /announcements)

struct AnnouncementSource: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let link: String
    let language: String
    let department: String
}

extension AnnouncementSource {
    static let colleges = ["電機資訊學院", "生命科學暨醫學院", "人文社會學院", "竹師教育學院", "科技管理學院", "半導體研究學院",
                           "原子科學院", "藝術學院", "清華學院", "工學院", "理學院"]

    /// 系所／學院 (academic unit) as opposed to a school office (處、室、中心).
    var isAcademic: Bool { Self.isAcademic(department) }

    static func isAcademic(_ dept: String) -> Bool {
        let academicMarks = ["學系", "研究所", "學位學程", "學士班", "專班", "博士班", "碩士", "學院"]
        let officeMarks = ["處", "室", "會", "公佈欄", "總中心"]
        if colleges.contains(where: { dept.hasPrefix($0) }) || dept.hasPrefix("合校停招系所") { return true }
        if officeMarks.contains(where: { dept.hasPrefix(String($0)) || dept.contains("教務處") || dept.contains("學務處") || dept.contains("總務處") }) {
            // Degree programmes run by the 教務處 still count as academic.
            return ["學位學程", "博士", "碩士"].contains(where: dept.contains)
        }
        return academicMarks.contains(where: dept.contains)
    }

    /// "工學院工業工程與工程管理學系" → ("工學院", "工業工程與工程管理學系").
    static func split(_ dept: String) -> (college: String, unit: String) {
        if let c = colleges.first(where: { dept.hasPrefix($0) }) {
            let rest = String(dept.dropFirst(c.count)).trimmingCharacters(in: .whitespaces)
            return (c, rest.isEmpty ? c : rest)
        }
        if dept.hasPrefix("合校停招系所聯合辦事處（教務處支援）") {
            let rest = String(dept.dropFirst("合校停招系所聯合辦事處（教務處支援）".count))
            return ("合校停招系所", rest.isEmpty ? "聯合辦事處" : rest)
        }
        if dept.hasPrefix("教務處") { return ("教務處學位學程", String(dept.dropFirst(3))) }
        return (tr("其他", "Other"), dept)
    }
}

struct AnnouncementArticle: Codable, Hashable, Identifiable {
    let title: String
    let link: String
    let date: String
    let sourceIds: [String]
    var id: String { link + date }
    var url: URL? { URL(string: link) }
    var day: Date { SchoolEvent.day(String(date.prefix(10))) ?? .distantPast }
}

struct AnnouncementsResponse: Codable {
    let sources: [AnnouncementSource]
    let articles: [AnnouncementArticle]
}

// MARK: - Dining (GET /dining)

struct DiningArea: Codable, Hashable, Identifiable {
    let building: String
    let restaurants: [DiningShop]
    var id: String { building }
}

struct DiningShop: Codable, Hashable, Identifiable {
    struct Schedule: Codable, Hashable { let weekday: String?; let saturday: String?; let sunday: String? }
    let area: String
    let image: String?
    let name: String
    let note: String?
    let phone: String?
    let schedule: Schedule
    var id: String { area + name }

    func todaySchedule(_ now: Date = .now) -> String {
        switch now.campusWeekdayIndex {
        case 5: return schedule.saturday ?? ""
        case 6: return schedule.sunday ?? ""
        default: return schedule.weekday ?? ""
        }
    }

    /// Port of shops/shop-hours.ts `checkOpen`.
    func openStatus(_ now: Date = .now) -> ShopOpenStatus { ShopOpenStatus.check(todaySchedule(now), weekdayIndex: now.campusWeekdayIndex, now: now) }
}

struct ShopOpenStatus: Hashable {
    enum Kind { case open, closingSoon, opensSoon, closed, noInfo }
    let kind: Kind
    let detail: String?

    var isOpen: Bool { kind == .open || kind == .closingSoon }
    var label: String {
        switch kind {
        case .open: return tr("營業中", "Open")
        case .closingSoon: return tr("即將休息", "Closing soon")
        case .opensSoon: return tr("即將開始", "Opening soon")
        case .closed: return tr("休息中", "Closed")
        case .noInfo: return tr("無資訊", "No info")
        }
    }

    private static func range(_ slot: String, now: Date) -> ShopOpenStatus? {
        let parts = slot.trimmingCharacters(in: .whitespaces).split(separator: "-").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let s = minutes(fromClock: parts[0]) else { return nil }
        var e = minutes(fromClock: parts[1]) ?? (parts[1] == "24:00" ? 1440 : nil) ?? -1
        if parts[1].hasPrefix("24") { e = 1440 }
        guard e >= 0 else { return nil }
        let m = now.campusMinutesOfDay
        if m < s && s - m < 60 { return .init(kind: .opensSoon, detail: tr("\(parts[0]) 開始營業", "Opens \(parts[0])")) }
        if m >= s && m < e {
            return e - m < 60 ? .init(kind: .closingSoon, detail: tr("\(parts[1]) 後休息", "Closes \(parts[1])"))
                              : .init(kind: .open, detail: tr("\(parts[1]) 後休息", "Closes \(parts[1])"))
        }
        if m >= e { return .init(kind: .closed, detail: nil) }
        return .init(kind: .opensSoon, detail: tr("\(parts[0]) 開始營業", "Opens \(parts[0])"))
    }

    static func check(_ raw: String, weekdayIndex: Int, now: Date) -> ShopOpenStatus {
        var schedule = raw.trimmingCharacters(in: .whitespaces)
        if schedule == "24小時" { return .init(kind: .open, detail: tr("24 小時營業", "Open 24 h")) }
        if schedule.isEmpty { return .init(kind: .closed, detail: tr("今日休息", "Closed today")) }
        if schedule.contains("、") {
            // "週一至週五:11:00-20:00、週六:11:00-14:00"
            let pattern: String
            switch weekdayIndex {
            case 5: pattern = #"[週周]六:?(\d{1,2}:\d{2}-\d{1,2}:\d{2})"#
            case 6: pattern = #"[週周]日:?(\d{1,2}:\d{2}-\d{1,2}:\d{2})"#
            default:
                schedule = schedule.replacingOccurrences(of: #"([週周]一[~至][週周]五:?\d{1,2}:\d{2}):(\d{1,2}:\d{2})"#,
                                                         with: "$1-$2", options: .regularExpression)
                pattern = #"[週周]一[~至][週周]五:?(\d{1,2}:\d{2}-\d{1,2}:\d{2})"#
            }
            if let re = try? NSRegularExpression(pattern: pattern),
               let m = re.firstMatch(in: schedule, range: NSRange(schedule.startIndex..., in: schedule)),
               let r = Range(m.range(at: 1), in: schedule) {
                return range(String(schedule[r]), now: now) ?? .init(kind: .noInfo, detail: nil)
            }
            return .init(kind: .noInfo, detail: nil)
        }
        if schedule.contains(",") || schedule.contains("，") {
            for slot in schedule.split(whereSeparator: { $0 == "," || $0 == "，" }) {
                if let s = range(String(slot), now: now), s.kind != .closed { return s }
            }
            return .init(kind: .closed, detail: nil)
        }
        if schedule.contains("-") { return range(schedule, now: now) ?? .init(kind: .noInfo, detail: nil) }
        return .init(kind: .noInfo, detail: nil)
    }
}

// MARK: - Directory (GET /directory)

struct DirectoryUnit: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let parentName: String?
    let url: String?
    let phone: String?
    let `extension`: String?
    let email: String?
    let website: String?

    var extensions: [String] {
        (`extension` ?? "").split(whereSeparator: { "、,/ ".contains($0) }).map(String.init).filter { !$0.isEmpty }
    }

    /// tel:035162001;ext=62001
    func telURL(ext: String? = nil) -> URL? {
        guard let phone, !phone.isEmpty else { return nil }
        let digits = phone.filter { !" -".contains($0) }
        return URL(string: "tel:\(digits)" + (ext.map { ";ext=\($0)" } ?? ""))
    }
}

private struct DirectoryResponse: Decodable { let data: [DirectoryUnit]; let error: Bool? }

// MARK: - Client

extension APIClient {
    func fetchLibraryZones() async throws -> [LibraryZone] {
        let url = URL(string: "https://libsms.lib.nthu.edu.tw/RWDAPI_New/GetDevUseStatus.aspx")!
        let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 12))
        let r = try JSONDecoder().decode(LibraryResponse.self, from: data)
        guard r.rescode == 1, let rows = r.rows else { throw APIError.invalidResponse }
        return rows
    }

    func fetchVenueOccupancy() async throws -> [VenueOccupancy] { try await getJSON("venue/occupancy") }
    func fetchWeather() async throws -> [WeatherDay] { try await getJSON("weather") }
    func fetchAnnouncements() async throws -> AnnouncementsResponse { try await getJSON("announcements", timeout: 25) }
    func fetchDining() async throws -> [DiningArea] { try await getJSON("dining") }
    func fetchDirectory() async throws -> [DirectoryUnit] {
        let r: DirectoryResponse = try await getJSON("directory", timeout: 25)
        if r.error == true && r.data.isEmpty { throw APIError.invalidResponse }
        return r.data
    }
}
