import SwiftUI

struct TimetableScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var mode = Mode.week
    @State private var sheet: Sheet?

    enum Mode: String, CaseIterable { case week, agenda }

    enum Sheet: Identifiable {
        case search, importer, newItem, groupMeeting, entry(TimetableEntry)
        var id: String {
            switch self {
            case .search: return "search"
            case .importer: return "import"
            case .newItem: return "new"
            case .groupMeeting: return "groupMeeting"
            case .entry(let e): return e.id
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.entries.isEmpty {
                        NowCard()
                    } else {
                        TimelineView(.periodic(from: .now, by: 60)) { ctx in
                            let today = TimetableBuilder.entries(on: ctx.date, from: model.entries)
                            if today.isEmpty {
                                NoClassTodayCard(now: ctx.date)
                            } else if today.allSatisfy({ $0.endDate(on: ctx.date) <= ctx.date }) {
                                NoClassTodayCard(now: ctx.date, finished: true)
                            } else {
                                NowCard()
                            }
                        }
                    }
                    DepartmentTalksCard()
                    if model.entries.isEmpty {
                        emptyState
                    } else if mode == .week {
                        TimetableGridView(entries: model.entries, settings: model.settings) { sheet = .entry($0) }
                    } else {
                        AgendaList(entries: model.entries) { sheet = .entry($0) }
                    }
                    if !model.unresolvedIDs.isEmpty {
                        Label(tr("有 \(model.unresolvedIDs.count) 門課程無法載入", "\(model.unresolvedIDs.count) course(s) could not be loaded"),
                              systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if let error = model.timetableError {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                    CourseListSection { sheet = .entry($0) }
                }
                .padding()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    Picker("", selection: $model.semesterID) {
                        ForEach(model.semesters.reversed()) { s in Text(s.displayName).tag(s.id) }
                    }
                    .labelsHidden().fixedSize()
                    Picker("", selection: $mode) {
                        Label(tr("週課表", "Week"), systemImage: "square.grid.3x3").tag(Mode.week)
                        Label(tr("清單", "List"), systemImage: "list.bullet").tag(Mode.agenda)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                }
            }
            .refreshable { await model.refreshSelectedCourses() }
            .navigationTitle(model.currentSemester?.displayName ?? tr("課表", "Timetable"))
            .sourceFooter(.openCourseData, .nthumods, .localOnly)
            .toolbar { toolbar }
            .sheet(item: $sheet) { s in
                switch s {
                case .search: CourseSearchSheet()
                case .importer: ImportSheet()
                case .newItem: CustomItemEditor(item: nil)
                case .groupMeeting: CustomItemEditor(item: .groupMeeting(semester: model.semesterID))
                case .entry(let e): EntryDetailSheet(entry: e)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { sheet = .search } label: { Label(tr("搜尋課程", "Search courses"), systemImage: "magnifyingglass") }
                Button { sheet = .newItem } label: { Label(tr("新增自訂行程", "Add custom item"), systemImage: "square.and.pencil") }
                Button { sheet = .groupMeeting } label: { Label(tr("新增 Group Meeting", "Add Group Meeting"), systemImage: "person.3") }
                Button { sheet = .importer } label: { Label(tr("從 NTHUMods 匯入", "Import from NTHUMods"), systemImage: "square.and.arrow.down") }
            } label: { Label(tr("新增", "Add"), systemImage: "plus") }
            .labelStyle(.iconOnly)
            .help(tr("新增課程或行程", "Add course or item"))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.plus").font(.largeTitle).foregroundStyle(.secondary)
            Text(tr("這學期還沒有課程", "No courses this semester")).font(.headline)
            Text(tr("搜尋課程、匯入 NTHUMods 課表，或新增自訂行程。", "Search for courses, import your NTHUMods timetable, or add your own items."))
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(tr("搜尋課程", "Search courses")) { sheet = .search }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

/// "進行中 / 下一堂" summary at the top of the timetable.
struct NowCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            if let next = TimetableBuilder.currentOrNext(from: model.entries, now: ctx.date) {
                let theme = model.theme
                let hex = theme.courseHex(id: next.entry.sourceID, index: next.entry.colorIndex)
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 3).fill(theme.color(hex)).frame(width: 6)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(next.status == .ongoing ? tr("進行中", "Now") : tr("下一堂", "Up next"))
                            .font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                        Text(next.entry.title).font(.title3.weight(.semibold))
                        HStack {
                            Text(next.start.formattedDay(language: model.language))
                            Text(next.entry.timeText).monospacedDigit()
                            if !next.entry.location.isEmpty { Text(next.entry.location) }
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(next.status == .ongoing
                         ? tr("剩 \(Int(next.end.timeIntervalSince(ctx.date) / 60)) 分", "\(Int(next.end.timeIntervalSince(ctx.date) / 60)) min left")
                         : relativeMinutes(until: next.start, from: ctx.date))
                        .font(.callout.weight(.medium)).monospacedDigit()
                }
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

struct AgendaList: View {
    @EnvironmentObject private var model: AppModel
    let entries: [TimetableEntry]
    var onSelect: (TimetableEntry) -> Void

    var body: some View {
        let days = TimetableBuilder.visibleDays(for: entries, showWeekend: model.settings.showWeekend)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(days, id: \.self) { day in
                let items = entries.filter { $0.day == day }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(DayNames.long(day)).font(.headline)
                        ForEach(items) { e in
                            Button { onSelect(e) } label: { EntryRow(entry: e, theme: model.theme) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

struct CourseListSection: View {
    @EnvironmentObject private var model: AppModel
    var onSelect: (TimetableEntry) -> Void

    var body: some View {
        if !model.courses.isEmpty || !model.activeCustomItems.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("已選課程", "Selected")).font(.headline)
                    Spacer()
                    Text(tr("共 \(model.courses.count) 門・\(formatCredits(model.totalCredits)) 學分",
                            "\(model.courses.count) courses · \(formatCredits(model.totalCredits)) credits"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(model.courses.enumerated()), id: \.element.id) { i, course in
                    HStack(spacing: 10) {
                        Circle().fill(model.theme.courseColor(id: course.rawID, index: i)).frame(width: 10, height: 10)
                        VStack(alignment: .leading) {
                            Text(course.name(model.language)).font(.subheadline.weight(.medium))
                            Text("\(course.code) · \(course.teachers(model.language)) · \(course.timeSummary)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(course.creditsText).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let e = model.entries.first(where: { $0.sourceID == course.rawID }) { onSelect(e) }
                    }
                    .contextMenu {
                        Button(role: .destructive) { model.remove(courseID: course.rawID) } label: {
                            Label(tr("移除", "Remove"), systemImage: "trash")
                        }
                    }
                }
                ForEach(model.activeCustomItems.filter { ($0.date ?? .distantFuture) >= Date().campusStartOfDay }) { item in
                    HStack(spacing: 10) {
                        Image(systemName: "square.and.pencil").font(.caption).foregroundStyle(.secondary).frame(width: 10)
                        VStack(alignment: .leading) {
                            Text(item.title).font(.subheadline.weight(.medium))
                            Text("\(item.date.map { $0.formattedDay(language: model.language) } ?? DayNames.short(item.day)) \(clockString(fromMinutes: item.start))–\(clockString(fromMinutes: item.end)) \(item.location)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // One-off items outside this week aren't in `entries`; build one to show its details.
                        if let e = model.entries.first(where: { $0.sourceID == item.id })
                            ?? TimetableBuilder.entries(courses: [], custom: [item], settings: model.settings,
                                                        oneOffWindow: Date.distantPast..<Date.distantFuture).first { onSelect(e) }
                    }
                }
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

func formatCredits(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
}
