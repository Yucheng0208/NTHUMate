import EventKit
import SwiftUI

/// Reads the Mac's Calendar app (iCloud, Google, Exchange… whatever is set up in Calendar.app).
/// Read-only: NTHU Mate never creates or edits events there.
@MainActor
final class LocalCalendarStore: ObservableObject {
    static let shared = LocalCalendarStore()

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let source: String
        let colorHex: String
    }

    private let store = EKEventStore()
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published var selectedIDs: Set<String> {
        didSet { AppConstants.defaults.set(Array(selectedIDs), forKey: "schedule.localCalendars.v1") }
    }

    private init() {
        selectedIDs = Set(AppConstants.defaults.stringArray(forKey: "schedule.localCalendars.v1") ?? [])
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            Task { @MainActor in NotificationCenter.default.post(name: .localCalendarsChanged, object: nil) }
        }
    }

    var isAuthorized: Bool { status == .fullAccess }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {}
        status = EKEventStore.authorizationStatus(for: .event)
        loadCalendars()
    }

    func loadCalendars() {
        guard isAuthorized else { calendars = []; return }
        calendars = store.calendars(for: .event).map { cal in
            CalendarInfo(id: cal.calendarIdentifier, title: cal.title, source: cal.source.title,
                         colorHex: Color(cgColor: cal.cgColor).hexString)
        }
        .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    /// Events from selected calendars, from 2 months ago to 10 months ahead.
    func events() -> [SchoolEvent] {
        guard isAuthorized, !selectedIDs.isEmpty else { return [] }
        let cals = store.calendars(for: .event).filter { selectedIDs.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        let cal = AppConstants.campusCalendar
        let start = cal.date(byAdding: .month, value: -2, to: .now) ?? .now
        let end = cal.date(byAdding: .month, value: 10, to: .now) ?? .now
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: cals)
        return store.events(matching: predicate).compactMap { e -> SchoolEvent? in
            guard let startDate = e.startDate else { return nil }
            let endDate = e.endDate ?? startDate
            // All-day events end at midnight of the following day.
            let last = e.isAllDay ? endDate.addingTimeInterval(-1) : endDate
            let title = e.title ?? ""
            return SchoolEvent(
                id: "local:\(e.calendarItemIdentifier):\(startDate.timeIntervalSince1970)",
                titleZh: title, titleEn: title,
                startDay: SchoolEvent.dayString(startDate), endDay: SchoolEvent.dayString(max(last, startDate)),
                isCustom: false, colorHex: Color(cgColor: e.calendar.cgColor).hexString,
                note: e.location ?? "", startMinutes: e.isAllDay ? nil : startDate.campusMinutesOfDay,
                localCalendarID: e.calendar.calendarIdentifier, localCalendarName: e.calendar.title)
        }
    }
}

extension Notification.Name {
    static let localCalendarsChanged = Notification.Name("NTHUMateLocalCalendarsChanged")
}

/// Lets the user grant access and pick which Mac calendars to show.
struct LocalCalendarPicker: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var store = LocalCalendarStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if !store.isAuthorized {
                    Section {
                        Text(tr("NTHU Mate 會讀取你在「行事曆」App 中選擇的行事曆（iCloud、Google、Exchange 等），顯示在行事曆頁面與桌面小工具。只會讀取，不會修改或上傳。",
                                "NTHU Mate reads the calendars you choose from the Calendar app (iCloud, Google, Exchange…) and shows them in Schedule and widgets. Read-only; nothing is changed or uploaded."))
                            .font(.callout)
                        if store.status == .denied || store.status == .restricted {
                            Text(tr("已拒絕存取。請到「系統設定 → 隱私權與安全性 → 行事曆」允許 NTHU Mate。",
                                    "Access denied. Allow NTHU Mate in System Settings → Privacy & Security → Calendars."))
                                .foregroundStyle(.orange)
                            Button(tr("開啟系統設定", "Open System Settings")) {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                            }
                        } else {
                            Button(tr("允許讀取行事曆", "Allow calendar access")) { Task { await store.requestAccess(); model.refreshLocalEvents() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    ForEach(Dictionary(grouping: store.calendars, by: \.source).sorted { $0.key < $1.key }, id: \.key) { source, list in
                        Section(source) {
                            ForEach(list) { c in
                                Toggle(isOn: Binding(
                                    get: { store.selectedIDs.contains(c.id) },
                                    set: { on in
                                        if on { store.selectedIDs.insert(c.id) } else { store.selectedIDs.remove(c.id) }
                                        model.refreshLocalEvents()
                                    })) {
                                    HStack {
                                        Circle().fill(Color(hex: c.colorHex)).frame(width: 10, height: 10)
                                        Text(c.title)
                                    }
                                }
                            }
                        }
                    }
                    if store.calendars.isEmpty { Text(tr("找不到行事曆", "No calendars found")).foregroundStyle(.secondary) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(tr("匯入 Mac 行事曆", "Mac Calendars"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { dismiss() } } }
            .onAppear { store.loadCalendars() }
        }
        .frame(minWidth: 420, minHeight: 460)
    }
}
