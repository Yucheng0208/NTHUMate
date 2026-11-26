import SwiftUI

/// Shared "my department" key: the same choice drives announcements and department talks.
let myDepartmentKey = "announcements.myDept"

/// Shown instead of the "Up next" card when there are no classes today, or once today's classes are all over.
struct NoClassTodayCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    let now: Date
    /// Today had classes and they have all ended.
    var finished = false

    var body: some View {
        let theme = model.theme
        let next = TimetableBuilder.currentOrNext(from: model.entries, now: now)
        let todaysTalks = campus.talks.filter { $0.isOn(now) && $0.isUpcoming(now) }
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: finished ? "checkmark.seal" : (now.campusWeekdayIndex >= 5 ? "sun.max" : "cup.and.saucer"))
                .font(.title2).foregroundStyle(theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(now.formattedDay(language: model.language)).font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                Text(finished ? tr("今天的課程結束了，辛苦了！", "All done for today — well done!") : tr("今天沒有課", "No classes today"))
                    .font(.title3.weight(.semibold))
                if let next {
                    Text(tr("下一堂：", "Next: ") + "\(next.start.formattedDay(language: model.language)) \(next.entry.timeText) \(next.entry.title)")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if !todaysTalks.isEmpty {
                    Text(tr("今天有 \(todaysTalks.count) 場系所演講", "\(todaysTalks.count) department talk(s) today"))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.orange)
                }
            }
            Spacer()
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Picker of academic units grouped by college (whole colleges selectable too).
struct DepartmentPicker: View {
    @EnvironmentObject private var campus: CampusModel
    @Binding var selection: String
    var title: String = tr("我的系所", "My department")

    var body: some View {
        Picker(title, selection: $selection) {
            Text(campus.departmentTree.isEmpty ? tr("載入系所中…", "Loading departments…") : tr("請選擇", "Choose…")).tag("")
            ForEach(campus.departmentTree, id: \.college) { group in
                Section(group.college) {
                    if AnnouncementSource.colleges.contains(group.college) {
                        Text(tr("\(group.college)（全院）", "\(group.college) (whole college)")).tag(group.college)
                    }
                    ForEach(group.units, id: \.self) { d in
                        Text(AnnouncementSource.split(d).unit).tag(d)
                    }
                }
            }
            // Keep a stored choice visible even before the list has loaded.
            if !selection.isEmpty && !campus.departmentTree.contains(where: { $0.college == selection || $0.units.contains(selection) }) {
                Text(AnnouncementSource.split(selection).unit).tag(selection)
            }
        }
    }
}

/// 系所演講: upcoming talks announced by the user's department.
struct DepartmentTalksCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @AppStorage(myDepartmentKey) private var myDept = ""
    @State private var showAll = false
    @State private var showPast = false
    @State private var query = ""
    /// 本學期演講門檻 (e.g. a PhD programme's minimum number of talks).
    @AppStorage("talks.semesterGoal") private var goal = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(tr("系所演講", "Department talks"), systemImage: "person.wave.2").font(.headline)
                Picker("", selection: $showPast) {
                    Text(tr("即將舉行", "Upcoming")).tag(false)
                    Text(tr("已結束", "Ended")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .disabled(myDept.isEmpty)
                .onChange(of: showPast) { _, _ in showAll = false; query = "" }
                Spacer()
                goalMenu
                DepartmentPicker(selection: $myDept, title: "").labelsHidden().frame(maxWidth: 260)
                Button { Task { await campus.refreshTalks(department: myDept, force: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless).disabled(myDept.isEmpty || campus.talksLoading)
                .help(tr("重新整理演講", "Refresh talks"))
            }
            goalProgress
            content
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .task(id: myDept) {
            // The department list comes from the announcements feed: load it even before a department is
            // chosen, or the picker has nothing to choose from.
            if campus.announcements == nil { await campus.refreshAnnouncements() }
            await campus.refreshTalks(department: myDept)
        }
    }

    /// "本學期已參加 3／10 場": click to change the goal.
    private var goalMenu: some View {
        let attended = model.attendedTalksThisSemester
        let reached = goal > 0 && attended >= goal
        return Menu {
            Picker(tr("本學期演講門檻", "Talks needed this semester"), selection: $goal) {
                ForEach([0, 3, 5, 6, 8, 10, 12, 15, 16, 18, 20], id: \.self) { n in
                    Text(n == 0 ? tr("不設門檻", "No goal") : tr("\(n) 場", "\(n) talks")).tag(n)
                }
            }
        } label: {
            Label(goal > 0 ? tr("本學期已參加 \(attended)／\(goal) 場", "\(attended)/\(goal) this semester")
                           : tr("本學期已參加 \(attended) 場", "\(attended) attended this semester"),
                  systemImage: reached ? "checkmark.seal.fill" : "checkmark.seal")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .font(.caption.weight(.medium)).foregroundStyle(attended > 0 ? model.theme.accent : .secondary)
        .help(tr("\(model.semesterRange().name) 學期已結束、且加入課表或行事曆的演講。點一下可設定本學期門檻。",
                 "Talks this semester (\(model.semesterRange().name)) that have ended and were added to the timetable or Schedule. Click to set a goal."))
    }

    /// Progress toward the goal, and the unlock banner once it is met.
    @ViewBuilder
    private var goalProgress: some View {
        let attended = model.attendedTalksThisSemester
        if goal > 0 && !myDept.isEmpty {
            if attended >= goal {
                HStack(spacing: 10) {
                    Image(systemName: "rosette").font(.title2).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("已解鎖：博班本學期最低演講門檻（\(goal) 場）", "Unlocked: this semester's minimum of \(goal) talks"))
                            .font(.subheadline.weight(.semibold))
                        Text(attended > goal ? tr("已參加 \(attended) 場，超出 \(attended - goal) 場，太認真了！", "\(attended) attended — \(attended - goal) over the goal!")
                                             : tr("本學期剛好 \(attended) 場，辛苦了！", "Exactly \(attended) this semester — well done!"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            } else {
                HStack(spacing: 8) {
                    ProgressView(value: Double(attended), total: Double(goal)).tint(model.theme.accent)
                    Text(tr("還差 \(goal - attended) 場", "\(goal - attended) to go")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if myDept.isEmpty {
            if campus.departmentTree.isEmpty, let err = campus.errors["announcements"] {
                HStack {
                    Text(tr("無法載入系所清單：", "Couldn't load departments: ") + err).font(.callout).foregroundStyle(.orange).lineLimit(2)
                    Button(tr("重試", "Retry")) { Task { await campus.refreshAnnouncements() } }
                }
            } else {
                Text(campus.departmentTree.isEmpty ? tr("正在載入系所清單…", "Loading the department list…")
                     : tr("用右上方的選單選擇你的系所，就會在這裡列出系上公告的演講與書報討論時間。",
                          "Choose your department in the menu at the top right to see the talks and seminars it announces."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        } else if campus.talksDepartment != myDept && campus.talksLoading || (campus.talksDepartment != myDept && campus.announcements == nil) {
            ProgressView().controlSize(.small)
        } else if showPast {
            pastList
        } else {
            TimelineView(.periodic(from: .now, by: 300)) { ctx in
                let upcoming = campus.talks.filter { $0.isUpcoming(ctx.date) }
                let undated = campus.talks.filter { $0.day == nil && $0.posted >= ctx.date.campusStartOfDay.addingTimeInterval(-21 * 86_400) }
                VStack(alignment: .leading, spacing: 8) {
                    if upcoming.isEmpty && undated.isEmpty {
                        Text(campus.talksLoading ? tr("讀取演講公告中…", "Reading talk announcements…")
                                                 : tr("近期沒有演講公告", "No upcoming talks announced"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(showAll ? upcoming : Array(upcoming.prefix(5))) { TalkRow(talk: $0, now: ctx.date) }
                    if upcoming.count > 5 {
                        Button(showAll ? tr("收合", "Show less") : tr("顯示全部 \(upcoming.count) 場", "Show all \(upcoming.count)")) { showAll.toggle() }
                            .buttonStyle(.link).font(.caption)
                    }
                    if !undated.isEmpty {
                        Text(tr("時間請見公告", "See announcement for time")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                        ForEach(undated.prefix(3)) { TalkRow(talk: $0, now: ctx.date) }
                    }
                }
            }
        }
    }

    /// 已結束的演講: newest first, searchable, including ones kept from earlier refreshes.
    private var pastList: some View {
        let now = Date()
        let past = campus.talks
            .filter { $0.day != nil ? !$0.isUpcoming(now) : $0.posted < now.campusStartOfDay.addingTimeInterval(-21 * 86_400) }
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || ($0.speaker ?? "").localizedCaseInsensitiveContains(query) }
            .sorted { ($0.day ?? $0.posted) > ($1.day ?? $1.posted) }
        return VStack(alignment: .leading, spacing: 8) {
            TextField(tr("搜尋已結束的演講（題目、講者）", "Search ended talks (title, speaker)"), text: $query)
                .textFieldStyle(.roundedBorder)
            if past.isEmpty {
                Text(query.isEmpty ? tr("還沒有已結束的演講紀錄", "No ended talks yet") : tr("找不到符合的演講", "No matching talks"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(showAll ? past : Array(past.prefix(8))) { TalkRow(talk: $0, now: now, addTo: .schedule) }
            if past.count > 8 {
                Button(showAll ? tr("收合", "Show less") : tr("顯示全部 \(past.count) 場", "Show all \(past.count)")) { showAll.toggle() }
                    .buttonStyle(.link).font(.caption)
            }
        }
    }
}

struct TalkRow: View {
    @EnvironmentObject private var model: AppModel
    let talk: DepartmentTalk
    let now: Date
    var compact = false
    /// Upcoming talks go into the timetable; ended ones can be recorded in 行事曆.
    var addTo: AddTarget = .timetable

    enum AddTarget { case timetable, schedule }

    var body: some View {
        let isToday = talk.isOn(now)
        let row = HStack(alignment: .top, spacing: 10) {
            if !compact {
                VStack(spacing: 0) {
                    if let day = talk.day {
                        Text(isToday ? tr("今天", "Today") : DayNames.short(day.campusWeekdayIndex)).font(.caption2.weight(.semibold))
                        Text(dayText(day)).font(.callout.weight(.semibold)).monospacedDigit()
                    } else {
                        Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 44)
                .foregroundStyle(isToday ? Color.orange : model.theme.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(talk.title).font(compact ? .callout : .subheadline.weight(.medium)).foregroundStyle(.primary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                let details = [talk.timeText, talk.location, talk.speaker].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if !compact, talk.department != (UserDefaults.standard.string(forKey: myDepartmentKey) ?? "") {
                    Text(AnnouncementSource.split(talk.department).unit).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        HStack(alignment: .top, spacing: 8) {
            if let url = talk.url {
                Link(destination: url) { row }.buttonStyle(.plain).help(tr("打開演講公告", "Open announcement"))
            } else {
                row
            }
            if !compact { addTo == .timetable ? AnyView(addButton) : AnyView(scheduleButton) }
        }
        .sheet(item: $editing) { CustomItemEditor(item: $0) }
        .sheet(item: $editingEvent) { EventEditor(event: $0) }
    }

    @State private var editing: CustomTimetableItem?
    @State private var editingEvent: SchoolEvent?

    /// 加入行事曆: keeps a record of an ended talk (counts toward this semester's total).
    @ViewBuilder
    private var scheduleButton: some View {
        if model.isInSchedule(talk) {
            Button { model.removeTalkFromSchedule(talk) } label: {
                Label(tr("已加入行事曆", "In Schedule"), systemImage: "checkmark.circle.fill")
            }
            .help(tr("從行事曆移除", "Remove from Schedule"))
            .buttonStyle(.borderless).labelStyle(.iconOnly).foregroundStyle(model.theme.accent)
        } else {
            Button {
                let event = model.scheduleEvent(for: talk)
                if talk.day != nil { model.upsert(event: event) } else { editingEvent = event }
            } label: {
                Label(tr("加入行事曆", "Add to Schedule"), systemImage: "calendar.badge.checkmark")
            }
            .help(talk.day == nil ? tr("加入行事曆（公告沒寫日期，請自行確認）", "Add to Schedule (check the date)")
                                  : tr("加入行事曆，記錄參加過的演講", "Add to Schedule as a talk you attended"))
            .buttonStyle(.borderless).labelStyle(.iconOnly)
        }
    }

    /// 加入課表: talks with a date and time go straight in; otherwise the editor opens to fill in the time.
    @ViewBuilder
    private var addButton: some View {
        if model.isInTimetable(talk) {
            Button { model.removeTalk(talk) } label: {
                Label(tr("已加入", "Added"), systemImage: "checkmark.circle.fill")
            }
            .help(tr("從課表移除", "Remove from timetable"))
            .buttonStyle(.borderless).labelStyle(.iconOnly).foregroundStyle(model.theme.accent)
        } else {
            Button {
                if let item = model.timetableItem(for: talk), talk.start != nil {
                    model.upsert(item)
                } else {
                    // No date or time in the announcement: let the user set it.
                    let base = model.timetableItem(for: talk)
                    var item = base ?? CustomTimetableItem(id: AppModel.talkItemID(talk), title: talk.title, location: talk.location ?? "",
                                                           note: talk.speaker ?? "", day: Date().campusWeekdayIndex,
                                                           start: 12 * 60, end: 13 * 60 + 30, semester: nil,
                                                           date: Date().campusStartOfDay, link: talk.link)
                    if item.date == nil { item.date = Date().campusStartOfDay }
                    editing = item
                }
            } label: {
                Label(tr("加入課表", "Add to timetable"), systemImage: "calendar.badge.plus")
            }
            .help(talk.start == nil ? tr("加入課表（公告沒寫時間，請自行填入）", "Add to timetable (set the time yourself)")
                                    : tr("加入課表", "Add to timetable"))
            .buttonStyle(.borderless).labelStyle(.iconOnly)
        }
    }

    private func dayText(_ day: Date) -> String {
        let cal = AppConstants.campusCalendar
        let c = cal.dateComponents([.year, .month, .day], from: day)
        let thisYear = cal.component(.year, from: now)
        return c.year == thisYear ? "\(c.month ?? 0)/\(c.day ?? 0)" : "\((c.year ?? 0) % 100)/\(c.month ?? 0)/\(c.day ?? 0)"
    }
}
