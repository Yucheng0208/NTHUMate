import SwiftUI

// MARK: - Search

struct CourseSearchSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Course] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.secondary) }
                ForEach(results) { course in
                    Button { model.toggle(course) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.name(model.language)).font(.body.weight(.medium))
                                Text("\(course.code) · \(course.teachers(model.language))")
                                    .font(.caption).foregroundStyle(.secondary)
                                if course.hasTimes {
                                    Text("\(course.timeSummary)  \(course.venues.first ?? "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: model.isSelected(course) ? "checkmark.circle.fill" : "plus.circle")
                                .font(.title3)
                                .foregroundStyle(model.isSelected(course) ? model.theme.accent : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            }
            .overlay {
                if results.isEmpty && !loading && error == nil {
                    Text(query.isEmpty ? tr("輸入課名、老師或科號", "Search by name, teacher or course number")
                                       : tr("找不到課程", "No courses found"))
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: tr("搜尋 \(model.currentSemester?.shortName ?? "") 課程", "Search \(model.currentSemester?.shortName ?? "") courses"))
            .task(id: query) {
                let text = query.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { results = []; return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                loading = true
                defer { loading = false }
                do { results = try await model.search(text); error = nil }
                catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
            .navigationTitle(tr("搜尋課程", "Search courses"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { dismiss() } } }
        }
        .frame(minWidth: 420, minHeight: 500)
    }
}

// MARK: - Import

struct ImportSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var working = false
    @State private var result: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 120).font(.callout.monospaced())
                } header: {
                    Text(tr("分享連結或科號", "Share link or course IDs"))
                } footer: {
                    Text(tr("在 NTHUMods 網頁版「課表 → 分享 / 行事曆訂閱」複製連結貼上，或每行輸入一個科號（例如 11510CS  135700）。",
                            "Paste the share or calendar link from the NTHUMods website, or one course ID per line (e.g. 11510CS  135700)."))
                }
                if let result { Text(result) }
            }
            .navigationTitle(tr("匯入課表", "Import"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("匯入", "Import")) {
                        working = true
                        Task {
                            let n = await model.importCourses(from: text)
                            working = false
                            if n > 0 { dismiss() } else { result = tr("沒有匯入任何課程", "Nothing was imported") }
                        }
                    }
                    .disabled(text.isEmpty || working)
                }
            }
        }
        .frame(minWidth: 420, minHeight: 360)
    }
}

// MARK: - Entry detail

struct EntryDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let entry: TimetableEntry
    @State private var editing = false

    private var course: Course? { model.courseCache[entry.sourceID] }
    private var customItem: CustomTimetableItem? { model.customItems.first { $0.id == entry.sourceID } }

    var body: some View {
        NavigationStack {
            Form {
                if let course {
                    Section {
                        NavigationLink {
                            CourseDetailView(rawID: course.rawID, fallback: course)
                        } label: {
                            Label(tr("完整課程資訊（大綱、成績統計、PTT）", "Full course info (syllabus, grades, PTT)"), systemImage: "book")
                        }
                        LabeledContent(tr("科號", "Course"), value: course.code)
                        LabeledContent(tr("教師", "Teacher"), value: course.teachers(model.language))
                        LabeledContent(tr("學分", "Credits"), value: course.creditsText)
                        LabeledContent(tr("授課語言", "Language"), value: course.language == "英" ? "English" : tr("中文", "Chinese"))
                    }
                    Section(tr("上課時間", "Schedule")) {
                        ForEach(TimetableBuilder.slots(for: course), id: \.self) { slot in
                            let first = model.settings.period(code: slot.codes.first ?? "")
                            let last = model.settings.period(code: slot.codes.last ?? "")
                            LabeledContent {
                                HStack(spacing: 6) {
                                    Text(slot.venue)
                                    if let b = CampusMapData.shared?.building(forVenue: slot.venue) {
                                        Button {
                                            if let url = URL(string: "nthumate://map?venue=\(slot.venue.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                                                NSWorkspace.shared.open(url)
                                            }
                                            dismiss()
                                        } label: { Image(systemName: "map") }
                                        .buttonStyle(.borderless)
                                        .help(tr("在地圖上顯示 \(b.name())（\(b.coordinateText)）", "Show \(b.name()) on map (\(b.coordinateText))"))
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text("\(DayNames.long(slot.day)) \(slot.codes.map { $0.uppercased() }.joined(separator: ","))")
                                    if let first, let last {
                                        Text("\(clockString(fromMinutes: first.start))–\(clockString(fromMinutes: last.end))")
                                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                } else if let item = customItem {
                    Section {
                        LabeledContent(tr("時間", "Time"), value: item.date.map { "\($0.formattedDay(language: model.language)) \(entry.timeText)" }
                                       ?? "\(DayNames.long(item.day)) \(entry.timeText)")
                        if let link = item.link, let url = URL(string: link) {
                            Link(destination: url) { Label(tr("打開演講公告", "Open announcement"), systemImage: "safari") }
                        }
                        if !item.location.isEmpty { LabeledContent(tr("地點", "Location"), value: item.location) }
                        if !item.note.isEmpty { Text(item.note) }
                    }
                }

                Section(tr("顏色", "Color")) {
                    ColorPicker(tr("自訂顏色", "Custom color"), selection: Binding(
                        get: { Color(hex: model.theme.courseHex(id: entry.sourceID, index: entry.colorIndex)) },
                        set: { model.setColor($0.hexString, for: entry.sourceID) }
                    ), supportsOpacity: false)
                    PaletteSwatches(colors: model.settings.palette) { model.setColor($0, for: entry.sourceID) }
                    if model.settings.courseColors[entry.sourceID] != nil {
                        Button(tr("使用配色主題的顏色", "Use palette color")) { model.setColor(nil, for: entry.sourceID) }
                    }
                }

                Section {
                    if customItem != nil {
                        Button(tr("編輯", "Edit")) { editing = true }
                    }
                    Button(tr("從課表移除", "Remove from timetable"), role: .destructive) {
                        if customItem != nil { model.deleteCustomItem(entry.sourceID) } else { model.remove(courseID: entry.sourceID) }
                        dismiss()
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(entry.title)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { dismiss() } } }
            .sheet(isPresented: $editing) { CustomItemEditor(item: customItem) }
        }
        .frame(minWidth: 420, minHeight: 480)
    }
}

struct PaletteSwatches: View {
    let colors: [String]
    var onPick: (String) -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(colors, id: \.self) { hex in
                Circle().fill(model.theme.color(hex)).frame(width: 26, height: 26)
                    .onTapGesture { onPick(hex) }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Custom item editor

struct CustomItemEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: CustomTimetableItem?

    @State private var title = ""
    @State private var location = ""
    @State private var note = ""
    @State private var day = 0
    @State private var start = Date()
    @State private var end = Date()
    @State private var allSemesters = false
    @State private var usePeriods = true
    @State private var fromPeriod = "1"
    @State private var toPeriod = "1"
    @State private var oneOff = false
    @State private var showInSchedule = false
    @State private var date = Date()

    /// Editing something already in the timetable (vs. a prefilled new item such as a talk).
    private var isExisting: Bool { item.map { i in model.customItems.contains { $0.id == i.id } } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("名稱", "Title"), text: $title)
                    TextField(tr("地點", "Location"), text: $location)
                    TextField(tr("備註", "Note"), text: $note)
                }
                Section(tr("時間", "Time")) {
                    Toggle(tr("只有一天（單次行程）", "One day only"), isOn: $oneOff)
                    if oneOff {
                        DatePicker(tr("日期", "Date"), selection: $date, displayedComponents: .date)
                    } else {
                        Picker(tr("星期", "Day"), selection: $day) {
                            ForEach(0..<7, id: \.self) { Text(DayNames.long($0)).tag($0) }
                        }
                    }
                    Toggle(tr("依節次", "Use periods"), isOn: $usePeriods)
                    if usePeriods {
                        Picker(tr("從", "From"), selection: $fromPeriod) {
                            ForEach(model.settings.periods) { Text("\($0.label)  \($0.rangeText)").tag($0.code) }
                        }
                        Picker(tr("到", "To"), selection: $toPeriod) {
                            ForEach(model.settings.periods) { Text("\($0.label)  \($0.rangeText)").tag($0.code) }
                        }
                    } else {
                        DatePicker(tr("開始", "Start"), selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker(tr("結束", "End"), selection: $end, displayedComponents: .hourAndMinute)
                    }
                    if !oneOff {
                        Toggle(tr("套用到所有學期", "Show in every semester"), isOn: $allSemesters)
                    }
                    Toggle(tr("也顯示在行事曆", "Also show in Schedule"), isOn: $showInSchedule)
                        .help(tr("例如每週的 Group Meeting：會出現在行事曆的每一週。", "E.g. a weekly Group Meeting: it appears in Schedule every week."))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isExisting ? tr("編輯行程", "Edit item") : tr("新增自訂行程", "New item"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("儲存", "Save")) { save(); dismiss() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
        .frame(minWidth: 420, minHeight: 480)
    }

    private func load() {
        let base = Date().campusStartOfDay
        guard let item else {
            start = base.addingTimeInterval(8 * 3600); end = base.addingTimeInterval(9 * 3600)
            return
        }
        title = item.title; location = item.location; note = item.note; day = item.day
        allSemesters = item.semester == nil
        if let d = item.date { oneOff = true; date = d }
        showInSchedule = item.showInSchedule == true
        start = base.addingTimeInterval(TimeInterval(item.start * 60))
        end = base.addingTimeInterval(TimeInterval(item.end * 60))
        if let f = model.settings.periods.first(where: { $0.start == item.start }),
           let t = model.settings.periods.first(where: { $0.end == item.end }) {
            fromPeriod = f.code; toPeriod = t.code
        } else { usePeriods = false }
    }

    private func save() {
        var s = start.campusMinutesOfDay, e = end.campusMinutesOfDay
        if usePeriods, let f = model.settings.period(code: fromPeriod), let t = model.settings.period(code: toPeriod) {
            s = min(f.start, t.start); e = max(f.end, t.end)
        }
        if e <= s { e = s + 50 }
        var new = item ?? CustomTimetableItem(title: title, day: day, start: s, end: e)
        new.title = title.trimmingCharacters(in: .whitespaces)
        new.location = location; new.note = note; new.day = day; new.start = s; new.end = e
        new.showInSchedule = showInSchedule ? true : nil
        if oneOff {
            let d = date.campusStartOfDay
            new.date = d; new.day = d.campusWeekdayIndex; new.semester = nil
        } else {
            new.date = nil
            new.semester = allSemesters ? nil : model.semesterID
        }
        model.upsert(new)
    }
}
