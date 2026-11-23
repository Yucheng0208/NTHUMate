import SwiftUI
import UserNotifications

/// A library space the user has booked in the library system, recorded here to track the remaining time.
struct LibraryBooking: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var space: String
    var start: Date
    var minutes: Int

    var end: Date { start.addingTimeInterval(TimeInterval(minutes * 60)) }
    func isActive(at now: Date = .now) -> Bool { now < end }
    func remaining(at now: Date = .now) -> TimeInterval { max(0, end.timeIntervalSince(now)) }
    func progress(at now: Date = .now) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }

    static func remainingText(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded(.up))
        if m >= 60 {
            let h = m / 60, r = m % 60
            return r == 0 ? tr("剩 \(h) 小時", "\(h) h left") : tr("剩 \(h) 小時 \(r) 分", "\(h) h \(r) min left")
        }
        return tr("剩 \(m) 分鐘", "\(m) min left")
    }
}

@MainActor
final class LibraryBookingStore: ObservableObject {
    static let shared = LibraryBookingStore()
    private let key = "library.bookings.v1"

    @Published private(set) var bookings: [LibraryBooking] = []

    private init() {
        if let data = AppConstants.defaults.data(forKey: key),
           let list = try? JSONDecoder().decode([LibraryBooking].self, from: data) {
            bookings = list.filter { $0.end > Date().addingTimeInterval(-3600) }   // drop old ones
        }
    }

    /// The booking in progress (or starting soonest).
    var current: LibraryBooking? {
        bookings.filter { $0.isActive() }.sorted { $0.start < $1.start }.first
    }

    func save(_ b: LibraryBooking) {
        if let i = bookings.firstIndex(where: { $0.id == b.id }) { bookings[i] = b } else { bookings.append(b) }
        persist()
        schedule(b)
    }

    func extend(_ b: LibraryBooking, minutes: Int) {
        var copy = b
        copy.minutes += minutes
        save(copy)
    }

    func finish(_ b: LibraryBooking) {
        bookings.removeAll { $0.id == b.id }
        persist()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["lib.\(b.id).soon", "lib.\(b.id).end"])
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(bookings) { AppConstants.defaults.set(data, forKey: key) }
    }

    /// Reminders 10 minutes before the end and at the end.
    private func schedule(_ b: LibraryBooking) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["lib.\(b.id).soon", "lib.\(b.id).end"])
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            func add(_ id: String, at date: Date, title: String, body: String) async {
                let wait = date.timeIntervalSinceNow
                guard wait > 1 else { return }
                let c = UNMutableNotificationContent()
                c.title = title; c.body = body; c.sound = .default
                try? await center.add(UNNotificationRequest(identifier: id, content: c,
                                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
            let endText = b.end.formatted(date: .omitted, time: .shortened)
            await add("lib.\(b.id).soon", at: b.end.addingTimeInterval(-600),
                      title: tr("圖書館預約剩 10 分鐘", "Library booking ends in 10 min"),
                      body: tr("\(b.space) 將在 \(endText) 結束", "\(b.space) ends at \(endText)"))
            await add("lib.\(b.id).end", at: b.end,
                      title: tr("圖書館預約時間到了", "Library booking has ended"),
                      body: tr("\(b.space) 的預約已結束", "Your \(b.space) booking has ended"))
        }
    }
}

/// Countdown card for the current booking, plus the button to record one.
struct LibraryBookingCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var store = LibraryBookingStore.shared
    @State private var editing: LibraryBooking?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            if let b = store.current {
                active(b, now: ctx.date)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "timer").font(.title2).foregroundStyle(model.theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("我的圖書館預約", "My library booking")).font(.headline)
                        Text(tr("在圖書館系統預約後，記錄在這裡就能看到剩餘時間並收到提醒。", "After booking in the library system, record it here to see the time left and get reminders."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { editing = LibraryBooking(space: "", start: roundedNow(), minutes: 120) } label: {
                        Label(tr("記錄我的預約", "Record booking"), systemImage: "plus")
                    }
                    Link(destination: URL(string: "https://libsms.lib.nthu.edu.tw")!) { Text(tr("前往預約系統", "Booking system")) }
                }
                .padding(14)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .sheet(item: $editing) { BookingEditor(booking: $0) }
    }

    private func roundedNow() -> Date {
        let m = Date().campusMinutesOfDay
        return Date().campusDate(atMinutes: m - m % 5)
    }

    private func active(_ b: LibraryBooking, now: Date) -> some View {
        let started = now >= b.start
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.18), lineWidth: 7)
                Circle().trim(from: 0, to: 1 - b.progress(at: now))
                    .stroke(model.theme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "timer").foregroundStyle(model.theme.accent)
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text(b.space.isEmpty ? tr("圖書館空間", "Library space") : b.space).font(.headline)
                Text(started ? LibraryBooking.remainingText(b.remaining(at: now))
                             : tr("\(b.start.formatted(date: .omitted, time: .shortened)) 開始", "Starts \(b.start.formatted(date: .omitted, time: .shortened))"))
                    .font(.title2.weight(.bold)).monospacedDigit()
                Text(tr("\(b.start.formatted(date: .omitted, time: .shortened))–\(b.end.formatted(date: .omitted, time: .shortened))・共 \(b.minutes) 分鐘",
                        "\(b.start.formatted(date: .omitted, time: .shortened))–\(b.end.formatted(date: .omitted, time: .shortened)) · \(b.minutes) min"))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Button(tr("延長 30 分鐘", "Extend 30 min")) { store.extend(b, minutes: 30) }
                HStack {
                    Button(tr("編輯", "Edit")) { editing = b }
                    Button(tr("結束", "End"), role: .destructive) { store.finish(b) }
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct BookingEditor: View {
    @EnvironmentObject private var campus: CampusModel
    @Environment(\.dismiss) private var dismiss
    @State var booking: LibraryBooking

    private let presets = [60, 90, 120, 180, 240]

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("空間", "Space")) {
                    Picker(tr("從圖書館空間選擇", "Choose a space"), selection: $booking.space) {
                        Text(tr("（自行輸入）", "(type below)")).tag("")
                        ForEach(campus.library.filter(\.isRooms)) { z in Text(z.zonename).tag(z.zonename) }
                    }
                    TextField(tr("空間名稱（如 4F-討論室 A）", "Space name (e.g. 4F Discussion Room A)"), text: $booking.space)
                }
                Section(tr("時間", "Time")) {
                    DatePicker(tr("開始時間", "Start"), selection: $booking.start, displayedComponents: [.date, .hourAndMinute])
                    Picker(tr("預約時長", "Length"), selection: $booking.minutes) {
                        ForEach(Array(Set(presets + [booking.minutes])).sorted(), id: \.self) { m in
                            Text(m % 60 == 0 ? tr("\(m / 60) 小時", "\(m / 60) h") : tr("\(m / 60) 小時 \(m % 60) 分", "\(m / 60) h \(m % 60) min")).tag(m)
                        }
                    }
                    Stepper(value: $booking.minutes, in: 15...480, step: 15) {
                        Text(tr("自訂：\(booking.minutes) 分鐘", "Custom: \(booking.minutes) min")).monospacedDigit()
                    }
                    LabeledContent(tr("結束時間", "Ends"), value: booking.end.formatted(date: .omitted, time: .shortened))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(tr("記錄圖書館預約", "Library booking"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("儲存", "Save")) { LibraryBookingStore.shared.save(booking); dismiss() }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 420)
    }
}
