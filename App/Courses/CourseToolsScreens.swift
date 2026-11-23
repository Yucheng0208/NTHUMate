import SwiftUI
import Charts

private func semesterShort(_ id: String) -> String { "\(id.prefix(3))-\(id.dropFirst(3).prefix(1))" }

/// Semester menu shared by course tools; defaults to the timetable's semester.
struct SemesterMenu: View {
    @EnvironmentObject private var model: AppModel
    @Binding var semester: String
    var body: some View {
        Picker(tr("學期", "Semester"), selection: $semester) {
            ForEach(model.semesters.reversed()) { Text($0.displayName).tag($0.id) }
        }
        .fixedSize()
    }
}

// MARK: - Course search

/// Full course catalogue of a semester with dropdown filters, filtered locally.
struct CourseSearchScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var semester = ""
    @State private var query = ""
    @State private var all: [CatalogCourse] = []
    @State private var loading = false
    @State private var error: String?
    @State private var selected: String?

    @AppStorage("search.department") private var department = ""
    @AppStorage("search.ge") private var ge = ""
    @AppStorage("search.language") private var language = ""
    @AppStorage("search.level") private var level = ""
    @AppStorage("search.credits") private var credits = -1
    @AppStorage("search.day") private var day = -1
    @AppStorage("search.period") private var period = ""
    @AppStorage("search.sort") private var sort = Sort.code
    @AppStorage("search.seats") private var seatsOnly = false
    @AppStorage("search.noConflict") private var noConflict = false

    enum Sort: String { case code, name, fill, credits }

    private var departmentsInSemester: [String] {
        Array(Set(all.map { $0.course.department.trimmingCharacters(in: .whitespaces) })).sorted()
    }

    /// Day/period cells already taken by the user's timetable (for the no-conflict filter).
    private var busy: Set<String> {
        Set(model.courses.flatMap { c in TimetableBuilder.slots(for: c).flatMap { s in s.codes.map { "\(s.day)\($0)" } } })
    }

    private var results: [CatalogCourse] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let taken = noConflict ? busy : []
        let list = all.filter { cc in
            let c = cc.course
            if !department.isEmpty && c.department.trimmingCharacters(in: .whitespaces) != department { return false }
            if !ge.isEmpty {
                if ge == "any" { if cc.geCategory == nil { return false } }
                else if cc.geCategory?.rawValue != ge { return false }
            }
            if !language.isEmpty && c.language != language { return false }
            if !level.isEmpty && !cc.courseLevel.hasPrefix(level) { return false }
            if credits >= 0 && Int(c.credits) != credits { return false }
            if seatsOnly && !cc.hasSeats { return false }
            if day >= 0 || !period.isEmpty || noConflict {
                let slots = TimetableBuilder.slots(for: c)
                if day >= 0 && !slots.contains(where: { $0.day == day }) { return false }
                if !period.isEmpty && !slots.contains(where: { $0.codes.contains(period) && (day < 0 || $0.day == day) }) { return false }
                if noConflict && slots.contains(where: { s in s.codes.contains { taken.contains("\(s.day)\($0)") } }) { return false }
            }
            if !q.isEmpty {
                let hay = [c.rawID, c.code, c.nameZh, c.nameEn] + c.teacherZh + c.teacherEn
                if !hay.contains(where: { $0.lowercased().contains(q) }) && !c.rawID.lowercased().replacingOccurrences(of: " ", with: "").contains(q.replacingOccurrences(of: " ", with: "")) { return false }
            }
            return true
        }
        switch sort {
        case .code: return list.sorted { $0.course.rawID < $1.course.rawID }
        case .name: return list.sorted { $0.course.name(model.language).localizedStandardCompare($1.course.name(model.language)) == .orderedAscending }
        case .fill: return list.sorted { ($0.fillRate ?? -1) > ($1.fillRate ?? -1) }
        case .credits: return list.sorted { $0.course.credits > $1.course.credits }
        }
    }

    private var hasFilters: Bool {
        !department.isEmpty || !ge.isEmpty || !language.isEmpty || !level.isEmpty || credits >= 0 || day >= 0 || !period.isEmpty || seatsOnly || noConflict
    }

    var body: some View {
        let shown = results
        MasterDetail(width: 360) {
            List(shown.prefix(500), selection: $selected) { cc in row(cc).tag(cc.id) }
                .searchable(text: $query, prompt: tr("課名、老師或科號", "Name, teacher or course no."))
                .overlay {
                    if loading && all.isEmpty { ProgressView(tr("下載本學期課程…", "Loading this term's courses…")) }
                    else if let error, all.isEmpty { Text(error).foregroundStyle(.secondary) }
                    else if shown.isEmpty { Text(tr("沒有符合條件的課程", "No courses match")).foregroundStyle(.secondary) }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack {
                        Text(tr("共 \(shown.count) 門", "\(shown.count) courses") + (shown.count > 500 ? tr("（顯示前 500）", " (first 500)") : ""))
                        Spacer()
                        if hasFilters { Button(tr("清除篩選", "Clear filters"), action: clearFilters).buttonStyle(.link) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.bar)
                }
        } detail: {
            if let id = selected, let cc = all.first(where: { $0.id == id }) {
                CourseDetailView(rawID: id, fallback: cc.course)
            } else {
                ContentUnavailableView(tr("選擇課程", "Select a course"), systemImage: "book",
                                       description: Text(tr("用上方的下拉選單篩選，或輸入課名、老師、科號。", "Filter with the menus above, or type a name, teacher or course number.")))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { filterBars }
        .navigationTitle(tr("課程查詢", "Course Search"))
            .sourceFooter(.openCourseData, .nthumods)
        .onAppear { if semester.isEmpty { semester = model.semesterID } }
        .task(id: semester) { await load(force: false) }
    }

    private func row(_ cc: CatalogCourse) -> some View {
        let c = cc.course
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(c.name(model.language)).font(.body.weight(.medium)).lineLimit(1)
                if model.isSelected(c) { Image(systemName: "checkmark.circle.fill").foregroundStyle(model.theme.accent) }
                Spacer(minLength: 0)
                if let f = cc.fillRate {
                    Text("\(cc.enrolled ?? 0)/\(cc.capacity ?? 0)").font(.caption2.monospacedDigit())
                        .foregroundStyle(f >= 1 ? .red : .secondary)
                }
            }
            Text("\(c.code) · \(c.teachers(model.language)) · \(c.creditsText) \(tr("學分", "cr"))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 6) {
                if c.hasTimes { Text(c.timeSummary).font(.caption).foregroundStyle(.secondary) }
                if c.language == "英" { Text("EMI").font(.caption2.weight(.bold)).foregroundStyle(model.theme.accent) }
                if let g = cc.geCategory { Text(g.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                if !cc.closedMark.isEmpty { Text(cc.closedMark).font(.caption2).foregroundStyle(.red) }
            }
        }
        .padding(.vertical, 1)
    }

    private var filterBars: some View {
        WrappingFilterBar {
                SemesterMenu(semester: $semester)
                Picker(tr("系所", "Dept."), selection: $department) {
                    Text(tr("全部系所", "All departments")).tag("")
                    Divider()
                    ForEach(departmentsInSemester, id: \.self) { code in
                        Text(Department.byCode[code].map { "\(code)  \($0.name(model.language))" } ?? code).tag(code)
                    }
                }
                .frame(width: 240)
                Picker(tr("通識", "GE"), selection: $ge) {
                    Text(tr("不限", "Any")).tag("")
                    Text(tr("所有通識", "All GE")).tag("any")
                    Divider()
                    ForEach(GECategory.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .frame(width: 200)
                Picker(tr("語言", "Language"), selection: $language) {
                    Text(tr("不限", "Any")).tag("")
                    Text(tr("中文", "Chinese")).tag("中")
                    Text(tr("英文", "English")).tag("英")
                }
                .fixedSize()
                Button { Task { await load(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help(tr("重新下載課程資料", "Reload course data")).disabled(loading)
                Picker(tr("年級", "Level"), selection: $level) {
                    Text(tr("不限", "Any")).tag("")
                    Text(tr("大一 (1000)", "1000")).tag("1")
                    Text(tr("大二 (2000)", "2000")).tag("2")
                    Text(tr("大三 (3000)", "3000")).tag("3")
                    Text(tr("大四 (4000)", "4000")).tag("4")
                    Text(tr("研究所 (5000+)", "Graduate (5000+)")).tag("5")
                    Text("6000").tag("6"); Text("7000").tag("7"); Text("8000").tag("8")
                }
                .fixedSize()
                Picker(tr("學分", "Credits"), selection: $credits) {
                    Text(tr("不限", "Any")).tag(-1)
                    ForEach([0, 1, 2, 3, 4], id: \.self) { Text("\($0)").tag($0) }
                }
                .fixedSize()
                Picker(tr("星期", "Day"), selection: $day) {
                    Text(tr("不限", "Any")).tag(-1)
                    ForEach(0..<7, id: \.self) { Text(DayNames.long($0)).tag($0) }
                }
                .fixedSize()
                Picker(tr("節次", "Period"), selection: $period) {
                    Text(tr("不限", "Any")).tag("")
                    ForEach(model.settings.periods) { Text("\($0.label)  \($0.rangeText)").tag($0.code) }
                }
                .fixedSize()
                Picker(tr("排序", "Sort"), selection: $sort) {
                    Text(tr("科號", "Course no.")).tag(Sort.code)
                    Text(tr("課名", "Name")).tag(Sort.name)
                    Text(tr("選課率", "Fill rate")).tag(Sort.fill)
                    Text(tr("學分", "Credits")).tag(Sort.credits)
                }
                .fixedSize()
                Toggle(tr("只看有名額", "Seats left"), isOn: $seatsOnly).toggleStyle(.checkbox)
                Toggle(tr("不和我的課衝堂", "No conflicts"), isOn: $noConflict).toggleStyle(.checkbox)
        }
    }

    private func clearFilters() {
        department = ""; ge = ""; language = ""; level = ""; credits = -1; day = -1; period = ""
        seatsOnly = false; noConflict = false
    }

    private func load(force: Bool) async {
        guard !semester.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            all = try await CourseCatalogStore.shared.courses(semester: semester, forceRefresh: force)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Course changes

struct CourseChangesScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var semester = ""
    @State private var days = 7
    @State private var department = ""
    @State private var onlyMine = false
    @State private var changes: [CourseChangeRecord] = []
    @State private var loading = false
    @State private var error: String?

    private var shown: [CourseChangeRecord] {
        let mine = Set(model.selections[semester] ?? [])
        return changes.filter { !onlyMine || mine.contains($0.raw_id) }.sorted { $0.detectedDate > $1.detectedDate }
    }

    var body: some View {
        if model.settings.useNTHUModsAPI {
            content
        } else {
            NTHUModsRequiredView(feature: tr("課程變更", "Course Changes")).sourceFooter(.nthumods)
        }
    }

    private var content: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        SemesterMenu(semester: $semester)
                        Picker(tr("期間", "Period"), selection: $days) {
                            Text(tr("7 天", "7 days")).tag(7); Text(tr("14 天", "14 days")).tag(14)
                            Text(tr("30 天", "30 days")).tag(30); Text(tr("90 天", "90 days")).tag(90)
                        }
                        .fixedSize()
                        TextField(tr("系所代號（如 CS）", "Dept. code (e.g. CS)"), text: $department).frame(maxWidth: 180)
                        Toggle(tr("只看我的課", "My courses only"), isOn: $onlyMine).toggleStyle(.checkbox)
                        Spacer()
                        Text(tr("\(shown.count) 筆", "\(shown.count) changes")).foregroundStyle(.secondary)
                    }
                }
                ForEach(shown) { ch in
                    NavigationLink { CourseDetailView(rawID: ch.raw_id) } label: { ChangeRow(change: ch) }
                }
            }
            .overlay {
                if loading { ProgressView() }
                else if shown.isEmpty { ContentUnavailableView(tr("沒有異動", "No changes"), systemImage: "checkmark.seal", description: Text(error ?? "")) }
            }
            .navigationTitle(tr("課程變更", "Course Changes"))
            .sourceFooter(.nthumods)
            .onAppear { if semester.isEmpty { semester = model.semesterID } }
            .task(id: "\(semester)|\(days)|\(department)") {
                guard !semester.isEmpty else { return }
                try? await Task.sleep(nanoseconds: 300_000_000)
                loading = true
                defer { loading = false }
                do {
                    changes = try await APIClient().fetchSemesterChanges(semester: semester, days: days,
                                                                         department: department.trimmingCharacters(in: .whitespaces).uppercased())
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - Insights

struct CourseInsightsScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var semester = ""
    @State private var insights: CourseInsights?
    @State private var error: String?

    var body: some View {
        if model.settings.useNTHUModsAPI {
            content
        } else {
            NTHUModsRequiredView(feature: tr("課程洞察", "Course Insights")).sourceFooter(.nthumods)
        }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                if let i = insights { content(i) .padding() }
                else if let error { ContentUnavailableView(tr("無法載入", "Couldn't load"), systemImage: "chart.bar", description: Text(error)) }
                else { ProgressView().padding(60) }
            }
            .navigationTitle(tr("課程洞察", "Course Insights"))
            .sourceFooter(.nthumods)
            .safeAreaInset(edge: .top, spacing: 0) { FilterBar { SemesterMenu(semester: $semester); Spacer() } }
            .onAppear { if semester.isEmpty { semester = model.semesterID } }
            .task(id: semester) {
                insights = nil
                do { insights = try await APIClient().fetchInsights(semester: semester.isEmpty ? nil : semester); error = nil }
                catch { self.error = error.localizedDescription }
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ delta: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            if let delta, delta.isFinite {
                Text((delta >= 0 ? "▲ " : "▼ ") + String(format: "%.1f%%", abs(delta * 100)))
                    .font(.caption2).foregroundStyle(delta >= 0 ? .green : .red)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func change(_ a: Double, _ b: Double?) -> Double? { b.map { $0 == 0 ? .nan : (a - $0) / $0 } }

    @ViewBuilder
    private func content(_ i: CourseInsights) -> some View {
        let s = i.snapshot, c = i.comparison
        VStack(alignment: .leading, spacing: 18) {
            if let cs = i.comparisonSemester { Text(tr("與 \(semesterShort(cs)) 比較", "Compared with \(semesterShort(cs))")).font(.caption).foregroundStyle(.secondary) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                stat(tr("課程模組", "Modules"), "\(s.modules)", change(Double(s.modules), c.map { Double($0.modules) }))
                stat(tr("開課班數", "Sections"), "\(s.sections)", change(Double(s.sections), c.map { Double($0.sections) }))
                stat(tr("開課單位", "Departments"), "\(s.departments)", change(Double(s.departments), c.map { Double($0.departments) }))
                stat(tr("總名額", "Seats"), "\(s.seats)", change(Double(s.seats), c.map { Double($0.seats) }))
                stat(tr("英語授課比例", "English-taught"), String(format: "%.1f%%", s.englishShare * 100), change(s.englishShare, c?.englishShare))
                stat(tr("平均班級人數", "Avg class size"), String(format: "%.1f", s.averageClassSize), change(s.averageClassSize, c?.averageClassSize))
            }

            GroupBox(tr("歷年趨勢：英語授課比例", "Trend: English-taught share")) {
                Chart(i.trends) { t in
                    BarMark(x: .value("Semester", semesterShort(t.semester)), y: .value("Share", t.englishShare * 100))
                        .foregroundStyle(model.theme.accent)
                }
                .frame(height: 160)
            }

            GroupBox(tr("上課時段熱度", "When classes meet")) { heatmap(i.schedule) }

            HStack(alignment: .top, spacing: 14) {
                GroupBox(tr("最滿的課", "Fullest courses")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(i.fullestCourses.prefix(10)) { f in
                            NavigationLink { CourseDetailView(rawID: f.rawId) } label: {
                                HStack {
                                    Text(model.language == .en ? f.nameEn : f.nameZh).lineLimit(1)
                                    Spacer()
                                    Text("\(f.enrolled)/\(f.capacity)").monospacedDigit().foregroundStyle(.secondary)
                                    Text(String(format: "%.0f%%", f.fillRate * 100)).monospacedDigit().foregroundStyle(f.fillRate > 1 ? .red : .primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                GroupBox(tr("上課大樓", "Buildings")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(i.buildings.prefix(10)) { b in
                            HStack { Text(model.language == .en ? b.nameEn : b.nameZh).lineLimit(1); Spacer(); Text("\(b.sections)").monospacedDigit().foregroundStyle(.secondary) }
                        }
                    }
                }
            }

            GroupBox(tr("系所開課（班數前 15）", "Departments (top 15 by sections)")) {
                Chart(i.departments.prefix(15)) { d in
                    BarMark(x: .value("Sections", d.sections), y: .value("Dept", d.department))
                        .foregroundStyle(model.theme.accent.opacity(0.8))
                }
                .frame(height: 320)
            }

            if !i.newModules.isEmpty || !i.discontinuedModules.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    moduleList(tr("新開課程", "New modules"), i.newModules)
                    moduleList(tr("停開課程", "Discontinued"), i.discontinuedModules)
                }
            }
        }
    }

    private func moduleList(_ title: String, _ list: [CourseInsights.ModuleRef]) -> some View {
        GroupBox("\(title)（\(list.count)）") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(list.prefix(15)) { m in
                    HStack { Text(m.key).font(.caption.monospaced()).foregroundStyle(.secondary); Text(model.language == .en ? m.nameEn : m.nameZh).lineLimit(1) }
                }
                if list.count > 15 { Text(tr("還有 \(list.count - 15) 門", "and \(list.count - 15) more")).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heatmap(_ s: CourseInsights.Schedule) -> some View {
        let maxCount = max(1, s.counts.flatMap { $0 }.max() ?? 1)
        let dayIndex = ["M": 0, "T": 1, "W": 2, "R": 3, "F": 4, "S": 5, "U": 6]
        return Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            GridRow {
                Text("")
                ForEach(s.periods, id: \.self) { Text($0.uppercased()).font(.caption2).foregroundStyle(.secondary) }
            }
            ForEach(Array(s.days.enumerated()), id: \.offset) { di, day in
                GridRow {
                    Text(DayNames.short(dayIndex[day] ?? di)).font(.caption2).foregroundStyle(.secondary)
                    ForEach(Array(s.periods.enumerated()), id: \.offset) { pi, _ in
                        let v = di < s.counts.count && pi < s.counts[di].count ? s.counts[di][pi] : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(model.theme.accent.opacity(0.08 + 0.92 * Double(v) / Double(maxCount)))
                            .frame(height: 20)
                            .help("\(v)")
                    }
                }
            }
        }
    }
}

// MARK: - Modules

@MainActor
final class ModuleIndexStore: ObservableObject {
    static let shared = ModuleIndexStore()
    @Published private(set) var modules: [ModuleSearchResult] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false

    func load() async {
        guard modules.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do { modules = try await APIClient().fetchModuleIndex(); error = nil } catch { self.error = error.localizedDescription }
    }
}

struct ModulesScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var store = ModuleIndexStore.shared
    @State private var query = ""
    @State private var department = ""
    @State private var language = ""
    @State private var selected: ModuleSearchResult.ID?

    private var departments: [String] { Array(Set(store.modules.map(\.department))).sorted() }

    private var results: [ModuleSearchResult] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.modules.filter { m in
            (department.isEmpty || m.department == department)
                && (language.isEmpty || m.languages.contains(language))
                && (q.isEmpty || m.key.lowercased().contains(q.replacingOccurrences(of: " ", with: ""))
                    || m.nameZh.lowercased().contains(q) || m.nameEn.lowercased().contains(q)
                    || m.instructors.contains { $0.zh.contains(q) || $0.en.lowercased().contains(q) })
        }
        .sorted { $0.latestSemester != $1.latestSemester ? $0.latestSemester > $1.latestSemester : $0.key < $1.key }
    }

    var body: some View {
        if model.settings.useNTHUModsAPI {
            content
        } else {
            NTHUModsRequiredView(feature: tr("課程模組", "Course Modules")).sourceFooter(.nthumods)
        }
    }

    private var content: some View {
        MasterDetail(width: 360) {
            VStack(spacing: 6) {
                HStack {
                    Picker("", selection: $department) {
                        Text(tr("全部系所", "All depts")).tag("")
                        ForEach(departments, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("", selection: $language) {
                        Text(tr("全部語言", "Any language")).tag("")
                        Text(tr("英文", "English")).tag("english")
                        Text(tr("中文", "Chinese")).tag("chinese")
                        Text(tr("雙語", "Bilingual")).tag("bilingual")
                    }
                }
                .labelsHidden()
                .padding(.horizontal, 8)
                List(results.prefix(300), selection: $selected) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(m.key).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(m.name(model.language)).font(.body.weight(.medium)).lineLimit(1)
                        }
                        Text("\(m.instructorNames(model.language)) · \(tr("最近", "latest")) \(semesterShort(m.latestSemester))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .tag(m.id)
                }
            }
            .overlay {
                if store.modules.isEmpty { ProgressView(store.error ?? tr("下載課程模組索引…", "Loading module index…")) }
            }
            .searchable(text: $query, prompt: tr("課名、老師或 CS:2104", "Name, teacher or CS:2104"))
        } detail: {
            if let m = store.modules.first(where: { $0.id == selected }) {
                ModuleDetailView(module: m)
            } else {
                ContentUnavailableView(tr("選擇課程模組", "Select a module"), systemImage: "square.stack.3d.up",
                                       description: Text(tr("課程模組把同一門課在不同學期的開課整合在一起。", "A module groups the same course across semesters.")))
            }
        }
        .navigationTitle(tr("課程模組", "Course Modules"))
            .sourceFooter(.nthumods)
        .task { await store.load() }
    }
}

struct ModuleDetailView: View {
    @EnvironmentObject private var model: AppModel
    let module: ModuleSearchResult
    @State private var offerings: [Course] = []
    @State private var loading = true

    var body: some View {
        Group {
            Form {
                Section {
                    Text(module.name(model.language)).font(.title2.weight(.semibold))
                    LabeledContent(tr("模組代號", "Module"), value: module.key)
                    LabeledContent(tr("學分", "Credits"), value: Set(module.credits).sorted().map { formatCredits($0) }.joined(separator: " / "))
                    LabeledContent(tr("授課語言", "Language"), value: module.languageText)
                    LabeledContent(tr("曾授課教師", "Instructors"), value: module.instructorNames(model.language))
                    if let f = module.fillRate { LabeledContent(tr("最近選課率", "Latest fill rate"), value: String(format: "%.0f%%", f * 100)) }
                }
                Section(tr("開課學期（\(module.semesters.count)）", "Offered (\(module.semesters.count) terms)")) {
                    Text(module.semesters.reversed().map(semesterShort).joined(separator: "  ")).font(.callout.monospacedDigit())
                }
                Section(tr("\(semesterShort(module.latestSemester)) 開課班別", "Sections in \(semesterShort(module.latestSemester))")) {
                    if loading { ProgressView() }
                    if !loading && offerings.isEmpty { Text(tr("找不到班別資料", "No sections found")).foregroundStyle(.secondary) }
                    ForEach(offerings) { c in
                        NavigationLink { CourseDetailView(rawID: c.rawID, fallback: c) } label: {
                            VStack(alignment: .leading) {
                                Text("\(c.rawID) · \(c.teachers(model.language))")
                                Text(c.timeSummary + "  " + c.venues.joined(separator: "、")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .task(id: module.key) {
                loading = true
                let hits = (try? await APIClient().searchCourses("\(module.department) \(module.course)", semester: module.latestSemester, limit: 40)) ?? []
                offerings = hits.filter { $0.department.trimmingCharacters(in: .whitespaces) == module.department && $0.courseNumber == module.course }
                loading = false
            }
        }
    }
}

// MARK: - Venue courses

struct VenueCoursesScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var venues: [String] = []
    @State private var query = ""
    @State private var selected: String?
    @State private var semester = ""
    @State private var courses: [Course] = []
    @State private var loading = false
    @State private var detail: TimetableEntry?

    @State private var expandedBuildings: Set<String> = []

    private struct VenueGroup { let title: String; let prefix: String?; let rooms: [String] }

    /// Buildings in campus-map order of name, "其他" last.
    private var groupedVenues: [VenueGroup] {
        let map = CampusMapData.shared
        var groups: [String: (prefix: String?, rooms: [String])] = [:]
        for room in filtered {
            let b = map?.building(forVenue: room)
            let title = b?.name(model.language) ?? tr("其他地點", "Other locations")
            groups[title, default: (b?.prefix, [])].rooms.append(room)
        }
        let other = tr("其他地點", "Other locations")
        return groups.map { VenueGroup(title: $0.key, prefix: $0.value.prefix, rooms: $0.value.rooms.sorted { $0.localizedStandardCompare($1) == .orderedAscending }) }
            .sorted { a, b in
                if a.title == other { return false }
                if b.title == other { return true }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }

    /// "DELTA台達210" shown as "210" under 台達館.
    private func roomLabel(_ room: String, in group: VenueGroup) -> String {
        guard let p = group.prefix, room.hasPrefix(p) else { return room }
        let rest = room.dropFirst(p.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? room : rest
    }

    private var filtered: [String] {
        let list = venues.sorted()
        return query.isEmpty ? list : list.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        MasterDetail(width: 250) {
            List(selection: $selected) {
                // Rooms grouped by building (台達館, 綜二館…), using the campus map's room codes.
                ForEach(groupedVenues, id: \.title) { group in
                    // Collapsed by default; expanded while searching or when it holds the selected room.
                    Section(isExpanded: Binding(
                        get: { !query.isEmpty || expandedBuildings.contains(group.title) || group.rooms.contains(selected ?? "") },
                        set: { open in
                            if open { expandedBuildings.insert(group.title) } else { expandedBuildings.remove(group.title) }
                        })) {
                        ForEach(group.rooms, id: \.self) { room in
                            Text(roomLabel(room, in: group)).tag(room)
                        }
                    } header: {
                        HStack {
                            Text(group.title)
                            Spacer()
                            Text("\(group.rooms.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
                .listStyle(.sidebar)
                .searchable(text: $query, prompt: tr("搜尋教室，如 台達 105", "Search rooms, e.g. DELTA 105"))
                .overlay { if venues.isEmpty { ProgressView() } }
        } detail: {
            if let venue = selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(venue).font(.title2.weight(.semibold))
                            Spacer()
                            SemesterMenu(semester: $semester)
                        }
                        if loading { ProgressView() }
                        let entries = venueEntries(venue)
                        if !loading && entries.isEmpty { Text(tr("這學期沒有課程使用此教室", "No courses use this room this term")).foregroundStyle(.secondary) }
                        if !entries.isEmpty {
                            TimetableGridView(entries: entries, settings: model.settings) { detail = $0 }
                        }
                    }
                    .padding()
                }
                .task(id: "\(venue)|\(semester)") {
                    loading = true
                    let all = (try? await CourseCatalogStore.shared.courses(semester: semester)) ?? []
                    courses = all.map(\.course).filter { $0.venues.contains(venue) }
                    loading = false
                }
                .sheet(item: $detail) { e in
                    NavigationStack {
                        CourseDetailView(rawID: e.sourceID, fallback: courses.first { $0.rawID == e.sourceID })
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { detail = nil } } }
                    }
                    .frame(minWidth: 520, minHeight: 600)
                }
            } else {
                ContentUnavailableView(tr("選擇教室", "Choose a room"), systemImage: "door.left.hand.open",
                                       description: Text(tr("看看這間教室這學期什麼時候有課、什麼時候空著。", "See when a room is in use or free this term.")))
            }
        }
        .navigationTitle(tr("教室課表", "Room Timetables"))
            .sourceFooter(.openCourseData, .nthumods)
        .onAppear { if semester.isEmpty { semester = model.semesterID } }
        .task(id: semester) {
            guard !semester.isEmpty else { return }
            let all = (try? await CourseCatalogStore.shared.courses(semester: semester)) ?? []
            venues = Array(Set(all.flatMap(\.course.venues).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })).sorted()
        }
    }

    /// Only the slots held in this room.
    private func venueEntries(_ venue: String) -> [TimetableEntry] {
        TimetableBuilder.entries(courses: courses, custom: [], settings: model.settings, language: model.language)
            .filter { $0.location == venue }
    }
}

// MARK: - Community timetables

struct CommunityTimetablesScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var semester = ""
    @State private var items: [SharedTimetable] = []
    @State private var hasMore = false
    @State private var loading = false
    @State private var selected: SharedTimetable.ID?

    var body: some View {
        if model.settings.useNTHUModsAPI {
            content
        } else {
            NTHUModsRequiredView(feature: tr("社群課表", "Community Timetables")).sourceFooter(.nthumods)
        }
    }

    private var content: some View {
        MasterDetail(width: 300) {
            List(selection: $selected) {
                ForEach(items) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.body.weight(.medium)).lineLimit(1)
                        Text(tr("\(t.courseCount) 門課", "\(t.courseCount) courses") + " · " + t.semesters.map(semesterShort).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(t.id)
                }
                if hasMore {
                    Button(tr("載入更多", "Load more")) { Task { await load(reset: false) } }.disabled(loading)
                }
            }
            .overlay { if items.isEmpty { if loading { ProgressView() } else { Text(tr("沒有公開課表", "No public timetables")).foregroundStyle(.secondary) } } }
            .safeAreaInset(edge: .top, spacing: 0) { FilterBar { SemesterMenu(semester: $semester); Spacer() } }
        } detail: {
            if let t = items.first(where: { $0.id == selected }) {
                SharedTimetableDetail(shared: t, semester: semester)
            } else {
                ContentUnavailableView(tr("選擇課表", "Choose a timetable"), systemImage: "person.3",
                                       description: Text(tr("同學在 NTHUMods 公開分享的課表，可以參考或複製到自己的課表。", "Timetables shared publicly on NTHUMods. Browse them or copy into yours.")))
            }
        }
        .navigationTitle(tr("社群課表", "Community Timetables"))
            .sourceFooter(.nthumods)
        .onAppear { if semester.isEmpty { semester = model.semesterID } }
        .task(id: semester) { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        loading = true
        defer { loading = false }
        let page = try? await APIClient().fetchPublicTimetables(semester: semester.isEmpty ? nil : semester, offset: reset ? 0 : items.count)
        if reset { items = page?.items ?? [] } else { items += page?.items ?? [] }
        hasMore = page?.hasMore ?? false
    }
}

struct SharedTimetableDetail: View {
    @EnvironmentObject private var model: AppModel
    let shared: SharedTimetable
    let semester: String
    @State private var courses: [Course] = []
    @State private var loading = true
    @State private var copied: Int?
    @State private var detail: TimetableEntry?

    private var ids: [String] { shared.courses[semester] ?? shared.courses.values.first ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(shared.title).font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        courses.forEach(model.add)
                        copied = courses.count
                    } label: { Label(tr("複製到我的課表", "Copy to my timetable"), systemImage: "square.and.arrow.down") }
                    .disabled(courses.isEmpty)
                }
                if let copied { Text(tr("已加入 \(copied) 門課", "Added \(copied) courses")).font(.caption).foregroundStyle(.green) }
                if loading { ProgressView() }
                TimetableGridView(entries: TimetableBuilder.entries(courses: courses, custom: [], settings: model.settings, language: model.language),
                                  settings: model.settings) { detail = $0 }
                ForEach(courses) { c in
                    HStack {
                        Text(c.name(model.language))
                        Spacer()
                        Text("\(c.code) · \(c.creditsText)").font(.caption).foregroundStyle(.secondary)
                        if model.isSelected(c) { Image(systemName: "checkmark.circle.fill").foregroundStyle(model.theme.accent) }
                    }
                }
            }
            .padding()
        }
        .task(id: shared.id) {
            loading = true
            courses = (try? await APIClient().fetchCourses(ids: ids)) ?? []
            copied = nil
            loading = false
        }
        .sheet(item: $detail) { e in
            NavigationStack {
                CourseDetailView(rawID: e.sourceID, fallback: courses.first { $0.rawID == e.sourceID })
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done")) { detail = nil } } }
            }
            .frame(minWidth: 520, minHeight: 600)
        }
    }
}

/// List on the left, detail on the right, inside the main window's detail area
/// (a nested NavigationSplitView squeezes the detail column).
struct MasterDetail<Master: View, Detail: View>: View {
    let width: CGFloat
    @ViewBuilder var master: () -> Master
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                master().frame(width: width)
                Divider()
                detail().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
