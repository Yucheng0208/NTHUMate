import Foundation
import UserNotifications

/// 即將上課／即將下課 banners in the top-right corner of the screen.
///
/// One weekly-repeating notification per class block and event type, so the schedule keeps
/// working even when the app is closed. Rebuilt whenever the timetable or settings change.
@MainActor
final class ClassNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ClassNotifier()
    private let center = UNUserNotificationCenter.current()
    private let prefix = "class."

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks for permission. Returns whether banners are allowed.
    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func reschedule(entries: [TimetableEntry], settings: AppSettings) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard settings.notifyClassStart || settings.notifyClassEnd, !entries.isEmpty else { return }
        var allowed = await authorizationStatus() == .authorized
        if !allowed { allowed = await requestAuthorization() }
        guard allowed else { return }

        let lang = settings.language.resolved
        var requests: [UNNotificationRequest] = []
        for entry in entries {
            let sameDay = entries.filter { $0.day == entry.day && ($0.date == nil || $0.date == entry.date) }.sorted { $0.start < $1.start }
            if let date = entry.date, date.campusDate(atMinutes: entry.end) < .now { continue }
            let next = sameDay.first { $0.start >= entry.end }

            if settings.notifyClassStart {
                for lead in settings.startReminderSeconds {
                    let content = UNMutableNotificationContent()
                    let when = Self.leadText(lead, lang)
                    if entry.date != nil {
                        content.title = lead == 0
                            ? tr("開始了：\(entry.title)", "Starting now: \(entry.title)", lang)
                            : tr("\(when)後開始：\(entry.title)", "Starts in \(when): \(entry.title)", lang)
                    } else {
                        content.title = lead == 0
                            ? tr("上課了：\(entry.title)", "Class starting: \(entry.title)", lang)
                            : tr("\(when)後上課：\(entry.title)", "Class in \(when): \(entry.title)", lang)
                    }
                    content.body = [entry.timeText, entry.location].filter { !$0.isEmpty }.joined(separator: " · ")
                    content.sound = .default
                    content.threadIdentifier = "class"
                    requests += request("start\(lead)", entry, seconds: entry.start * 60 - lead, content: content)
                }
            }
            if settings.notifyClassEnd && entry.date == nil {
                for lead in settings.endReminderSeconds {
                    let content = UNMutableNotificationContent()
                    let when = Self.leadText(lead, lang)
                    content.title = lead == 0
                        ? tr("下課了：\(entry.title)", "Class over: \(entry.title)", lang)
                        : tr("\(when)後下課：\(entry.title)", "Class ends in \(when): \(entry.title)", lang)
                    if let next {
                        content.body = tr("下一堂 \(clockString(fromMinutes: next.start)) \(next.title)", "Next \(clockString(fromMinutes: next.start)) \(next.title)", lang)
                            + (next.location.isEmpty ? "" : " · \(next.location)")
                    } else {
                        content.body = tr("今天的課到這裡結束", "That's your last class today", lang)
                    }
                    content.sound = .default
                    content.threadIdentifier = "class"
                    requests += request("end\(lead)", entry, seconds: entry.end * 60 - lead, content: content)
                }
            }
        }
        // macOS keeps at most 64 pending notifications per app: schedule the soonest ones.
        let now = Date()
        let soonest = requests
            .map { r in (r, (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture) }
            .filter { $0.1 > now }
            .sorted { $0.1 < $1.1 }
            .prefix(64)
        for (r, _) in soonest { try? await center.add(r) }
    }

    /// "30 秒", "5 分鐘", "1 分 30 秒" / "30 sec", "5 min", "1 min 30 sec".
    static func leadText(_ seconds: Int, _ lang: ResolvedLanguage = currentLanguage) -> String {
        let m = seconds / 60, s = seconds % 60
        if m == 0 { return tr("\(s) 秒", "\(s) sec", lang) }
        if s == 0 { return tr("\(m) 分鐘", "\(m) min", lang) }
        return tr("\(m) 分 \(s) 秒", "\(m) min \(s) sec", lang)
    }

    /// `seconds` is seconds after midnight of the entry's day (negative = the day before).
    private func request(_ kind: String, _ entry: TimetableEntry, seconds: Int, content: UNMutableNotificationContent) -> [UNNotificationRequest] {
        let id = "\(prefix)\(kind).\(entry.id)"
        if let date = entry.date {
            // One-off item: fire once on its date.
            let fire = date.addingTimeInterval(TimeInterval(seconds))
            guard fire > .now else { return [] }
            var comps = AppConstants.campusCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            comps.calendar = AppConstants.campusCalendar
            comps.timeZone = AppConstants.campusTimeZone
            return [UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))]
        }
        var day = entry.day
        var t = seconds
        if t < 0 { t += 86_400; day = (day + 6) % 7 }
        var comps = DateComponents()
        comps.calendar = AppConstants.campusCalendar
        comps.timeZone = AppConstants.campusTimeZone
        comps.weekday = (day + 1) % 7 + 1   // 0=Mon → 2, 6=Sun → 1
        comps.hour = t / 3600
        comps.minute = (t % 3600) / 60
        comps.second = t % 60
        return [UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true))]
    }

    /// Show banners even while NTHUMate is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// Sends a one-off test banner a few seconds from now.
    func sendTest(settings: AppSettings) async {
        guard await requestAuthorization() else { return }
        let content = UNMutableNotificationContent()
        let lead = Self.leadText(settings.startReminderSeconds.first ?? 600, settings.language.resolved)
        content.title = tr("\(lead)後上課：測試課程", "Class in \(lead): Test course", settings.language.resolved)
        content.body = "10:10–12:00 · 台達館 105"
        content.sound = .default
        let r = UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
        try? await center.add(r)
    }
}
