import SwiftUI

/// 畢業規劃: requirement categories with credit targets, courses with a status, overall progress.
struct PlannerScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var plan = SharedStorage.loadPlan() ?? GraduationPlan.template
    @State private var editingFolder: PlannerFolder?
    @State private var addingTo: AddTarget?
    @State private var editingItem: PlannerItem?
    @State private var importedCount: Int?

    struct AddTarget: Identifiable { let folderID: String?; var id: String { folderID ?? "-" } }

    private var sortedFolders: [PlannerFolder] { plan.folders.sorted { $0.order < $1.order } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    overview
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(sortedFolders) { folder in folderCard(folder) }
                        let unsorted = plan.items(in: nil)
                        if !unsorted.isEmpty { folderCard(nil, items: unsorted) }
                    }
                    Text(tr("這是本機版畢業規劃，資料存在這台 Mac。各類別的學分門檻請依系上的畢業學分表調整。",
                            "This planner is stored on this Mac. Set each category's credit requirement from your department's graduation requirements."))
                        .font(.caption).foregroundStyle(.secondary)
                    Link(tr("註冊組：各系畢業學分表", "Registrar: graduation requirements by department"),
                         destination: URL(string: "https://registra.site.nthu.edu.tw/p/412-1211-1826.php?Lang=zh-tw")!)
                        .font(.caption)
                }
                .padding()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                WrappingFilterBar {
                    Button { importTimetable() } label: { Label(tr("從課表匯入", "Import timetable"), systemImage: "calendar.badge.plus") }
                    Button { editingFolder = PlannerFolder(title: "", order: (plan.folders.map(\.order).max() ?? 0) + 1) } label: {
                        Label(tr("新增類別", "Add category"), systemImage: "folder.badge.plus")
                    }
                    Button { addingTo = AddTarget(folderID: nil) } label: { Label(tr("新增課程", "Add course"), systemImage: "plus") }
                    if let n = importedCount { Text(tr("已匯入 \(n) 門", "Imported \(n)")).font(.caption).foregroundStyle(.green) }
                }
            }
            .navigationTitle(tr("畢業規劃", "Graduation Planner"))
            .sourceFooter(.localOnly, .openCourseData, .nthumods)
            .onChange(of: plan) { _, new in SharedStorage.savePlan(new) }
            .sheet(item: $editingFolder) { f in
                FolderEditor(folder: f) { saved in
                    if let i = plan.folders.firstIndex(where: { $0.id == saved.id }) { plan.folders[i] = saved } else { plan.folders.append(saved) }
                } delete: { id in
                    plan.folders.removeAll { $0.id == id }
                    for i in plan.items.indices where plan.items[i].folderID == id { plan.items[i].folderID = nil }
                }
            }
            .sheet(item: $addingTo) { t in
                PlannerAddSheet(folderID: t.folderID, folders: sortedFolders) { items in plan.items += items }
            }
            .sheet(item: $editingItem) { item in
                ItemEditor(item: item, folders: sortedFolders) { saved in
                    if let i = plan.items.firstIndex(where: { $0.id == saved.id }) { plan.items[i] = saved }
                } delete: { id in plan.items.removeAll { $0.id == id } }
            }
        }
    }

    // MARK: Overview

    private var overview: some View {
        let done = plan.credits(.completed), doing = plan.credits(.inProgress), planned = plan.credits(.planned)
        let req = max(plan.requiredCredits, 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                TextField(tr("我的畢業規劃（如 資工系 115 級）", "My plan (e.g. CS class of 2029)"), text: $plan.title)
                    .textFieldStyle(.plain).font(.title2.weight(.semibold))
                Spacer()
                Text(tr("畢業學分", "Required")).foregroundStyle(.secondary)
                TextField("", value: $plan.requiredCredits, format: .number).frame(width: 56).multilineTextAlignment(.trailing)
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(model.theme.color(PlannerItemStatus.completed.colorHex)).frame(width: g.size.width * min(done / req, 1))
                    Rectangle().fill(model.theme.color(PlannerItemStatus.inProgress.colorHex)).frame(width: g.size.width * min(doing / req, max(0, 1 - done / req)))
                    Rectangle().fill(model.theme.color(PlannerItemStatus.planned.colorHex).opacity(0.6))
                        .frame(width: g.size.width * min(planned / req, max(0, 1 - (done + doing) / req)))
                    Spacer(minLength: 0)
                }
                .background(Color.secondary.opacity(0.15))
                .clipShape(Capsule())
            }
            .frame(height: 12)
            HStack(spacing: 16) {
                legend(.completed, done); legend(.inProgress, doing); legend(.planned, planned)
                Spacer()
                let remaining = max(0, plan.requiredCredits - done - doing)
                Text(remaining == 0 ? tr("已達畢業學分 🎓", "Requirement met 🎓") : tr("還差 \(formatCredits(remaining)) 學分", "\(formatCredits(remaining)) credits to go"))
                    .font(.callout.weight(.semibold))
            }
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func legend(_ s: PlannerItemStatus, _ v: Double) -> some View {
        HStack(spacing: 4) {
            Circle().fill(model.theme.color(s.colorHex)).frame(width: 8, height: 8)
            Text("\(s.name) \(formatCredits(v))").font(.caption).monospacedDigit()
        }
    }

    // MARK: Folder card

    private func folderCard(_ folder: PlannerFolder?, items given: [PlannerItem]? = nil) -> some View {
        let items = given ?? plan.items(in: folder)
        let unit = folder?.metric == .courses ? tr(" 門", "") : tr(" 學分", " cr")
        let earned = folder.map { plan.value(of: $0, statuses: [.completed, .inProgress]) } ?? items.filter { $0.status == .completed || $0.status == .inProgress }.reduce(0) { $0 + $1.credits }
        let target = folder?.min ?? 0
        let met = target > 0 && earned >= target
        let over = (folder?.max ?? 0) > 0 && earned > folder!.max
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                RoundedRectangle(cornerRadius: 2).fill(model.theme.color(folder?.colorHex ?? "#9E9E9E")).frame(width: 4, height: 18)
                Text(folder?.title ?? tr("未分類", "Unsorted")).font(.headline).lineLimit(1)
                Spacer()
                if met { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green).help(tr("已達門檻", "Requirement met")) }
                if over { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(tr("超過上限，多的學分可能不計入", "Over the maximum")) }
                if let folder {
                    Button { editingFolder = folder } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(.borderless).help(tr("編輯類別", "Edit category"))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formatCredits(earned)).font(.title2.weight(.bold)).monospacedDigit()
                Text(target > 0 ? "/ \(formatCredits(target))\(unit)" : unit).foregroundStyle(.secondary)
                if let f = folder, f.max > 0 { Text(tr("（上限 \(formatCredits(f.max))）", " (max \(formatCredits(f.max)))")).font(.caption).foregroundStyle(.secondary) }
            }
            if target > 0 {
                LevelBar(ratio: earned / target, colorHex: met ? "#43A047" : (folder?.colorHex ?? "#9E9E9E"), theme: model.theme)
            }
            Divider()
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.status.icon).foregroundStyle(model.theme.color(item.status.colorHex))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).font(.callout).lineLimit(1)
                        if let s = item.semester { Text("\(s.prefix(3))-\(s.dropFirst(3).prefix(1))").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(formatCredits(item.credits)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingItem = item }
                .contextMenu {
                    ForEach(PlannerItemStatus.allCases) { s in
                        Button(s.name) { setStatus(item.id, s) }
                    }
                    Divider()
                    Menu(tr("移到…", "Move to…")) {
                        ForEach(sortedFolders) { f in Button(f.title) { move(item.id, to: f.id) } }
                        Button(tr("未分類", "Unsorted")) { move(item.id, to: nil) }
                    }
                    Button(tr("刪除", "Delete"), role: .destructive) { plan.items.removeAll { $0.id == item.id } }
                }
            }
            if items.isEmpty { Text(tr("尚無課程", "No courses yet")).font(.caption).foregroundStyle(.secondary) }
            Button { addingTo = AddTarget(folderID: folder?.id) } label: { Label(tr("新增課程", "Add course"), systemImage: "plus") }
                .buttonStyle(.borderless).font(.caption)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func setStatus(_ id: String, _ s: PlannerItemStatus) {
        if let i = plan.items.firstIndex(where: { $0.id == id }) { plan.items[i].status = s }
    }

    private func move(_ id: String, to folder: String?) {
        if let i = plan.items.firstIndex(where: { $0.id == id }) { plan.items[i].folderID = folder }
    }

    /// Adds every course saved in the timetable (all semesters). Past terms → completed, current → in progress.
    private func importTimetable() {
        let known = Set(plan.items.compactMap(\.rawID))
        let current = model.semesterID
        var added = 0
        for (semester, ids) in model.selections {
            for id in ids where !known.contains(id) {
                guard let c = model.courseCache[id] else { continue }
                let status: PlannerItemStatus = semester < current ? .completed : semester == current ? .inProgress : .planned
                plan.items.append(PlannerItem(title: c.name(model.language), credits: c.credits, rawID: id, semester: semester, status: status,
                                              folderID: guessFolder(for: c)))
                added += 1
            }
        }
        importedCount = added
    }

    /// Rough category guess: GE courses into the GE folders, everything else unsorted.
    private func guessFolder(for c: Course) -> String? {
        let dept = c.department.trimmingCharacters(in: .whitespaces)
        if dept == "GE" || dept == "GEC" { return plan.folders.first { $0.title.contains("通識") }?.id }
        if dept == "PE" || dept == "LANG" { return plan.folders.first { $0.title.contains("校定") }?.id }
        return nil
    }
}

// MARK: - Sheets

struct FolderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var folder: PlannerFolder
    var onSave: (PlannerFolder) -> Void
    var delete: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("類別名稱（如 系定必修）", "Category (e.g. Required)"), text: $folder.title)
                Picker(tr("計算方式", "Count by"), selection: $folder.metric) {
                    Text(tr("學分", "Credits")).tag(PlannerFolder.Metric.credits)
                    Text(tr("門數", "Courses")).tag(PlannerFolder.Metric.courses)
                }
                .pickerStyle(.segmented)
                TextField(tr("最低門檻（0 = 不限）", "Minimum (0 = none)"), value: $folder.min, format: .number)
                TextField(tr("上限（0 = 不限）", "Maximum (0 = none)"), value: $folder.max, format: .number)
                ColorPicker(tr("顏色", "Colour"), selection: Binding(get: { Color(hex: folder.colorHex) }, set: { folder.colorHex = $0.hexString }), supportsOpacity: false)
                Button(tr("刪除類別（課程移到未分類）", "Delete category (courses become unsorted)"), role: .destructive) { delete(folder.id); dismiss() }
            }
            .formStyle(.grouped)
            .navigationTitle(tr("畢業學分類別", "Requirement category"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("儲存", "Save")) { onSave(folder); dismiss() }.disabled(folder.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .frame(minWidth: 400, minHeight: 360)
    }
}

struct ItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var item: PlannerItem
    let folders: [PlannerFolder]
    var onSave: (PlannerItem) -> Void
    var delete: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("課程名稱", "Course"), text: $item.title)
                TextField(tr("學分", "Credits"), value: $item.credits, format: .number)
                Picker(tr("狀態", "Status"), selection: $item.status) {
                    ForEach(PlannerItemStatus.allCases) { Label($0.name, systemImage: $0.icon).tag($0) }
                }
                Picker(tr("類別", "Category"), selection: $item.folderID) {
                    Text(tr("未分類", "Unsorted")).tag(String?.none)
                    ForEach(folders) { Text($0.title).tag(Optional($0.id)) }
                }
                TextField(tr("學期（如 11510）", "Semester (e.g. 11510)"), text: Binding(get: { item.semester ?? "" }, set: { item.semester = $0.isEmpty ? nil : $0 }))
                TextField(tr("備註", "Note"), text: $item.note)
                if let id = item.rawID { LabeledContent(tr("科號", "Course ID"), value: id) }
                Button(tr("刪除", "Delete"), role: .destructive) { delete(item.id); dismiss() }
            }
            .formStyle(.grouped)
            .navigationTitle(item.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("儲存", "Save")) { onSave(item); dismiss() } }
            }
        }
        .frame(minWidth: 400, minHeight: 380)
    }
}

/// Add courses manually or by searching the semester catalogue.
struct PlannerAddSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let folderID: String?
    let folders: [PlannerFolder]
    var onAdd: ([PlannerItem]) -> Void

    @State private var title = ""
    @State private var credits: Double = 3
    @State private var status = PlannerItemStatus.planned
    @State private var folder: String?
    @State private var query = ""
    @State private var semester = ""
    @State private var results: [Course] = []

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("分類與狀態", "Category & status")) {
                    Picker(tr("類別", "Category"), selection: $folder) {
                        Text(tr("未分類", "Unsorted")).tag(String?.none)
                        ForEach(folders) { Text($0.title).tag(Optional($0.id)) }
                    }
                    Picker(tr("狀態", "Status"), selection: $status) {
                        ForEach(PlannerItemStatus.allCases) { Text($0.name).tag($0) }
                    }
                }
                Section(tr("搜尋課程", "Search courses")) {
                    HStack {
                        SemesterMenu(semester: $semester)
                        TextField(tr("課名、老師或科號", "Name, teacher or number"), text: $query)
                    }
                    ForEach(results.prefix(20)) { c in
                        Button {
                            onAdd([PlannerItem(title: c.name(model.language), credits: c.credits, rawID: c.rawID, semester: c.semester, status: status, folderID: folder)])
                            dismiss()
                        } label: {
                            HStack {
                                Text(c.name(model.language))
                                Spacer()
                                Text("\(c.code) · \(c.creditsText)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section(tr("或手動輸入", "Or enter manually")) {
                    TextField(tr("課程名稱（如 抵免：微積分）", "Course name"), text: $title)
                    TextField(tr("學分", "Credits"), value: $credits, format: .number)
                    Button(tr("加入", "Add")) {
                        onAdd([PlannerItem(title: title, credits: credits, status: status, folderID: folder)])
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(tr("新增課程", "Add course"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel")) { dismiss() } } }
            .onAppear { folder = folderID; if semester.isEmpty { semester = model.semesterID } }
            .task(id: "\(query)|\(semester)") {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard !q.isEmpty, !semester.isEmpty else { results = []; return }
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                let all = (try? await CourseCatalogStore.shared.courses(semester: semester)) ?? []
                let lower = q.lowercased()
                results = all.map(\.course).filter { c in
                    ([c.rawID, c.code, c.nameZh, c.nameEn] + c.teacherZh).contains { $0.lowercased().contains(lower) }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}
