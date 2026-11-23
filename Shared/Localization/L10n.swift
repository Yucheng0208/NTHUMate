import Foundation

/// The two supported UI languages.
enum ResolvedLanguage: String {
    case zh, en

    var locale: Locale { Locale(identifier: self == .zh ? "zh_Hant_TW" : "en_US") }
}

/// The language preference stored in settings. `.system` follows the device.
enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case system
    case zhHant = "zh-Hant"
    case en

    var id: String { rawValue }

    var resolved: ResolvedLanguage {
        switch self {
        case .zhHant: return .zh
        case .en: return .en
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("zh") ? .zh : .en
        }
    }

    var label: String {
        switch self {
        case .system: return tr("跟隨系統", "System")
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }
}

/// Current UI language, read from the shared settings so widgets agree with the app.
var currentLanguage: ResolvedLanguage {
    SharedStorage.loadSettings().language.resolved
}

/// Returns the Traditional Chinese or English text for the current language.
///
/// Both strings live next to each other at the call site, so a missing
/// translation is impossible and widgets follow the in-app language choice
/// instead of the device language.
func tr(_ zh: String, _ en: String) -> String {
    currentLanguage == .zh ? zh : en
}

func tr(_ zh: String, _ en: String, _ language: ResolvedLanguage) -> String {
    language == .zh ? zh : en
}

enum DayNames {
    static func short(_ index: Int) -> String {
        let zh = ["一", "二", "三", "四", "五", "六", "日"]
        let en = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return tr(zh[index % 7], en[index % 7])
    }

    static func long(_ index: Int) -> String {
        let zh = ["星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期日"]
        let en = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        return tr(zh[index % 7], en[index % 7])
    }
}

/// "3 分鐘後" / "in 3 min", "現在" / "now".
func relativeMinutes(until date: Date, from now: Date = .now) -> String {
    let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
    if minutes <= 0 { return tr("即將出發", "Now") }
    if minutes < 60 { return tr("\(minutes) 分鐘後", "in \(minutes) min") }
    let h = minutes / 60, m = minutes % 60
    return m == 0
        ? tr("\(h) 小時後", "in \(h) h")
        : tr("\(h) 小時 \(m) 分後", "in \(h) h \(m) min")
}

extension Date {
    var clockText: String { clockString(fromMinutes: campusMinutesOfDay) }

    func formattedDay(language: ResolvedLanguage = currentLanguage) -> String {
        let f = DateFormatter()
        f.locale = language.locale
        f.timeZone = AppConstants.campusTimeZone
        f.setLocalizedDateFormatFromTemplate(language == .zh ? "MMMdEEE" : "EEE MMM d")
        return f.string(from: self)
    }
}
