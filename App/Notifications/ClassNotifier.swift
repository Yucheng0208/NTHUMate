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
            let sameDay = entries.filter { $0.day == entry.day }.sorted { $0.start < $1.start }
            let next = sameDay.first { $0.start >= entry.end }

            if settings.notifyClassStart {
                let lead = max(0, settings.classStartLead)
                let content = UNMutableNotificationContent()
                content.title = lead == 0
                    ? tr("上課了：\(entry.title)", "Class starting: \(entry.title)", lang)
                    : tr("\(lead) 分鐘後上課：\(entry.title)", "Class in \(lead) min: \(entry.title)", lang)
                content.body = [entry.timeText, entry.location].filter { !$0.isEmpty }.joined(separator: " · ")
                content.sound = .default
                content.threadIdentifier = "class"
                requests += request("start", entry, minutes: entry.start - lead, content: content)
            }
            if settings.notifyClassEnd {
                let lead = max(0, settings.classEndLead)
                let content = UNMutableNotificationContent()
                content.title = lead == 0
                    ? tr("下課了：\(entry.title)", "Class over: \(entry.title)", lang)
                    : tr("\(lead) 分鐘後下課：\(entry.title)", "Class ends in \(lead) min: \(entry.title)", lang)
                if let next {
                    content.body = tr("下一堂 \(clockString(fromMinutes: next.start)) \(next.title)", "Next \(clockString(fromMinutes: next.start)) \(next.title)", lang)
                        + (next.location.isEmpty ? "" : " · \(next.location)")
                } else {
                    content.body = tr("今天的課到這裡結束", "That's your last class today", lang)
                }
                content.sound = .default
                content.threadIdentifier = "class"
                requests += request("end", entry, minutes: entry.end - lead, content: content)
            }
        }
        // macOS keeps at most 64 pending notifications per app.
        for r in requests.prefix(64) { try? await center.add(r) }
    }

    private func request(_ kind: String, _ entry: TimetableEntry, minutes: Int, content: UNMutableNotificationContent) -> [UNNotificationRequest] {
        var day = entry.day
        var m = minutes
        if m < 0 { m += 1440; day = (day + 6) % 7 }
        var comps = DateComponents()
        comps.calendar = AppConstants.campusCalendar
        comps.timeZone = AppConstants.campusTimeZone
        comps.weekday = (day + 1) % 7 + 1   // 0=Mon → 2, 6=Sun → 1
        comps.hour = m / 60
        comps.minute = m % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        return [UNNotificationRequest(identifier: "\(prefix)\(kind).\(entry.id)", content: content, trigger: trigger)]
    }

    /// Show banners even while NTHU Mate is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// Sends a one-off test banner a few seconds from now.
    func sendTest(settings: AppSettings) async {
        guard await requestAuthorization() else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("\(settings.classStartLead) 分鐘後上課：測試課程", "Class in \(settings.classStartLead) min: Test course", settings.language.resolved)
        content.body = "10:10–12:00 · 台達館 105"
        content.sound = .default
        let r = UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
        try? await center.add(r)
    }
}
