import SwiftUI

/// 外觀與設定: language, light/dark/黑白, accent, course palette, bus line colours.
struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section(tr("語言", "Language")) {
                Picker(tr("介面語言", "Interface language"), selection: $model.settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
            }

            Section {
                Picker(tr("外觀", "Appearance"), selection: $model.settings.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle(tr("黑白模式", "Black & white mode"), isOn: $model.settings.monochrome)
                Picker(tr("主題色", "Accent color"), selection: $model.settings.accentMode) {
                    ForEach(AccentMode.allCases) { mode in
                        Label {
                            Text(mode.label)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .foregroundStyle(Color(hex: mode == .custom ? model.settings.accentHex : accentPreviewHex(mode)))
                        }
                        .tag(mode)
                    }
                }
                .disabled(model.settings.monochrome)
                if model.settings.accentMode == .custom {
                    ColorPicker(tr("自訂主題色", "Custom accent"), selection: hexBinding(\.accentHex), supportsOpacity: false)
                        .disabled(model.settings.monochrome)
                }
                HStack {
                    ColorPicker(tr("背景色", "Background color"), selection: Binding(
                        get: { Color(hex: model.settings.backgroundHex ?? "#FFFFFF") },
                        set: { model.settings.backgroundHex = $0.hexString }), supportsOpacity: false)
                    if model.settings.backgroundHex != nil {
                        Button(tr("清除", "Clear")) { model.settings.backgroundHex = nil }
                    }
                }
            } header: {
                Text(tr("外觀", "Appearance"))
            } footer: {
                Text(tr("黑白模式會把課表、公車路線與小工具的所有顏色轉為灰階。", "Black & white mode turns every timetable, bus line and widget colour into grayscale."))
            }

            Section(tr("課表配色", "Timetable palette")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(ColorPalette.presets) { palette in
                        PaletteCard(name: palette.name, colors: palette.colors, selected: model.settings.paletteID == palette.id) {
                            model.settings.paletteID = palette.id
                        }
                    }
                    PaletteCard(name: tr("自訂", "Custom"), colors: model.settings.customPalette,
                                selected: model.settings.paletteID == ColorPalette.customID) {
                        model.settings.paletteID = ColorPalette.customID
                    }
                }
                .padding(.vertical, 4)

                if model.settings.paletteID == ColorPalette.customID {
                    HStack(spacing: 6) {
                        ForEach(model.settings.customPalette.indices, id: \.self) { i in
                            ColorPicker("", selection: Binding(
                                get: { Color(hex: model.settings.customPalette[i]) },
                                set: { model.settings.customPalette[i] = $0.hexString }), supportsOpacity: false)
                                .labelsHidden()
                        }
                        Button { model.settings.customPalette.append(model.settings.palette.randomElement() ?? "#888888") } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.plain)
                        if model.settings.customPalette.count > 1 {
                            Button { model.settings.customPalette.removeLast() } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.plain)
                        }
                    }
                }
                if !model.settings.courseColors.isEmpty {
                    Button(tr("清除 \(model.settings.courseColors.count) 個課程的自訂顏色", "Reset \(model.settings.courseColors.count) per-course colours")) {
                        model.settings.courseColors = [:]
                    }
                }
                Toggle(tr("課表顯示週末", "Show weekend columns"), isOn: $model.settings.showWeekend)
            }

            Section(tr("公車路線顏色", "Bus line colours")) {
                ForEach(BusLine.allCases) { line in
                    ColorPicker(line.name, selection: Binding(
                        get: { Color(hex: model.theme.lineHex(line)) },
                        set: { model.settings.busLineColors[line.rawValue] = $0.hexString }), supportsOpacity: false)
                }
                Button(tr("恢復預設顏色", "Restore defaults")) { model.settings.busLineColors = BusLine.defaultColors }
            }

            Section {
                Toggle(tr("即將上課提醒", "Remind before class starts"), isOn: $model.settings.notifyClassStart)
                if model.settings.notifyClassStart {
                    ReminderListEditor(seconds: Binding(
                        get: { model.settings.classStartReminders ?? [model.settings.classStartLead * 60] },
                        set: { model.settings.classStartReminders = $0 }),
                        tag: "start", label: { tr("上課前 \($0)", "\($0) before class") })
                }
                Toggle(tr("即將下課提醒", "Remind before class ends"), isOn: $model.settings.notifyClassEnd)
                if model.settings.notifyClassEnd {
                    ReminderListEditor(seconds: Binding(
                        get: { model.settings.classEndReminders ?? [model.settings.classEndLead * 60] },
                        set: { model.settings.classEndReminders = $0 }),
                        tag: "end", label: { tr("下課前 \($0)", "\($0) before the end") })
                }
                Button(tr("傳送測試通知", "Send test notification")) {
                    Task { await ClassNotifier.shared.sendTest(settings: model.settings) }
                }
            } header: {
                Text(tr("上課／下課通知", "Class notifications"))
            } footer: {
                Text(tr("通知會出現在螢幕右上角，關閉 App 也會照常提醒。下課通知會附上下一堂課的時間與教室。若沒有跳出，請到「系統設定 → 通知 → NTHUMate」開啟。",
                        "Banners appear at the top-right of the screen, even when the app is closed. End-of-class banners include your next class. If nothing shows, enable NTHUMate in System Settings → Notifications."))
            }

            Section {
                Toggle(tr("使用 NTHUMods 服務", "Use NTHUMods services"), isOn: $model.settings.useNTHUModsAPI)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("直接連到學校與原始來源（不經過 NTHUMods）", "Connected directly to the original sources")).font(.caption.weight(.semibold))
                    ForEach([DataSource.affairsBus, .academicCalendar, .openCourseData, .nthusa, .peo, .library, .wipepay, .youbike, .openMeteo, .osm], id: \.self) { s in
                        Label(s.name, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                    }
                    Text(tr("App 內建：市區公車與國道客運時刻表、校園地圖、系所名稱、洗衣機清單", "Bundled in the app: city & intercity bus timetables, campus map, department names, laundry machine list"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("只有 NTHUMods 提供（關閉後停用）", "Only from NTHUMods (disabled when off)")).font(.caption.weight(.semibold))
                    Text(tr("修課人數與選課率、非本學期課程、課程大綱、成績統計、歷年開課、課程模組、課程洞察、課程變更、社群課表、PTT 心得、校門口公車即時動態",
                            "Enrolment & fill rate, other semesters' courses, syllabus, grade statistics, past offerings, modules, insights, changes, community timetables, PTT reviews, live gate-bus tracking"))
                        .font(.caption).foregroundStyle(model.settings.useNTHUModsAPI ? Color.secondary : Color.orange)
                }
            } header: {
                Text(tr("資料來源", "Data sources"))
            } footer: {
                Text(tr("開啟時，學校有提供的資料一律先直連原始來源，失敗時才改用 NTHUMods；學校沒有公開的資料才使用 NTHUMods。",
                        "When on, original sources are always tried first and NTHUMods is only a fallback, plus the features only it provides."))
            }

            LaunchSettingsSection()

            MenuBarSettingsSection()

            Section(tr("桌面小工具", "Desktop widgets")) {
                Text(tr("在桌面按右鍵 → 編輯小工具，搜尋「NTHUMate」即可加入公車、課表、行事曆小工具。小工具會跟隨這裡的語言與配色。",
                        "Right-click the desktop → Edit Widgets and search “NTHUMate” to add bus, timetable and schedule widgets. Widgets follow the language and colours set here."))
                    .font(.callout).foregroundStyle(.secondary)
                Button(tr("立即更新小工具", "Refresh widgets now")) { model.reloadWidgets() }
            }

            Section {
                LabeledContent(tr("版本", "Version"), value: AppConstants.appVersion)
                Link(destination: AppConstants.repoURL) {
                    Label(tr("GitHub 專案：Yucheng0208/NTHUMate", "GitHub: Yucheng0208/NTHUMate"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Link(destination: AppConstants.issuesURL) {
                    Label(tr("回報問題或建議", "Report an issue or suggestion"), systemImage: "exclamationmark.bubble")
                }
                Link(destination: AppConstants.releasesURL) {
                    Label(tr("下載最新版本", "Latest releases"), systemImage: "arrow.down.circle")
                }
                Link(destination: URL(string: "https://nthumods.com")!) {
                    Label(tr("以 NTHUMods 為基礎開發", "Built on NTHUMods"), systemImage: "heart")
                }
            } header: {
                Text(tr("關於 NTHUMate", "About NTHUMate"))
            } footer: {
                Text(tr("GPL-3.0 授權。NTHUMate 不是清華大學官方 App。", "Licensed under GPL-3.0. NTHUMate is not an official NTHU app."))
            }

            Section {
                Button(tr("重設所有外觀設定", "Reset all appearance settings"), role: .destructive) {
                    let keep = model.settings
                    var fresh = AppSettings()
                    fresh.language = keep.language
                    fresh.periods = keep.periods
                    model.settings = fresh
                }
            } footer: {
                Text(tr("資料來源：NTHUMods API（api.nthumods.com）", "Data: NTHUMods API (api.nthumods.com)"))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tr("外觀與設定", "Appearance & Settings"))
            .sourceFooter(.localOnly)
    }

    private func accentPreviewHex(_ mode: AccentMode) -> String {
        var s = model.settings
        s.accentMode = mode
        return s.resolvedAccentHex
    }

    private func hexBinding(_ keyPath: WritableKeyPath<AppSettings, String>) -> Binding<Color> {
        Binding(get: { Color(hex: model.settings[keyPath: keyPath]) },
                set: { model.settings[keyPath: keyPath] = $0.hexString })
    }
}

struct PaletteCard: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let colors: [String]
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(Array(colors.prefix(8).enumerated()), id: \.offset) { _, hex in
                        Rectangle().fill(model.theme.color(hex))
                    }
                }
                .frame(height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                Text(name).font(.caption)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? model.theme.accent : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 節次時間表: edit start/end of each period and choose which appear on the grid.
struct PeriodSettingsScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text(tr("節次", "Period")).font(.caption).foregroundStyle(.secondary)
                        Text(tr("開始", "Start")).font(.caption).foregroundStyle(.secondary)
                        Text(tr("結束", "End")).font(.caption).foregroundStyle(.secondary)
                        Text(tr("顯示", "Show")).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach($model.settings.periods) { $period in
                        GridRow {
                            Text(period.label).font(.body.monospaced().weight(.semibold)).frame(width: 40, alignment: .leading)
                            DatePicker("", selection: timeBinding($period.start), displayedComponents: .hourAndMinute).labelsHidden()
                            DatePicker("", selection: timeBinding($period.end), displayedComponents: .hourAndMinute).labelsHidden()
                            Toggle("", isOn: $period.isVisible).labelsHidden()
                        }
                        .foregroundStyle(period.end <= period.start ? .red : .primary)
                    }
                }
            } header: {
                Text(tr("節次時間表", "Period times"))
            } footer: {
                Text(tr("修改後課表、小工具與「下一堂」提醒都會使用新的時間。關閉「顯示」可在課表中隱藏不常用的節次（如中午 N 節或晚上節次）。",
                        "Timetable, widgets and “Up next” use these times. Turn off “Show” to hide rarely-used periods (e.g. noon N or evening periods) from the grid."))
            }
            Section {
                Button(tr("恢復清華預設節次", "Restore NTHU default times")) { model.settings.periods = PeriodTime.nthuDefault }
                Button(tr("只顯示 1–9 節", "Show periods 1–9 only")) {
                    for i in model.settings.periods.indices {
                        model.settings.periods[i].isVisible = !["n", "a", "b", "c", "d"].contains(model.settings.periods[i].code)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tr("節次時間表", "Period Times"))
            .sourceFooter(.localOnly)
    }

    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: { Date().campusDate(atMinutes: minutes.wrappedValue) },
                set: { minutes.wrappedValue = $0.campusMinutesOfDay })
    }
}


/// Several reminders, each a lead time from 0 (on time) to 2 hours, in 30-second steps below 2 minutes.
struct ReminderListEditor: View {
    @Binding var seconds: [Int]
    /// Keeps the start and end lists' rows apart when both sit in one Form section.
    let tag: String
    let label: (String) -> String

    var body: some View {
        ForEach(seconds.indices.map { ReminderRowID(tag: tag, index: $0) }) { row in
            let i = row.index
            HStack {
                Stepper {
                    Text(seconds[i] == 0 ? tr("準時提醒", "On time") : label(ClassNotifier.leadText(seconds[i])))
                        .monospacedDigit()
                } onIncrement: {
                    seconds[i] = min(7200, seconds[i] + step(up: seconds[i]))
                } onDecrement: {
                    seconds[i] = max(0, seconds[i] - step(down: seconds[i]))
                }
                if seconds.count > 1 {
                    Button { seconds.remove(at: i) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(tr("移除這個提醒", "Remove this reminder"))
                }
            }
        }
        if seconds.count < AppSettings.maxReminders {
            Button {
                // A new reminder a bit closer to class than the closest one so far.
                let closest = seconds.min() ?? 600
                seconds.append(closest > 60 ? max(30, closest / 2 / 30 * 30) : 0)
            } label: { Label(tr("新增提醒", "Add reminder"), systemImage: "plus.circle") }
            .buttonStyle(.borderless)
        }
    }

    /// 30 s steps under 2 min, 1 min under 10 min, then 5 min.
    private func step(up v: Int) -> Int { v < 120 ? 30 : (v < 600 ? 60 : 300) }
    private func step(down v: Int) -> Int { v <= 120 ? 30 : (v <= 600 ? 60 : 300) }
}

private struct ReminderRowID: Hashable, Identifiable {
    let tag: String
    let index: Int
    var id: String { "\(tag)-\(index)" }
}
