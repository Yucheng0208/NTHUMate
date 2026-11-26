import Foundation

/// Where a page's data comes from. Shown at the bottom of every page.
enum DataSource: String, CaseIterable, Identifiable {
    case affairsBus, academicCalendar, openCourseData, nthumods, nthusa, peo, library, wipepay, youbike, openMeteo,
         tdx, operatorTimetable, osm, eventKit, localOnly, ptt

    var id: String { rawValue }

    var name: String {
        switch self {
        case .affairsBus: return tr("清華大學總務處 校園公車時刻表", "NTHU General Affairs shuttle timetable")
        case .academicCalendar: return tr("清華大學教務處 學年行事曆（Google 公開日曆）", "NTHU academic calendar (public Google Calendar)")
        case .openCourseData: return tr("清華大學 校務資訊系統 開放課程資料", "NTHU CCXP open course data")
        case .nthumods: return "NTHUMods API (api.nthumods.com)"
        case .nthusa: return tr("清華大學學生會 API (api.nthusa.tw)", "NTHU Student Association API (api.nthusa.tw)")
        case .peo: return tr("清華大學體育室 閘門人數系統", "NTHU PE Office gate counter")
        case .library: return tr("清華大學圖書館 空間座位系統", "NTHU Library seat system")
        case .wipepay: return tr("WipePay 洗衣機即時狀態", "WipePay laundry live status")
        case .youbike: return tr("YouBike 微笑單車 官方開放資料", "YouBike official open data")
        case .openMeteo: return "Open-Meteo"
        case .tdx: return tr("交通部 TDX 運輸資料流通服務", "MOTC TDX")
        case .operatorTimetable: return tr("客運業者官網時刻表（豪泰客運）", "Operator timetable (Howtai)")
        case .osm: return "© OpenStreetMap contributors"
        case .eventKit: return tr("你的 Mac 行事曆（本機）", "Your Mac calendars (local)")
        case .localOnly: return tr("僅存在這台 Mac", "Stored on this Mac only")
        case .ptt: return tr("PTT NTHU_Course 板", "PTT NTHU_Course board")
        }
    }

    var url: URL? {
        switch self {
        case .affairsBus: return URL(string: "https://affairs.site.nthu.edu.tw/p/412-1165-20978.php?Lang=zh-tw")
        case .academicCalendar: return URL(string: "https://calendar.google.com/calendar/embed?src=nthu.acad%40gmail.com")
        case .openCourseData: return URL(string: "https://www.ccxp.nthu.edu.tw/ccxp/INQUIRE/JH/OPENDATA/open_course_data.json")
        case .nthumods: return URL(string: "https://nthumods.com")
        case .nthusa: return URL(string: "https://api.nthusa.tw")
        case .peo: return URL(string: "https://peo178.et.nthu.edu.tw")
        case .library: return URL(string: "https://libsms.lib.nthu.edu.tw")
        case .wipepay: return URL(string: "https://wipepay.com.tw")
        case .youbike: return URL(string: "https://www.youbike.com.tw")
        case .openMeteo: return URL(string: "https://open-meteo.com")
        case .tdx: return URL(string: "https://tdx.transportdata.tw")
        case .operatorTimetable: return URL(string: "https://www.howtai.com.tw/shift")
        case .osm: return URL(string: "https://www.openstreetmap.org/copyright")
        case .eventKit, .localOnly: return nil
        case .ptt: return URL(string: "https://www.ptt.cc/bbs/NTHU_Course/index.html")
        }
    }
}

/// Whether NTHUMods-hosted services may be used (settings toggle). Read from shared settings.
var nthumodsEnabled: Bool { SharedStorage.loadSettings().useNTHUModsAPI }

private func fetchData(_ url: URL, timeout: TimeInterval = 15, headers: [String: String] = [:]) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("Mozilla/5.0 (Macintosh) NTHUCampusApp", forHTTPHeaderField: "User-Agent")
    for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw APIError.invalidResponse }
    return data
}

// MARK: - Campus shuttle (scraped from the General Affairs pages, port of services/api/src/bus.ts)

enum CampusBusScraper {
    static let campusURL = URL(string: "https://affairs.site.nthu.edu.tw/p/412-1165-20978.php?Lang=zh-tw")!
    static let nandaURL = URL(string: "https://affairs.site.nthu.edu.tw/p/412-1165-20979.php?Lang=zh-tw")!

    /// Text of `const NAME = { … }` or `const NAME = [ … ]`.
    private static func block(_ name: String, in html: String, open: Character, close: Character) -> String? {
        guard let r = html.range(of: "const \(name) = \(open)") else { return nil }
        var depth = 0
        var i = html.index(before: r.upperBound)
        while i < html.endIndex {
            let ch = html[i]
            if ch == open { depth += 1 } else if ch == close { depth -= 1; if depth == 0 { return String(html[r.upperBound..<i]) } }
            i = html.index(after: i)
        }
        return nil
    }

    /// `key: 'value'` pairs.
    private static func pairs(_ text: String) -> [String: String] {
        guard let re = try? NSRegularExpression(pattern: #"(\w+):\s*(['"`])((?:(?!\2).)*)\2"#, options: [.dotMatchesLineSeparators]) else { return [:] }
        var out: [String: String] = [:]
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let k = Range(m.range(at: 1), in: text), let v = Range(m.range(at: 3), in: text) { out[String(text[k])] = String(text[v]) }
        }
        return out
    }

    private static func objects(_ name: String, in html: String) -> [[String: String]] {
        guard let body = block(name, in: html, open: "[", close: "]"),
              let re = try? NSRegularExpression(pattern: #"\{[^{}]*\}"#) else { return [] }
        return re.matches(in: body, range: NSRange(body.startIndex..., in: body)).compactMap { m in
            Range(m.range, in: body).map { pairs(String(body[$0])) }
        }.filter { !$0.isEmpty }
    }

    private static func info(_ name: String, in html: String) -> BusLineInfo? {
        guard let body = block(name, in: html, open: "{", close: "}") else { return nil }
        let p = pairs(body)
        return BusLineInfo(direction: p["direction"], duration: p["duration"], weekendSchedule: p["weekendSchedule"])
    }

    private static func campus(_ list: [[String: String]]) -> [RawBusDeparture] {
        list.compactMap { o in
            guard let t = o["time"] else { return nil }
            return RawBusDeparture(time: t, description: o["description"] ?? "", route: "校園公車",
                                   depStop: o["depStop"]?.trimmingCharacters(in: .whitespaces), line: o["line"], type: nil)
        }
    }

    private static func nanda(_ list: [[String: String]]) -> [RawBusDeparture] {
        list.compactMap { o in
            guard let t = o["time"] else { return nil }
            let d = o["description"] ?? ""
            let type = (o["line"] == "route2" || d.contains("路線二") || d.contains("Route II")) ? "route2" : "route1"
            return RawBusDeparture(time: t, description: d, route: "南大區間車", depStop: nil, line: nil, type: type)
        }
    }

    static func fetch() async throws -> BusData {
        async let a = fetchData(campusURL)
        async let b = fetchData(nandaURL)
        let html1 = String(decoding: try await a, as: UTF8.self)
        let html2 = String(decoding: try await b, as: UTF8.self)
        let wdTSMC = campus(objects("weekdayBusScheduleTowardTSMCBuilding", in: html1))
        let wdGate = campus(objects("weekdayBusScheduleTowardMainGate", in: html1))
        let weTSMC = campus(objects("weekendBusScheduleTowardTSMCBuilding", in: html1))
        let weGate = campus(objects("weekendBusScheduleTowardMainGate", in: html1))
        let wdNanda = nanda(objects("weekdayBusScheduleTowardNanda", in: html2))
        let wdMain = nanda(objects("weekdayBusScheduleTowardMainCampus", in: html2))
        let weNanda = nanda(objects("weekendBusScheduleTowardNanda", in: html2))
        let weMain = nanda(objects("weekendBusScheduleTowardMainCampus", in: html2))
        guard !wdTSMC.isEmpty || !wdNanda.isEmpty else { throw APIError.invalidResponse }
        return BusData(
            main: .init(towardTSMCInfo: info("towardTSMCBuildingInfo", in: html1), towardMainGateInfo: info("towardMainGateInfo", in: html1),
                        weekday: .init(towardTSMC: wdTSMC, towardMainGate: wdGate),
                        weekend: .init(towardTSMC: weTSMC.isEmpty ? wdTSMC : weTSMC, towardMainGate: weGate.isEmpty ? wdGate : weGate)),
            nanda: .init(towardNandaInfo: info("towardNandaInfo", in: html2), towardMainCampusInfo: info("towardMainCampusInfo", in: html2),
                         weekday: .init(towardNanda: wdNanda, towardMainCampus: wdMain),
                         weekend: .init(towardNanda: weNanda.isEmpty ? wdNanda : weNanda, towardMainCampus: weMain.isEmpty ? wdMain : weMain)))
    }
}

// MARK: - Academic calendar (public Google Calendar ICS)

enum AcademicCalendarICS {
    static let url = URL(string: "https://calendar.google.com/calendar/ical/nthu.acad%40gmail.com/public/basic.ics")!

    static func fetch(from start: Date, to end: Date) async throws -> [SchoolEvent] {
        let text = String(decoding: try await fetchData(url, timeout: 30), as: UTF8.self)
        // Unfold continuation lines (RFC 5545).
        let unfolded = text.replacingOccurrences(of: "\r\n ", with: "").replacingOccurrences(of: "\n ", with: "")
        var events: [SchoolEvent] = []
        var cur: [String: String] = [:]
        for raw in unfolded.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line == "BEGIN:VEVENT" { cur = [:]; continue }
            if line == "END:VEVENT" {
                if let e = event(cur), e.endDate >= start.campusStartOfDay, e.startDate <= end { events.append(e) }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).components(separatedBy: ";").first ?? ""
            cur[key] = String(line[line.index(after: colon)...])
        }
        return events.sorted { $0.startDay < $1.startDay }
    }

    private static func day(_ v: String?) -> Date? {
        guard let v, v.count >= 8 else { return nil }
        var c = DateComponents()
        c.year = Int(v.prefix(4)); c.month = Int(v.dropFirst(4).prefix(2)); c.day = Int(v.dropFirst(6).prefix(2))
        return AppConstants.campusCalendar.date(from: c)
    }

    private static func event(_ f: [String: String]) -> SchoolEvent? {
        guard let summary = f["SUMMARY"], let start = day(f["DTSTART"]) else { return nil }
        let text = summary.replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\n", with: " ")
        // All-day DTEND is exclusive.
        var end = day(f["DTEND"]).map { $0.addingTimeInterval(-86_400) } ?? start
        if end < start { end = start }
        let parts = SchoolEvent.splitBilingual(text)
        return SchoolEvent(id: f["UID"] ?? UUID().uuidString, titleZh: parts.zh, titleEn: parts.en,
                           startDay: SchoolEvent.dayString(start), endDay: SchoolEvent.dayString(end), isCustom: false)
    }
}

// MARK: - Weather (Open-Meteo, no API key)

enum OpenMeteo {
    static func fetch() async throws -> [WeatherDay] {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=24.7936&longitude=120.9930&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=Asia%2FTaipei&forecast_days=5")!
        struct R: Decodable {
            struct D: Decodable {
                let time: [String]; let weather_code: [Int?]; let temperature_2m_max: [Double?]
                let temperature_2m_min: [Double?]; let precipitation_probability_max: [Int?]
            }
            let daily: D
        }
        let r = try JSONDecoder().decode(R.self, from: try await fetchData(url))
        return r.daily.time.indices.map { i in
            WeatherDay(date: r.daily.time[i],
                       weatherData: .init(MinT: r.daily.temperature_2m_min[i].map { String(Int($0.rounded())) },
                                          MaxT: r.daily.temperature_2m_max[i].map { String(Int($0.rounded())) },
                                          PoP12h: r.daily.precipitation_probability_max[i].map(String.init),
                                          Wx: nil, WeatherDescription: nil),
                       wmoCode: r.daily.weather_code[i])
        }
    }
}

// MARK: - NTHU Student Association API (dining, directory, announcements)

enum NTHUSA {
    static let base = URL(string: "https://api.nthusa.tw/")!

    static func dining() async throws -> [DiningArea] {
        try JSONDecoder().decode([DiningArea].self, from: try await fetchData(base.appendingPathComponent("dining/")))
    }

    static func directory() async throws -> [DirectoryUnit] {
        struct Raw: Decodable {
            struct Details: Decodable {
                struct Contact: Decodable { let extension_: String?; let phone: String?; let email: String?; let website: String?
                    enum CodingKeys: String, CodingKey { case extension_ = "extension", phone, email, website } }
                let contact: Contact?
            }
            let index: String; let name: String; let parent_name: String?; let url: String?; let details: Details?
        }
        let list = try JSONDecoder().decode([Raw].self, from: try await fetchData(base.appendingPathComponent("directory"), timeout: 25))
        return list.map { r in
            DirectoryUnit(id: r.index, name: r.name, parentName: r.parent_name, url: r.url,
                          phone: r.details?.contact?.phone, extension: r.details?.contact?.extension_,
                          email: r.details?.contact?.email, website: r.details?.contact?.website)
        }
    }

    /// Same normalisation as services/api/src/announcements.ts (both languages, last 120 days, de-duplicated by link).
    static func announcements() async throws -> AnnouncementsResponse {
        struct Group: Decodable {
            struct A: Decodable { let title: String?; let link: String?; let date: String? }
            let title: String?; let link: String?; let language: String?; let department: String?; let articles: [A]?
        }
        async let zh = fetchData(URL(string: "https://api.nthusa.tw/announcements?language=zh-tw")!, timeout: 25)
        async let en = fetchData(URL(string: "https://api.nthusa.tw/announcements?language=en")!, timeout: 25)
        let groups = (try JSONDecoder().decode([Group].self, from: try await zh)) + ((try? JSONDecoder().decode([Group].self, from: try await en)) ?? [])
        let cutoff = SchoolEvent.dayString(Date().addingTimeInterval(-120 * 86_400))
        var sources: [String: AnnouncementSource] = [:]
        var articles: [String: AnnouncementArticle] = [:]
        for g in groups {
            guard let link = g.link, let title = g.title, let lang = g.language, let dept = g.department,
                  lang == "zh-tw" || lang == "en" else { continue }
            let id = "src-" + stableHash(link)
            sources[id] = AnnouncementSource(id: id, title: title, link: link, language: lang, department: dept)
            for a in g.articles ?? [] {
                guard let t = a.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
                      let l = a.link, let d = a.date, d.count == 10, d >= cutoff else { continue }
                if let existing = articles[l] {
                    articles[l] = AnnouncementArticle(title: existing.title, link: l, date: max(existing.date, d),
                                                      sourceIds: Array(Set(existing.sourceIds + [id])))
                } else {
                    articles[l] = AnnouncementArticle(title: t, link: l, date: d, sourceIds: [id])
                }
            }
        }
        return AnnouncementsResponse(sources: Array(sources.values), articles: Array(articles.values))
    }
}

// MARK: - Announcement pages (talk times / places)

enum AnnouncementPage {
    /// Plain text of an NTHU department site article (rpage CMS: `<div class="mpgdetail">`), one line per paragraph.
    static func text(_ url: URL) async throws -> String {
        let data = try await fetchData(url, timeout: 15)
        var html = String(decoding: data, as: UTF8.self)
        if let r = html.range(of: "class=\"mpgdetail\"") ?? html.range(of: "class=\"mpgtitle\"") {
            html = String(html[r.upperBound...])
            if let gt = html.firstIndex(of: ">") { html = String(html[html.index(after: gt)...]) }
            if let end = html.range(of: "<div class=\"module module-misc") { html = String(html[..<end.lowerBound]) }
        }
        html = String(html.prefix(60_000))
        let replacements: [(String, String)] = [
            (#"(?is)<(script|style)[^>]*>.*?</\1>"#, ""),
            (#"(?i)<br\s*/?>|</(p|div|li|tr|td|th|h\d)>"#, "\n"),
            (#"(?s)<[^>]+>"#, " "),
        ]
        for (pattern, with) in replacements {
            html = html.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&#x27;": "'"]
        for (k, v) in entities { html = html.replacingOccurrences(of: k, with: v) }
        return html.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"[ \t\u{00A0}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

// MARK: - Department list pages not covered by the NTHUSA feed

/// A department announcement list page (rpage CMS "403-…" page), from Shared/Resources/department_sources.json.
/// Add an entry there to bring in a department that api.nthusa.tw doesn't carry.
struct DepartmentListSource: Codable, Hashable {
    let department: String
    let title: String
    let url: String

    static let all: [DepartmentListSource] = {
        guard let url = Bundle.main.url(forResource: "department_sources", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([DepartmentListSource].self, from: data)) ?? []
    }()
}

enum DepartmentLists {
    private static let firstSeenKey = "departmentLists.firstSeen"

    /// Items of one list page: title, link and the posted date (or the day we first saw it when the page shows none).
    static func items(_ source: DepartmentListSource) async throws -> [(title: String, link: String, date: String)] {
        guard let url = URL(string: source.url) else { return [] }
        let html = String(decoding: try await fetchData(url, timeout: 20), as: UTF8.self)
        let pattern = #"<a href="([^"]*/p/406-[^"]+)"[^>]*>(.*?)</a>\s*(?:<i class="mdate[^"]*">\s*(\d{4}-\d{2}-\d{2}))?"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = html as NSString
        var firstSeen = UserDefaults.standard.dictionary(forKey: firstSeenKey) as? [String: String] ?? [:]
        let today = SchoolEvent.dayString(.now)
        var out: [(String, String, String)] = []
        var seen = Set<String>()
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            var link = ns.substring(with: m.range(at: 1))
            if link.hasPrefix("/") { link = (url.scheme ?? "https") + "://" + (url.host ?? "") + link }
            let title = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(link).inserted else { continue }
            let date: String
            if m.range(at: 3).location != NSNotFound { date = ns.substring(with: m.range(at: 3)) }
            else { date = firstSeen[link] ?? today; firstSeen[link] = date }
            out.append((title, link, date))
        }
        if firstSeen.count > 2000 { firstSeen = firstSeen.filter { $0.value >= SchoolEvent.dayString(Date().addingTimeInterval(-180 * 86_400)) } }
        UserDefaults.standard.set(firstSeen, forKey: firstSeenKey)
        return out
    }

    /// Adds every list in `department_sources.json` to an announcements response.
    static func merge(into response: AnnouncementsResponse) async -> AnnouncementsResponse {
        let lists = DepartmentListSource.all
        guard !lists.isEmpty else { return response }
        let fetched: [(DepartmentListSource, [(title: String, link: String, date: String)])] = await withTaskGroup(of: (DepartmentListSource, [(title: String, link: String, date: String)])?.self) { group in
            for l in lists { group.addTask { (try? await items(l)).map { (l, $0) } } }
            var all: [(DepartmentListSource, [(title: String, link: String, date: String)])] = []
            for await r in group { if let r { all.append(r) } }
            return all
        }
        var sources = response.sources
        var articles = Dictionary(response.articles.map { ($0.link, $0) }, uniquingKeysWith: { a, _ in a })
        for (list, items) in fetched {
            let id = "src-" + stableHash(list.url)
            sources.append(AnnouncementSource(id: id, title: list.title, link: list.url, language: "zh-tw", department: list.department))
            for it in items {
                if let existing = articles[it.link] {
                    articles[it.link] = AnnouncementArticle(title: existing.title, link: it.link, date: existing.date,
                                                            sourceIds: Array(Set(existing.sourceIds + [id])))
                } else {
                    articles[it.link] = AnnouncementArticle(title: it.title, link: it.link, date: it.date, sourceIds: [id])
                }
            }
        }
        return AnnouncementsResponse(sources: sources, articles: Array(articles.values))
    }
}

// MARK: - PE Office gate counter

enum PEOOccupancy {
    static func fetch() async throws -> [VenueOccupancy] {
        struct R: Decodable { let data: [VenueOccupancy] }
        return try JSONDecoder().decode(R.self, from: try await fetchData(URL(string: "https://peo178.et.nthu.edu.tw/api/verify/count/report")!)).data
    }
}

// MARK: - NTHU open course data (current semester)

enum OpenCourseData {
    static let url = URL(string: "https://www.ccxp.nthu.edu.tw/ccxp/INQUIRE/JH/OPENDATA/open_course_data.json")!

    private struct Row: Decodable {
        let id: String, zh: String, en: String, credits: String, cap: String, ge: String, lang: String
        let note: String, closed: String, timeVenue: String, teachers: String, required: String, cross: String
        enum CodingKeys: String, CodingKey {
            case id = "科號", zh = "課程中文名稱", en = "課程英文名稱", credits = "學分數", cap = "人限", ge = "通識類別"
            case lang = "授課語言", note = "備註", closed = "停開註記", timeVenue = "教室與上課時間", teachers = "授課教師"
            case required = "必選修說明", cross = "學分學程對應"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func s(_ k: CodingKeys) -> String { (try? c.decode(String.self, forKey: k)) ?? "" }
            id = s(.id); zh = s(.zh); en = s(.en); credits = s(.credits); cap = s(.cap); ge = s(.ge); lang = s(.lang)
            note = s(.note); closed = s(.closed); timeVenue = s(.timeVenue); teachers = s(.teachers); required = s(.required); cross = s(.cross)
        }
    }

    private static func lines(_ s: String) -> [[String]] {
        s.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) } }
    }

    static func fetch() async throws -> (semester: String, courses: [CatalogCourse]) {
        let rows = try JSONDecoder().decode([Row].self, from: try await fetchData(url, timeout: 60))
        let courses: [CatalogCourse] = rows.compactMap { r in
            let id = r.id
            guard id.count >= 11 else { return nil }
            let chars = Array(id)
            let semester = String(chars[0..<5])
            let dept = String(chars[5..<min(9, chars.count)]).trimmingCharacters(in: .whitespaces)
            let num = chars.count >= 13 ? String(chars[9..<13]) : ""
            let cls = chars.count > 13 ? String(chars[13...]).trimmingCharacters(in: .whitespaces) : ""
            var venues: [String] = [], times: [String] = []
            for l in lines(r.timeVenue) where l.count >= 2 { venues.append(l[0]); times.append(l[1]) }
            var tZh: [String] = [], tEn: [String] = []
            for l in lines(r.teachers) { if let a = l.first, !a.isEmpty { tZh.append(a) }; if l.count > 1, !l[1].isEmpty { tEn.append(l[1]) } }
            let req = r.required.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let course = Course(rawID: id, semester: semester, department: dept, courseNumber: num, classNumber: cls,
                                nameZh: r.zh, nameEn: r.en, teacherZh: tZh, teacherEn: tEn, credits: Double(r.credits) ?? 0,
                                venues: venues, times: times, language: r.lang.trimmingCharacters(in: .whitespaces))
            return CatalogCourse(course: course, geType: r.ge.trimmingCharacters(in: .whitespaces),
                                 courseLevel: num.first.map { "\($0)000" } ?? "",
                                 capacity: Int(r.cap.trimmingCharacters(in: .whitespaces)), enrolled: nil,
                                 closedMark: r.closed.trimmingCharacters(in: .whitespaces),
                                 compulsoryFor: req.filter { $0.contains("必修") }.map { $0.replacingOccurrences(of: "必修", with: "").trimmingCharacters(in: .whitespaces) },
                                 electiveFor: req.filter { $0.contains("選修") }.map { $0.replacingOccurrences(of: "選修", with: "").trimmingCharacters(in: .whitespaces) },
                                 crossDiscipline: r.cross.split(separator: "\t").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        }
        return (courses.first?.course.semester ?? "", courses)
    }

    /// Semester list when NTHUMods is off: the open-data semester plus any semester the user has courses in.
    static func semesters(current: String, extra: [String]) -> [Semester] {
        Array(Set([current] + extra)).filter { $0.count == 5 }.sorted().map { id in
            let roc = Int(id.prefix(3)) ?? 0
            let term = Int(String(id.dropFirst(3).prefix(1))) ?? 1
            return Semester(id: id, year: roc + 1911, semester: term, begins: nil, ends: nil, hasCourses: true)
        }
    }
}

// MARK: - Bundled city / intercity bus data (from apps/web/public/fallback_data/citybus)

enum BundledCityBus {
    static let routes: [CityBusRoute] = {
        guard let url = Bundle.main.url(forResource: "citybus_routes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode(CityBusRoutesResponse.self, from: data) else { return [] }
        return r.routes
    }()

    static let timetables: [String: CityBusStaticRoute] = {
        guard let url = Bundle.main.url(forResource: "citybus_timetables", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode([String: CityBusStaticRoute].self, from: data) else { return [:] }
        return r
    }()
}

/// FNV-1a hash, stable across launches (Swift's `hashValue` is randomised per process).
func stableHash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
    return String(h, radix: 36)
}
