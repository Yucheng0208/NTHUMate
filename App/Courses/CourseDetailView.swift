import SwiftUI

/// Full course page: basics, schedule, requirements, syllabus, grade statistics, history, changes, PTT.
struct CourseDetailView: View {
    @EnvironmentObject private var model: AppModel
    let rawID: String
    var fallback: Course? = nil

    @State private var detail: CourseDetail?
    @State private var error: String?
    @State private var related: [RelatedOffering] = []
    @State private var grades: [GradeStatisticsResponse.Item] = []
    @State private var changes: [CourseChangeRecord] = []
    @State private var ptt: [PttReview]?
    @State private var pttLoading = false

    private let api = APIClient()
    @State private var local: Course?
    private var course: Course? { detail?.course ?? fallback ?? local }

    var body: some View {
        Form {
            if let course {
                header(course)
                schedule(course)
                if let d = detail { requirements(d) }
                if let d = detail { syllabusSection(d) }
                if model.settings.useNTHUModsAPI {
                    gradeSection
                    historySection
                    changesSection
                    pttSection(course)
                } else {
                    Section {
                        Label(tr("課程大綱、修課人數、歷年開課、成績統計、異動紀錄與 PTT 心得只有 NTHUMods 提供；可在「外觀與設定 → 資料來源」開啟。",
                                 "Syllabus, enrolment, past offerings, grade statistics, change history and PTT reviews come only from NTHUMods. Turn it on in Settings → Data sources."),
                              systemImage: "icloud.slash")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let d = detail, !d.dates.isEmpty {
                    Section(tr("重要日期", "Key dates")) {
                        ForEach(d.dates) { LabeledContent($0.title, value: $0.date) }
                    }
                }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .navigationTitle(course?.name(model.language) ?? rawID)
        .sourceFooter(.openCourseData, .nthumods, .ptt)
        .task(id: rawID) { await load() }
    }

    private func load() async {
        if fallback == nil {
            local = model.courseCache[rawID]
            if local == nil, let all = try? await CourseCatalogStore.shared.courses(semester: String(rawID.prefix(5))) {
                local = all.first { $0.id == rawID }?.course
            }
        }
        guard model.settings.useNTHUModsAPI else {
            if course == nil { error = tr("找不到這門課", "Course not found") }
            return
        }
        do { detail = try await api.fetchCourseDetail(rawID) } catch { self.error = error.localizedDescription }
        async let r = (try? api.fetchRelated(rawID)) ?? []
        async let c = (try? api.fetchCourseChanges(rawID)) ?? []
        if let course { grades = await api.fetchGradeStatistics(for: course) }
        related = await r.sorted { $0.course.semester > $1.course.semester }
        changes = await c
    }

    // MARK: Sections

    private func header(_ c: Course) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(c.name(model.language)).font(.title2.weight(.semibold))
                if model.language == .zh, !c.nameEn.isEmpty { Text(c.nameEn).foregroundStyle(.secondary) }
                if model.language == .en, !c.nameZh.isEmpty { Text(c.nameZh).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 2)
            HStack {
                Button {
                    model.toggle(c)
                } label: {
                    Label(model.isSelected(c) ? tr("已加入課表", "In timetable") : tr("加入課表", "Add to timetable"),
                          systemImage: model.isSelected(c) ? "checkmark.circle.fill" : "plus.circle")
                }
                .buttonStyle(.borderedProminent)
                if let url = URL(string: "https://nthumods.com/zh/courses/\(c.rawID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")") {
                    Link(tr("在網頁開啟", "Open on web"), destination: url)
                }
            }
            LabeledContent(tr("科號", "Course ID"), value: c.rawID)
            LabeledContent(tr("授課教師", "Instructor"), value: c.teachers(model.language).isEmpty ? "—" : c.teachers(model.language))
            LabeledContent(tr("學分", "Credits"), value: c.creditsText)
            LabeledContent(tr("授課語言", "Language"), value: c.language == "英" ? "English" : c.language == "中" ? tr("中文", "Chinese") : c.language)
            if let d = detail {
                if let cap = d.capacity, cap > 0 {
                    LabeledContent(tr("修課人數", "Enrolment")) {
                        Text("\(d.enrolled ?? 0) / \(cap)" + ((d.reserve ?? 0) > 0 ? tr("（新生保留 \(d.reserve!)）", " (\(d.reserve!) reserved)") : ""))
                            .foregroundStyle((d.enrolled ?? 0) >= cap ? .orange : .primary)
                    }
                } else if let e = d.enrolled {
                    LabeledContent(tr("修課人數", "Enrolment"), value: "\(e)")
                }
                if !d.closedMark.isEmpty { Text(d.closedMark).foregroundStyle(.red) }
                if !d.geType.isEmpty { LabeledContent(tr("通識類別", "GE category"), value: d.geType) }
            }
        }
    }

    private func schedule(_ c: Course) -> some View {
        Section(tr("上課時間與教室", "Schedule")) {
            let slots = TimetableBuilder.slots(for: c)
            if slots.isEmpty { Text(tr("未排定時間", "No scheduled time")).foregroundStyle(.secondary) }
            ForEach(slots, id: \.self) { slot in
                let first = model.settings.period(code: slot.codes.first ?? "")
                let last = model.settings.period(code: slot.codes.last ?? "")
                LabeledContent {
                    Text(slot.venue.isEmpty ? "—" : slot.venue)
                } label: {
                    Text("\(DayNames.long(slot.day)) \(slot.codes.map { $0.uppercased() }.joined(separator: ","))")
                    if let first, let last {
                        Text("\(clockString(fromMinutes: first.start))–\(clockString(fromMinutes: last.end))").monospacedDigit()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func requirements(_ d: CourseDetail) -> some View {
        let rows: [(String, String)] = [
            (tr("必修", "Required for"), d.compulsoryFor.joined(separator: "、")),
            (tr("選修", "Elective for"), d.electiveFor.joined(separator: "、")),
            (tr("跨領域學程", "Cross-discipline"), d.crossDiscipline.joined(separator: "、")),
            (tr("第一專長", "1st specialty"), d.firstSpecialization.joined(separator: "、")),
            (tr("第二專長", "2nd specialty"), d.secondSpecialization.joined(separator: "、")),
            (tr("擋修／先修", "Prerequisites"), d.prerequisites),
            (tr("限制", "Restrictions"), d.restrictions),
            (tr("備註", "Notes"), d.note),
        ].filter { !$0.1.isEmpty }
        if !rows.isEmpty || !d.tags.isEmpty {
            Section(tr("修課資訊", "Requirements")) {
                ForEach(rows, id: \.0) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.0).font(.caption).foregroundStyle(.secondary)
                        Text(row.1).textSelection(.enabled)
                    }
                }
                if !d.tags.isEmpty { Text(d.tags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    @ViewBuilder
    private func syllabusSection(_ d: CourseDetail) -> some View {
        let brief = d.syllabus?.brief?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let content = d.syllabus?.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !brief.isEmpty || !content.isEmpty || !d.keywords.isEmpty || d.syllabusURL != nil {
            Section(tr("課程大綱", "Syllabus")) {
                if !d.keywords.isEmpty {
                    Text(d.keywords.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                }
                if !brief.isEmpty { Text(brief).textSelection(.enabled) }
                if !content.isEmpty {
                    DisclosureGroup(tr("完整大綱", "Full syllabus")) {
                        Text(content).font(.callout).textSelection(.enabled)
                    }
                }
                if let url = d.syllabusURL { Link(tr("下載大綱 PDF", "Open syllabus PDF"), destination: url) }
            }
        }
    }

    @ViewBuilder
    private var gradeSection: some View {
        let official = (detail?.scores ?? []).filter { $0.average != nil }
        if !grades.isEmpty || !official.isEmpty {
            Section {
                ForEach(official, id: \.self) { s in
                    LabeledContent(tr("本學期", "This term") + (s.type.map { "（\($0)）" } ?? "")) {
                        Text(statText(average: s.average, sd: s.std_dev, scale: s.type ?? "", n: s.enrollment))
                    }
                }
                ForEach(grades) { g in
                    LabeledContent(semesterLabel(g.semester)) {
                        Text(statText(average: g.average, sd: g.stdDev, scale: g.scale, n: g.enrollment)).monospacedDigit()
                    }
                }
            } header: {
                Text(tr("歷年成績統計", "Grade statistics"))
            } footer: {
                Text(tr("由同學在 NTHUMods 匿名貢獻的成績平均與標準差。", "Averages and standard deviations contributed anonymously on NTHUMods."))
            }
        }
    }

    private func statText(average: Double?, sd: Double?, scale: String, n: Int?) -> String {
        var parts: [String] = []
        if let a = average { parts.append(tr("平均 ", "avg ") + (scale == "gpa" ? String(format: "%.2f", a) : String(format: "%.1f", a))) }
        if let sd { parts.append("σ " + String(format: scale == "gpa" ? "%.2f" : "%.1f", sd)) }
        if let n { parts.append(tr("\(n) 人", "n=\(n)")) }
        return parts.joined(separator: " · ")
    }

    private func semesterLabel(_ id: String) -> String {
        let roc = id.prefix(3), term = id.dropFirst(3).prefix(1)
        return "\(roc)-\(term)"
    }

    @ViewBuilder
    private var historySection: some View {
        let others = related.filter { $0.course.rawID != rawID }
        if !others.isEmpty {
            Section(tr("其他學期開課", "Other semesters")) {
                ForEach(others) { r in
                    NavigationLink {
                        CourseDetailView(rawID: r.course.rawID, fallback: r.course)
                    } label: {
                        HStack {
                            Text(semesterLabel(r.course.semester)).monospacedDigit().frame(width: 52, alignment: .leading)
                            Text(r.course.teachers(model.language))
                            Spacer()
                            if let avg = r.scores.first?.average { Text(tr("平均 ", "avg ") + String(format: "%.1f", avg)).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var changesSection: some View {
        if !changes.isEmpty {
            Section(tr("異動紀錄", "Change history")) {
                ForEach(changes.prefix(20)) { ch in ChangeRow(change: ch, showCourse: false) }
            }
        }
    }

    private func pttSection(_ c: Course) -> some View {
        Section {
            if let ptt {
                if ptt.isEmpty { Text(tr("PTT NTHU_Course 板沒有找到心得", "No reviews found on PTT NTHU_Course")).foregroundStyle(.secondary) }
                ForEach(ptt.prefix(10)) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            if let a = r.sourceAuthor { Text(a).font(.caption.weight(.semibold)) }
                            if let d = r.date { Text(d).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if let u = r.sourceUrl, let url = URL(string: u) { Link(tr("原文", "Source"), destination: url).font(.caption) }
                        }
                        Text(r.content).font(.callout).lineLimit(12).textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Button {
                    pttLoading = true
                    Task {
                        ptt = (try? await api.fetchPtt(rawID)) ?? []
                        pttLoading = false
                    }
                } label: {
                    if pttLoading { ProgressView().controlSize(.small) } else { Text(tr("載入 PTT 修課心得", "Load PTT reviews")) }
                }
                .disabled(pttLoading)
            }
        } header: {
            Text(tr("PTT 修課心得", "PTT reviews"))
        }
    }
}

struct ChangeRow: View {
    @EnvironmentObject private var model: AppModel
    let change: CourseChangeRecord
    var showCourse = true

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                if showCourse { Text(change.courseName(model.language)).font(.body.weight(.medium)) }
                Text(change.fieldName).font(.caption.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(model.theme.accent.opacity(0.15), in: Capsule())
                if change.kind != "changed" {
                    Text(change.kindName).font(.caption.weight(.semibold)).foregroundStyle(change.kind == "removed" ? .red : .green)
                }
                Spacer()
                Text(change.detectedDate.formattedDay(language: model.language)).font(.caption).foregroundStyle(.secondary)
            }
            if change.kind == "changed" {
                HStack(alignment: .top, spacing: 6) {
                    Text(change.oldText.isEmpty ? "—" : change.oldText).strikethrough().foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                    Text(change.newText.isEmpty ? "—" : change.newText)
                }
                .font(.callout)
            }
        }
        .padding(.vertical, 2)
    }
}
