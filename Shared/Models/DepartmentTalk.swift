import Foundation

/// A talk / seminar (演講、書報討論、講座) taken from a department's announcements.
/// Date, time, place and speaker are parsed from the announcement title and, when the title
/// does not say, from the announcement page itself.
struct DepartmentTalk: Codable, Hashable, Identifiable {
    let title: String
    let link: String
    let department: String
    /// Day the announcement was posted.
    let posted: Date
    /// Day of the talk (start of day, campus time). nil when the announcement gives no date (e.g. poster only).
    var day: Date?
    /// Minutes since midnight.
    var start: Int?
    var end: Int?
    var location: String?
    var speaker: String?

    var id: String { link }
    var url: URL? { URL(string: link) }

    var startDate: Date? { day.map { $0.addingTimeInterval(TimeInterval((start ?? 0) * 60)) } }

    var timeText: String? {
        guard let start else { return nil }
        if let end { return "\(clockString(fromMinutes: start))–\(clockString(fromMinutes: end))" }
        return clockString(fromMinutes: start)
    }

    /// True when we still need the announcement page to know when it is.
    var needsDetail: Bool { day == nil || start == nil || location == nil }

    func isOn(_ date: Date) -> Bool {
        guard let day else { return false }
        return AppConstants.campusCalendar.isDate(day, inSameDayAs: date)
    }

    /// Hasn't finished yet (talks without a time count until the end of their day).
    func isUpcoming(_ now: Date) -> Bool {
        guard let day else { return false }
        if let end { return day.addingTimeInterval(TimeInterval(end * 60)) > now }
        if let start { return day.addingTimeInterval(TimeInterval((start + 90) * 60)) > now }
        return day >= now.campusStartOfDay
    }
}

/// Details read from an announcement page, cached by link.
struct TalkDetail: Codable, Hashable {
    var day: Date?
    var start: Int?
    var end: Int?
    var location: String?
    var speaker: String?
}

enum TalkParser {
    // MARK: Which announcements are talks

    private static let talkSourcePattern = #"演講|講座|書報|研討|seminar|colloquium|talk|lecture|speech"#
    private static let talkTitlePattern = #"演講|講座】|【講座|講座[：:]|專題講座|書報討論|seminar|colloquium|keynote|invited talk|special talk|\btalk\b|lecture"#
    private static let notTalkPattern = #"講座教授|徵才|徵聘|誠徵|恭喜|恭賀|賀！|榮獲|獲選|當選|錄取|招生|甄試|獎學金|補助|成果|延期公告|取消"#

    /// Is this article a talk? Articles from a 演講公告-style source always are.
    static func isTalk(sourceTitle: String, articleTitle: String) -> Bool {
        if matches(articleTitle, notTalkPattern) { return false }
        return matches(sourceTitle, talkSourcePattern) || matches(articleTitle, talkTitlePattern)
    }

    // MARK: Parsing

    /// Parses everything the title says.
    static func parseTitle(_ title: String, posted: Date) -> TalkDetail {
        let (start, end) = parseTime(title)
        return TalkDetail(day: parseDate(title, posted: posted), start: start, end: end,
                          location: titleLocation(title), speaker: labeled(in: [title], labels: speakerLabels))
    }

    /// Parses the plain text of an announcement page.
    static func parseBody(_ text: String, posted: Date) -> TalkDetail {
        var lines: [String] = []
        var skipNext = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line == ">" { continue }
            // Page metadata, not the talk ("最後更新日期 :" with the date on the next line).
            if matches(line, #"更新日期|發布日期|發佈日期|公告日期|張貼日期|last updated|posted on"#) {
                skipNext = line.count <= 12
                continue
            }
            if skipNext { skipNext = false; if line.count <= 12 { continue } }
            lines.append(line)
        }
        // Lines labelled 時間／日期 (plus the next line when the label sits alone, e.g. in a table).
        var timeLines: [String] = []
        for (i, line) in lines.enumerated() where matches(line, timeLabelPattern) {
            timeLines.append(line)
            if line.count <= 12, i + 1 < lines.count { timeLines.append(lines[i + 1]) }
        }
        let timeText = timeLines.isEmpty ? String(lines.joined(separator: "\n").prefix(800)) : timeLines.joined(separator: " ")
        let (start, end) = parseTime(timeText)
        return TalkDetail(day: parseDate(timeText, posted: posted) ?? (timeLines.isEmpty ? nil : parseDate(lines.joined(separator: " "), posted: posted)),
                          start: start, end: end,
                          location: labeled(in: lines, labels: locationLabels),
                          speaker: labeled(in: lines, labels: speakerLabels))
    }

    /// Title first; the page fills in whatever the title leaves out.
    static func merge(_ title: TalkDetail, _ body: TalkDetail?) -> TalkDetail {
        guard let body else { return title }
        var d = title
        if d.day == nil { d.day = body.day }
        if d.start == nil { d.start = body.start; d.end = body.end }
        if d.location == nil { d.location = body.location }
        if d.speaker == nil { d.speaker = body.speaker }
        return d
    }

    // MARK: Dates

    private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func parseDate(_ text: String, posted: Date) -> Date? {
        let cal = AppConstants.campusCalendar
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            guard (1...12).contains(m), (1...31).contains(d) else { return nil }
            return cal.date(from: DateComponents(year: y, month: m, day: d))
        }
        // 2026/11/27, 2026-11-27, 2026.11.27, 2026年11月27日
        if let g = firstMatch(text, #"(?<!\d)(20\d\d)\s*[/.\-年]\s*(\d{1,2})\s*[/.\-月]\s*(\d{1,2})(?!\d)"#) {
            return make(g[0], g[1], g[2])
        }
        // ROC year: 115/11/27, 115.12.3, 115年11月16日
        if let g = firstMatch(text, #"(?<!\d)(1[01]\d)\s*[/.年]\s*(\d{1,2})\s*[/.月]\s*(\d{1,2})(?!\d)"#) {
            return make(g[0] + 1911, g[1], g[2])
        }
        // 11月27日, 11/27, 11.27(五)
        if let g = firstMatch(text, #"(?<!\d)(\d{1,2})\s*月\s*(\d{1,2})\s*日"#) ?? firstMatch(text, #"(?<![\d/.:])(\d{1,2})/(\d{1,2})(?![\d/:])"#) {
            return nearest(month: g[0], day: g[1], to: posted)
        }
        // November 27, 2026 / Nov. 27 / 27 Nov 2026 / 2026-Nov-25
        let lower = text.lowercased()
        let monthAlt = monthNames.map { "\($0)[a-z]*" }.joined(separator: "|")
        if let m = try? NSRegularExpression(pattern: #"\b(20\d\d)[\s\-/.]+("# + monthAlt + #")[\s\-/.]+(\d{1,2})\b"#),
           let r = m.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let yr = Range(r.range(at: 1), in: lower), let mon = Range(r.range(at: 2), in: lower), let dd = Range(r.range(at: 3), in: lower),
           let y = Int(lower[yr]), let month = monthNames.firstIndex(where: { lower[mon].hasPrefix($0) }), let day = Int(lower[dd]) {
            return make(y, month + 1, day)
        }
        if let m = try? NSRegularExpression(pattern: #"\b("# + monthAlt + #")\.?[\s\-]+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s*(20\d\d))?"#),
           let r = m.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let mon = Range(r.range(at: 1), in: lower), let dd = Range(r.range(at: 2), in: lower),
           let month = monthNames.firstIndex(where: { lower[mon].hasPrefix($0) }), let day = Int(lower[dd]) {
            if let yr = Range(r.range(at: 3), in: lower), let y = Int(lower[yr]) { return make(y, month + 1, day) }
            return nearest(month: month + 1, day: day, to: posted)
        }
        if let m = try? NSRegularExpression(pattern: #"\b(\d{1,2})(?:st|nd|rd|th)?[\s\-]+("# + monthAlt + #")\.?,?[\s\-]*(20\d\d)?"#),
           let r = m.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let dd = Range(r.range(at: 1), in: lower), let mon = Range(r.range(at: 2), in: lower),
           let month = monthNames.firstIndex(where: { lower[mon].hasPrefix($0) }), let day = Int(lower[dd]) {
            if let yr = Range(r.range(at: 3), in: lower), let y = Int(lower[yr]) { return make(y, month + 1, day) }
            return nearest(month: month + 1, day: day, to: posted)
        }
        return nil
    }

    /// A month/day without a year: the year that puts it closest after the posting date.
    private static func nearest(month: Int, day: Int, to posted: Date) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let cal = AppConstants.campusCalendar
        let year = cal.component(.year, from: posted)
        let target = posted.addingTimeInterval(45 * 86_400)
        return [year - 1, year, year + 1]
            .compactMap { cal.date(from: DateComponents(year: $0, month: month, day: day)) }
            .min { abs($0.timeIntervalSince(target)) < abs($1.timeIntervalSince(target)) }
    }

    // MARK: Times

    /// "14:20-16:30", "下午1:20-3:10", "下午2點-4點", "2:00 PM – 3:30 PM".
    static func parseTime(_ text: String) -> (Int?, Int?) {
        let pm = #"(上午|早上|中午|下午|晚上|傍晚)?\s*"#
        let clock = #"(\d{1,2})\s*[:：]\s*(\d{2})\s*([ap]\.?m\.?)?"#
        let hourOnly = #"(\d{1,2})\s*點\s*(半|\d{1,2}\s*分)?"#
        let sep = #"\s*(?:[-–—~～至到]|to)\s*"#
        for unit in [clock, hourOnly] {
            let isClock = unit == clock
            let pattern = pm + unit + "(?:" + sep + pm + unit + ")?"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let ns = text as NSString
            for r in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                func group(_ i: Int) -> String? { r.range(at: i).location == NSNotFound ? nil : ns.substring(with: r.range(at: i)) }
                // Groups per time: period, hour, minute (or 點 extra), [am/pm]. Group 0 is the whole match.
                func minutes(_ base: Int) -> Int? {
                    guard let h = group(base + 2).flatMap({ Int($0) }) else { return nil }
                    var m = 0
                    if isClock { m = group(base + 3).flatMap { Int($0) } ?? 0 }
                    else if let extra = group(base + 3) { m = extra == "半" ? 30 : Int(extra.filter(\.isNumber)) ?? 0 }
                    let suffix = isClock ? group(base + 4)?.lowercased() : nil
                    return to24(h, m, period: group(base + 1), suffix: suffix)
                }
                let stride = isClock ? 4 : 3
                guard let start = minutes(0), (6 * 60...23 * 60).contains(start) else { continue }
                var end = minutes(stride)
                // "下午1:20-3:10": the period carries over to the end time.
                if var e = end, group(stride + 1) == nil, e < start, e + 720 > start { e += 720; end = e }
                if let e = end, e <= start { end = nil }
                return (start, end)
            }
        }
        return (nil, nil)
    }

    private static func to24(_ h: Int, _ m: Int, period: String?, suffix: String?) -> Int? {
        guard (0...23).contains(h), (0...59).contains(m) else { return nil }
        var hour = h
        let afternoon = ["下午", "晚上", "傍晚"].contains(period ?? "") || (suffix?.hasPrefix("p") ?? false)
        if afternoon, hour < 12 { hour += 12 }
        if period == "中午", hour < 6 { hour += 12 }
        if (suffix?.hasPrefix("a") ?? false), hour == 12 { hour = 0 }
        return hour * 60 + m
    }

    // MARK: Place and speaker

    private static let timeLabelPattern = #"^[【\[〔(（]?\s*(演講時間|時間|日期|日期時間|Time|Date|When)\s*[】\]〕)）]?\s*[:：|｜]?"#
    private static let locationLabels = ["演講地點", "地點", "會議地點", "地址", "Venue", "Location", "Place", "Where", "Room"]
    private static let speakerLabels = ["演講者", "主講人", "主講者", "講者", "講師", "Speaker", "Lecturer"]

    /// Text after a label such as "地點：" or "【講者】".
    private static func labeled(in lines: [String], labels: [String]) -> String? {
        let alt = labels.joined(separator: "|")
        guard let re = try? NSRegularExpression(pattern: #"(?:[【\[〔(（]\s*(?:"# + alt + #")\s*[】\]〕)）]\s*[:：]?|(?:"# + alt + #")\s*[:：|｜])\s*(.+)"#,
                                                options: [.caseInsensitive]) else { return nil }
        for (i, line) in lines.enumerated() {
            let ns = line as NSString
            if let r = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let value = clean(ns.substring(with: r.range(at: 1)))
                if !value.isEmpty { return value }
            }
            // Label alone on its line ("地點" in one table cell, the value in the next).
            if labels.contains(where: { line.trimmingCharacters(in: CharacterSet(charactersIn: "【】[]:：|｜ ")).caseInsensitiveCompare($0) == .orderedSame }),
               i + 1 < lines.count {
                let value = clean(lines[i + 1])
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    /// "…14:20-16:30@台達館217" → "台達館217".
    private static func titleLocation(_ title: String) -> String? {
        if let r = title.range(of: "@") {
            let rest = title[r.upperBound...]
            let value = rest.split(whereSeparator: { "/／|｜".contains($0) }).first.map(String.init) ?? String(rest)
            let c = clean(value)
            return c.isEmpty ? nil : c
        }
        return labeled(in: [title], labels: locationLabels)
    }

    private static func clean(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // Stop at the next label on the same line ("講者：X 地點：Y").
        for stop in ["  ", "【", "；", "｜", " | "] {
            if let r = v.range(of: stop), r.lowerBound > v.startIndex { v = String(v[..<r.lowerBound]) }
        }
        return String(v.trimmingCharacters(in: CharacterSet(charactersIn: " 　,，。;")).prefix(80))
    }

    // MARK: Regex helpers

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Integer capture groups of the first match.
    private static func firstMatch(_ text: String, _ pattern: String) -> [Int]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let r = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var out: [Int] = []
        for i in 1..<r.numberOfRanges {
            guard r.range(at: i).location != NSNotFound, let v = Int(ns.substring(with: r.range(at: i))) else { return nil }
            out.append(v)
        }
        return out
    }
}
