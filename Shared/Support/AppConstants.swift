import Foundation

/// Values shared by the app and the widget extension.
enum AppConstants {
    /// App Group shared by the app and the widget extension.
    /// On macOS it is `<TeamID>.nthumate.shared`, injected into Info.plist at build time
    /// (`AppGroupID` = `$(TeamIdentifierPrefix)nthumate.shared`) so it always matches the entitlements.
    static let appGroupID: String = {
        if let id = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String,
           !id.isEmpty, !id.hasPrefix("$(") , !id.hasPrefix(".") {
            return id
        }
        return "nthumate.shared"
    }()

    static let apiBase = URL(string: "https://api.nthumods.com")!

    /// Project home, maintained on GitHub.
    static let repoURL = URL(string: "https://github.com/Yucheng0208/NTHUMate")!
    static let issuesURL = URL(string: "https://github.com/Yucheng0208/NTHUMate/issues")!
    static let releasesURL = URL(string: "https://github.com/Yucheng0208/NTHUMate/releases")!

    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    /// Storage shared with the widget extension (App Group, or a shared file when ad-hoc signed).
    static let defaults: SharedDefaults = SharedDefaults.make(appGroupID: appGroupID, appGroupUsable: isAppGroupUsable)

    /// Only a team-signed build gets "<TEAMID>.nthumate.shared"; ad-hoc builds get "nthumate.shared"
    /// and must use the shared-file fallback in both the app and the widget, so they never disagree.
    static var hasTeamPrefix: Bool {
        appGroupID.range(of: #"^[A-Z0-9]{10}\."#, options: .regularExpression) != nil
    }

    static let isAppGroupUsable: Bool = {
        guard hasTeamPrefix,
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else { return false }
        let probe = url.appendingPathComponent(".nthumate-probe")
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("ok".utf8).write(to: probe, options: .atomic)
            return (try? Data(contentsOf: probe)) != nil
        } catch {
            return false
        }
    }()

    /// Asia/Taipei: bus times and class periods are always local campus time.
    static let campusTimeZone = TimeZone(identifier: "Asia/Taipei") ?? .current

    static var campusCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = campusTimeZone
        calendar.firstWeekday = 2
        return calendar
    }
}

extension Date {
    /// Minutes since local midnight in campus time.
    var campusMinutesOfDay: Int {
        let c = AppConstants.campusCalendar.dateComponents([.hour, .minute], from: self)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var campusStartOfDay: Date {
        AppConstants.campusCalendar.startOfDay(for: self)
    }

    func campusDate(atMinutes minutes: Int) -> Date {
        campusStartOfDay.addingTimeInterval(TimeInterval(minutes * 60))
    }

    /// 0 = Monday … 6 = Sunday.
    var campusWeekdayIndex: Int {
        let weekday = AppConstants.campusCalendar.component(.weekday, from: self) // 1 = Sunday
        return (weekday + 5) % 7
    }
}

/// Parses "7:05" or "07:05" into minutes since midnight.
func minutes(fromClock text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
    guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
          (0..<24).contains(h), (0..<60).contains(m) else { return nil }
    return h * 60 + m
}

func clockString(fromMinutes minutes: Int) -> String {
    let m = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", m / 60, m % 60)
}
