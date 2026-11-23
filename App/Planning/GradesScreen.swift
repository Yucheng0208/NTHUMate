import SwiftUI
import Charts

/// 成績與 GPA 試算 (same rules as the website's calculator).
struct GradesScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var book = SharedStorage.loadGradebook()
    @State private var editingSemester: SemesterRecord?
    @State private var addingSemester = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    summary
                    termTable
                    history
                    baseline
                    scaleReference
                }
                .padding()
            }
            .navigationTitle(tr("成績與 GPA 試算", "Grades & GPA"))
            .sourceFooter(.localOnly)
            .onChange(of: book) { _, new in SharedStorage.saveGradebook(new) }
            .sheet(item: $editingSemester) { SemesterEditor(record: $0) { save($0) } delete: { id in book.semesters.removeAll { $0.id == id } } }
            .sheet(isPresented: $addingSemester) {
                SemesterEditor(record: SemesterRecord(name: "", gpa: 4.0, credits: 18)) { save($0) } delete: { _ in }
            }
        }
    }

    private func save(_ r: SemesterRecord) {
        if let i = book.semesters.firstIndex(where: { $0.id == r.id }) { book.semesters[i] = r } else { book.semesters.append(r) }
    }

    // MARK: Summary

    private var summary: some View {
        let term = GPACalculator.gpa(book.entries)
        let projected = GPACalculator.projected(book)
        return HStack(spacing: 12) {
            stat(tr("本學期 GPA", "Term GPA"), term.map { String(format: "%.2f", $0) } ?? "—",
                 tr("\(formatCredits(GPACalculator.credits(book.entries))) 學分", "\(formatCredits(GPACalculator.credits(book.entries))) credits"))
            stat(tr("預估累計 GPA", "Projected cumulative"), projected.map { String(format: "%.2f", $0) } ?? "—",
                 tr("含本學期", "incl. this term"))
            stat(tr("累計學分", "Total credits"), formatCredits(GPACalculator.totalCredits(book)),
                 tr("含本學期", "incl. this term"))
        }
    }

    private func stat(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Current term

    private var termTable: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(tr("課程", "Course")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("學分", "Credits")).frame(width: 60)
                    Text(tr("分數", "Score")).frame(width: 70)
                    Text(tr("等第", "Grade")).frame(width: 80)
                    Text(tr("績點", "Points")).frame(width: 44)
                    Spacer().frame(width: 22)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach($book.entries) { $e in
                    HStack {
                        TextField(tr("課程名稱", "Course name"), text: $e.courseName).frame(maxWidth: .infinity)
                        TextField("", value: $e.credits, format: .number).frame(width: 60).multilineTextAlignment(.trailing)
                        TextField("—", value: Binding(get: { e.score }, set: { v in
                            e.score = v.map { min(max($0, 0), 100) }
                            if let s = e.score { e.letterGrade = GradeBand.forScore(s).letter }
                        }), format: .number).frame(width: 70).multilineTextAlignment(.trailing)
                        Picker("", selection: Binding(get: { e.band?.letter ?? "" }, set: { v in
                            e.letterGrade = v.isEmpty ? nil : v
                            e.score = nil
                        })) {
                            Text("—").tag("")
                            ForEach(GradeBand.scale, id: \.letter) { Text($0.letter).tag($0.letter) }
                        }
                        .labelsHidden().frame(width: 80)
                        Text(e.band.map { String(format: "%.1f", $0.points) } ?? "—").monospacedDigit().frame(width: 44)
                        Button { book.entries.removeAll { $0.id == e.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).frame(width: 22).help(tr("刪除", "Remove"))
                    }
                }
                if book.entries.isEmpty {
                    Text(tr("加入這學期的課，輸入分數或等第即可試算。", "Add this term's courses and enter a score or letter grade."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button { book.entries.append(GradeEntry(courseName: "", credits: 3, score: nil, letterGrade: nil)) } label: {
                        Label(tr("新增課程", "Add course"), systemImage: "plus")
                    }
                    Button { importTimetable() } label: { Label(tr("從課表匯入", "Import from timetable"), systemImage: "calendar.badge.plus") }
                        .disabled(model.courses.isEmpty)
                    Spacer()
                    if !book.entries.isEmpty {
                        Button(tr("清空", "Clear"), role: .destructive) { book.entries = [] }
                    }
                }
                .buttonStyle(.borderless)
            }
        } label: {
            Label(tr("本學期試算", "This term"), systemImage: "function")
        }
    }

    private func importTimetable() {
        let existing = Set(book.entries.map(\.courseName))
        for c in model.courses where c.credits > 0 && !existing.contains(c.name(model.language)) {
            book.entries.append(GradeEntry(courseName: c.name(model.language), credits: c.credits, score: nil, letterGrade: nil))
        }
    }

    // MARK: History

    private var history: some View {
        let rows = GPACalculator.history(book)
        return GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                if rows.count >= 1 {
                    Chart {
                        ForEach(rows) { r in
                            LineMark(x: .value("Term", r.record.name), y: .value("GPA", r.record.gpa))
                                .foregroundStyle(by: .value("Series", tr("學期 GPA", "Term GPA")))
                                .symbol(.circle)
                            LineMark(x: .value("Term", r.record.name), y: .value("GPA", r.cumulative))
                                .foregroundStyle(by: .value("Series", tr("累計 GPA", "Cumulative")))
                                .symbol(.square)
                        }
                    }
                    .chartYScale(domain: 0...4.3)
                    .chartForegroundStyleScale([tr("學期 GPA", "Term GPA"): model.theme.accent, tr("累計 GPA", "Cumulative"): Color.secondary])
                    .frame(height: 180)
                }
                ForEach(rows) { r in
                    Button { editingSemester = r.record } label: {
                        HStack {
                            Text(r.record.name).frame(maxWidth: .infinity, alignment: .leading)
                            Text(String(format: "%.2f", r.record.gpa)).monospacedDigit().frame(width: 60)
                            Text(formatCredits(r.record.credits) + tr(" 學分", " cr")).frame(width: 70)
                            Text(tr("累計 ", "cum. ") + String(format: "%.2f", r.cumulative)).monospacedDigit().foregroundStyle(.secondary).frame(width: 90)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button { addingSemester = true } label: { Label(tr("新增已完成學期", "Add finished term"), systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
        } label: {
            Label(tr("歷年成績", "Past terms"), systemImage: "chart.line.uptrend.xyaxis")
        }
    }

    private var baseline: some View {
        GroupBox {
            HStack(spacing: 16) {
                LabeledContent(tr("先前累計 GPA", "Previous GPA")) {
                    TextField("—", value: $book.baselineGpa, format: .number.precision(.fractionLength(0...2))).frame(width: 70)
                }
                LabeledContent(tr("先前已修學分", "Previous credits")) {
                    TextField("—", value: $book.baselineCredits, format: .number).frame(width: 70)
                }
                Spacer()
            }
            Text(tr("如果不想逐學期輸入，可直接填成績單上的累計 GPA 與學分。", "Instead of entering every term, you can type the cumulative GPA and credits from your transcript."))
                .font(.caption).foregroundStyle(.secondary)
        } label: {
            Label(tr("起始資料（選填）", "Starting point (optional)"), systemImage: "flag")
        }
    }

    private var scaleReference: some View {
        DisclosureGroup(tr("清大等第與績點對照", "NTHU grade scale")) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                ForEach(GradeBand.scale, id: \.letter) { b in
                    GridRow {
                        Text(b.letter).font(.body.weight(.semibold))
                        Text(b.minimum == 0 ? "< 60" : "≥ \(Int(b.minimum))").monospacedDigit()
                        Text(String(format: "%.1f", b.points)).monospacedDigit()
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

struct SemesterEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var record: SemesterRecord
    var onSave: (SemesterRecord) -> Void
    var delete: (String) -> Void
    @State private var hasCumulative = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("學期名稱（如 114-1）", "Term name (e.g. 114-1)"), text: $record.name)
                TextField(tr("學期 GPA", "Term GPA"), value: $record.gpa, format: .number.precision(.fractionLength(0...2)))
                TextField(tr("學分", "Credits"), value: $record.credits, format: .number)
                Toggle(tr("填寫成績單上的累計 GPA", "Use transcript cumulative GPA"), isOn: $hasCumulative)
                if hasCumulative {
                    TextField(tr("累計 GPA", "Cumulative GPA"), value: Binding(get: { record.cumulativeGpa ?? 0 }, set: { record.cumulativeGpa = $0 }),
                              format: .number.precision(.fractionLength(0...2)))
                }
                Button(tr("刪除此學期", "Delete term"), role: .destructive) { delete(record.id); dismiss() }
            }
            .formStyle(.grouped)
            .navigationTitle(tr("學期成績", "Term"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("儲存", "Save")) {
                        record.gpa = min(max(record.gpa, 0), 4.3)
                        if !hasCumulative { record.cumulativeGpa = nil }
                        onSave(record); dismiss()
                    }
                    .disabled(record.name.trimmingCharacters(in: .whitespaces).isEmpty || record.credits <= 0)
                }
            }
            .onAppear { hasCumulative = record.cumulativeGpa != nil }
        }
        .frame(minWidth: 380, minHeight: 320)
    }
}
