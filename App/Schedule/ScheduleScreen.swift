import SwiftUI

/// 學校行事曆, the user's own events and imported Mac calendars, as a list or a month grid.
struct ScheduleScreen: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("schedule.mode") private var mode = Mode.list
    @State private var filter = Filter.all
    @State private var showPast = false
    @State private var query = ""
    @State private var editing: SchoolEvent?
    @State private var creating = false
    /// A timetable item (Group Meeting…) opened from 行事曆.
    @State private var editingItem: CustomTimetableItem?
    @State private var pickingCalendars = false
    @State private var month = Date().campusStartOfDay
    @State private var selectedDay = Date().campusStartOfDay

    enum Mode: String { case list, month }
    enum Filter: String, CaseIterable { case all, school, mine, local }

    /// Events matching the filter and search, ignoring the "show past" setting.
    private var filtered: [SchoolEvent] {
        var list: [SchoolEvent]
        switch filter {
        case .all: list = model.allEvents
        case .school: list = model.visibleSchoolEvents
        case .mine: list = model.customEvents + model.timetableEvents
        case .local: list = model.localEvents
        }
        if !query.isEmpty {
            list = list.filter { $0.titleZh.localizedCaseInsensitiveContains(query) || $0.titleEn.localizedCaseInsensitiveContains(query) }
        }
        return list.sorted { ($0.startDate, $0.startMinutes ?? -1) < ($1.startDate, $1.startMinutes ?? -1) }
    }

    private var events: [SchoolEvent] { showPast ? filtered : SchoolEvent.upcoming(filtered) }

    private var grouped: [(key: String, events: [SchoolEvent])] {
        let f = DateFormatter()
        f.locale = model.language.locale
        f.timeZone = AppConstants.campusTimeZone
        f.setLocalizedDateFormatFromTemplate("yMMMM")
        var order: [String] = []
        var dict: [String: [SchoolEvent]] = [:]
        for e in events {
            let k = f.string(from: e.startDate)
            if dict[k] == nil { order.append(k) }
            dict[k, default: []].append(e)
        }
        return order.map { ($0, dict[$0]!) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if mode == .list { listView } else { monthView }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    Picker("", selection: $mode) {
                        Label(tr("條列", "List"), systemImage: "list.bullet").tag(Mode.list)
                        Label(tr("月曆", "Month"), systemImage: "calendar").tag(Mode.month)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Picker("", selection: $filter) {
                        Text(tr("全部", "All")).tag(Filter.all)
                        Text(tr("學校", "School")).tag(Filter.school)
                        Text(tr("我的", "Mine")).tag(Filter.mine)
                        Text(tr("Mac 行事曆", "Mac")).tag(Filter.local)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    if mode == .list {
                        Toggle(tr("顯示過去事件", "Show past"), isOn: $showPast).toggleStyle(.checkbox)
                    }
                    Spacer()
                }
            }
            .searchable(text: $query, prompt: tr("搜尋行事曆", "Search schedule"))
            .navigationTitle(tr("行事曆", "Schedule"))
            .sourceFooter(.academicCalendar, .nthumods, .eventKit, .localOnly)
            .toolbar {
                ToolbarItem {
                    Menu {
                        Button(tr("匯入 Mac 行事曆…", "Show Mac calendars…")) { pickingCalendars = true }
                        if !model.hiddenEvents.isEmpty {
                            Button(tr("還原已隱藏的 \(model.hiddenEvents.count) 個事件", "Restore \(model.hiddenEvents.count) hidden events")) {
                                model.restoreHiddenEvents()
                            }
                        }
                        Button(tr("重新整理學校行事曆", "Refresh school calendar")) { Task { await model.refreshSchoolCalendar() } }
                    } label: { Label(tr("選項", "Options"), systemImage: "ellipsis.circle") }
                    .labelStyle(.iconOnly)
                    .help(tr("選項", "Options"))
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { creating = true } label: { Label(tr("新增事件", "Add event"), systemImage: "calendar.badge.plus") }
                        Button { editingItem = .groupMeeting(semester: model.semesterID) } label: {
                            Label(tr("新增 Group Meeting（每週）", "Add Group Meeting (weekly)"), systemImage: "person.3")
                        }
                    } label: { Label(tr("新增", "Add"), systemImage: "plus") }
                    .labelStyle(.iconOnly)
                    .help(tr("新增事件或 Group Meeting", "Add event or Group Meeting"))
                }
            }
            .sheet(item: $editing) { EventEditor(event: $0) }
            .sheet(item: $editingItem) { CustomItemEditor(item: $0) }
            .sheet(isPresented: $creating) { EventEditor(event: nil) }
            .sheet(isPresented: $pickingCalendars) { LocalCalendarPicker() }
        }
    }

    // MARK: List

    private var listView: some View {
        List {
            ForEach(grouped, id: \.key) { group in
                Section(group.key) {
                    ForEach(group.events) { event in eventRow(event) }
                }
            }
        }
        .overlay {
            if events.isEmpty {
                ContentUnavailableView(tr("沒有事件", "No events"), systemImage: "calendar",
                                       description: Text(filter == .local && model.localEvents.isEmpty
                                                         ? tr("從右上角「選項 → 匯入 Mac 行事曆」選擇要顯示的行事曆", "Choose calendars from Options → Show Mac calendars")
                                                         : (model.scheduleError ?? tr("按 + 新增你自己的事件", "Press + to add your own event"))))
            }
        }
    }

    private func openEvent(_ event: SchoolEvent) {
        if let id = event.timetableItemID { editingItem = model.customItems.first { $0.id == id } }
        else if event.isCustom { editing = event }
    }

    private func eventRow(_ event: SchoolEvent) -> some View {
        EventRow(event: event)
            .contentShape(Rectangle())
            .onTapGesture { openEvent(event) }
            .contextMenu {
                if let id = event.timetableItemID, let item = model.customItems.first(where: { $0.id == id }) {
                    Button(tr("編輯（每次都會改）", "Edit (all occurrences)")) { editingItem = item }
                    Button(tr("從課表與行事曆移除", "Remove from timetable and schedule"), role: .destructive) { model.deleteCustomItem(id) }
                } else if event.isCustom {
                    Button(tr("編輯", "Edit")) { editing = event }
                    Button(tr("刪除", "Delete"), role: .destructive) { model.deleteEvent(event) }
                } else {
                    if !event.isLocal { Button(tr("隱藏此事件", "Hide event")) { model.deleteEvent(event) } }
                    Button(tr("複製為我的事件", "Copy to my events")) {
                        var copy = event
                        copy.id = UUID().uuidString
                        copy.localCalendarID = nil
                        editing = copy
                    }
                }
            }
    }

    // MARK: Month

    private var monthView: some View {
        let dayEvents = filtered.filter { $0.covers(selectedDay) }
        return HStack(spacing: 0) {
            MonthGrid(month: $month, selectedDay: $selectedDay, events: filtered)
                .padding(12)
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            List {
                Section(selectedDay.formattedDay(language: model.language)) {
                    if dayEvents.isEmpty { Text(tr("這天沒有事件", "Nothing on this day")).foregroundStyle(.secondary) }
                    ForEach(dayEvents) { eventRow($0) }
                }
            }
            .frame(width: 280)
        }
    }
}

/// Month calendar (Monday first). Seven equal columns and six equal rows that fill the
/// available space; each cell shows as many event chips as fit, then "+N".
struct MonthGrid: View {
    @EnvironmentObject private var model: AppModel
    @Binding var month: Date
    @Binding var selectedDay: Date
    let events: [SchoolEvent]

    private var cal: Calendar { AppConstants.campusCalendar }
    private let spacing: CGFloat = 4

    private var monthStart: Date {
        cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
    }

    /// 42 days covering the month, starting on Monday.
    private var days: [Date] {
        let lead = monthStart.campusWeekdayIndex
        let first = cal.date(byAdding: .day, value: -lead, to: monthStart) ?? monthStart
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: first) }
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            HStack(spacing: spacing) {
                ForEach(0..<7, id: \.self) { i in
                    Text(DayNames.short(i)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            GeometryReader { geo in
                let cellW = (geo.size.width - spacing * 6) / 7
                let cellH = max(52, (geo.size.height - spacing * 5) / 6)
                let list = days
                VStack(spacing: spacing) {
                    ForEach(0..<6, id: \.self) { row in
                        HStack(spacing: spacing) {
                            ForEach(0..<7, id: \.self) { col in
                                cell(list[row * 7 + col], width: cellW, height: cellH)
                            }
                        }
                    }
                }
            }
            .frame(minHeight: 6 * 52 + 5 * spacing)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless).help(tr("上個月", "Previous month"))
            Text(monthStart.formatted(.dateTime.year().month(.wide).locale(model.language.locale)))
                .font(.title3.weight(.semibold)).lineLimit(1).fixedSize()
            Button { shift(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless).help(tr("下個月", "Next month"))
            Spacer()
            Button(tr("今天", "Today")) { month = Date().campusStartOfDay; selectedDay = Date().campusStartOfDay }
                .fixedSize()
        }
    }

    private func shift(_ n: Int) {
        if let d = cal.date(byAdding: .month, value: n, to: monthStart) { month = d }
    }

    private func color(for e: SchoolEvent) -> Color {
        if e.hasOwnColor { return model.theme.color(e.colorHex ?? model.settings.resolvedAccentHex) }
        return model.theme.accent.opacity(0.6)
    }

    private func cell(_ day: Date, width: CGFloat, height: CGFloat) -> some View {
        let inMonth = cal.isDate(day, equalTo: monthStart, toGranularity: .month)
        let isToday = cal.isDateInToday(day)
        let isSelected = cal.isDate(day, inSameDayAs: selectedDay)
        let list = events.filter { $0.covers(day) }
        // Day label ~18pt, each chip ~15pt.
        let fit = max(0, Int((height - 8 - 18) / 15))
        let shown = list.count > fit ? max(0, fit - 1) : list.count
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(cal.component(.day, from: day))")
                .font(.caption.weight(isToday ? .bold : .regular)).monospacedDigit()
                .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.6)))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(isToday ? model.theme.accent : .clear, in: Capsule())
                .frame(height: 16)
            ForEach(list.prefix(shown)) { e in
                Text(e.title(model.language))
                    .font(.system(size: 10)).lineLimit(1).truncationMode(.tail)
                    .padding(.horizontal, 3)
                    .frame(width: max(0, width - 8), height: 13, alignment: .leading)
                    .foregroundStyle(.white)
                    .background(color(for: e), in: RoundedRectangle(cornerRadius: 3))
            }
            if list.count > shown {
                Text("+\(list.count - shown)").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(height: 11)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(width: width, height: height, alignment: .topLeading)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? model.theme.accent.opacity(0.12) : Color.secondary.opacity(inMonth ? 0.06 : 0.02)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? model.theme.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { selectedDay = day }
        .help(list.map { $0.title(model.language) }.joined(separator: "\n"))
    }
}

struct EventRow: View {
    @EnvironmentObject private var model: AppModel
    let event: SchoolEvent

    var body: some View {
        let isToday = event.covers(.now)
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(event.startDate.formatted(.dateTime.day().locale(model.language.locale)))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Text(DayNames.short(event.startDate.campusWeekdayIndex)).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 40)
            .foregroundStyle(isToday ? model.theme.accent : .primary)

            RoundedRectangle(cornerRadius: 2)
                .fill(event.hasOwnColor ? model.theme.color(event.colorHex ?? model.settings.resolvedAccentHex) : Color.secondary.opacity(0.4))
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title(model.language)).font(.body)
                HStack(spacing: 6) {
                    if event.isMultiDay {
                        Text("\(event.startDate.formattedDay(language: model.language)) – \(event.endDate.formattedDay(language: model.language))")
                    }
                    if let m = event.startMinutes { Text(clockString(fromMinutes: m)) }
                    if event.timetableItemID != nil { Text(tr("課表", "Timetable")).padding(.horizontal, 5).background(Color.secondary.opacity(0.15), in: Capsule()) }
                    if event.isCustom { Text(tr("我的", "Mine")).padding(.horizontal, 5).background(Color.secondary.opacity(0.15), in: Capsule()) }
                    if let cal = event.localCalendarName { Text(cal).padding(.horizontal, 5).background(Color.secondary.opacity(0.15), in: Capsule()) }
                    if isToday { Text(tr("今天", "Today")).foregroundStyle(model.theme.accent) }
                }
                .font(.caption).foregroundStyle(.secondary)
                if !event.note.isEmpty { Text(event.note).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 3)
    }
}

struct EventEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let event: SchoolEvent?

    @State private var title = ""
    @State private var note = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var multiDay = false
    @State private var hasTime = false
    @State private var time = Date()
    @State private var color = Color.accentColor

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("名稱", "Title"), text: $title)
                TextField(tr("備註", "Note"), text: $note)
                DatePicker(tr("日期", "Date"), selection: $start, displayedComponents: .date)
                Toggle(tr("多天", "Multiple days"), isOn: $multiDay)
                if multiDay { DatePicker(tr("結束日期", "End date"), selection: $end, in: start..., displayedComponents: .date) }
                Toggle(tr("指定時間", "Set time"), isOn: $hasTime)
                if hasTime { DatePicker(tr("時間", "Time"), selection: $time, displayedComponents: .hourAndMinute) }
                ColorPicker(tr("顏色", "Color"), selection: $color, supportsOpacity: false)
                if let event, event.isCustom, model.customEvents.contains(where: { $0.id == event.id }) {
                    Button(tr("刪除事件", "Delete event"), role: .destructive) { model.deleteEvent(event); dismiss() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(event == nil ? tr("新增事件", "New event") : tr("編輯事件", "Edit event"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("儲存", "Save")) { save(); dismiss() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                color = model.theme.color(model.settings.resolvedAccentHex)
                guard let event else { return }
                title = event.title(model.language); note = event.note
                start = event.startDate; end = event.endDate; multiDay = event.isMultiDay
                if let m = event.startMinutes { hasTime = true; time = event.startDate.campusDate(atMinutes: m) }
                if let hex = event.colorHex { color = Color(hex: hex) }
            }
        }
        .frame(minWidth: 420, minHeight: 420)
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        let s = SchoolEvent.dayString(start)
        let e = multiDay ? SchoolEvent.dayString(max(end, start)) : s
        model.upsert(event: SchoolEvent(
            id: event?.id ?? UUID().uuidString, titleZh: t, titleEn: t, startDay: s, endDay: e,
            isCustom: true, colorHex: color.hexString, note: note,
            startMinutes: hasTime ? time.campusMinutesOfDay : nil))
    }
}
