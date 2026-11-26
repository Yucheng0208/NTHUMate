import SwiftUI

enum AppearanceMode: String, CaseIterable, Codable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var label: String {
        switch self {
        case .system: return tr("跟隨系統", "System")
        case .light: return tr("淺色", "Light")
        case .dark: return tr("深色", "Dark")
        }
    }
}

/// Where the accent (主題色) comes from.
enum AccentMode: String, CaseIterable, Codable, Identifiable {
    case system, white, dark, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return tr("跟隨系統", "System")
        case .white: return "White"
        case .dark: return "Dark"
        case .custom: return tr("自訂", "Custom")
        }
    }

    static let whiteHex = "#FFFFFF"
    static let darkHex = "#1C1C1E"

    /// The macOS accent colour chosen in System Settings › Appearance.
    static var systemHex: String {
        #if canImport(AppKit)
        let ns = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return RGB(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent)).hex
        #else
        return "#007AFF"
        #endif
    }
}

/// One class period ("節次"). Times are minutes since midnight and can be edited by the user.
struct PeriodTime: Codable, Hashable, Identifiable {
    var code: String
    var start: Int
    var end: Int
    var isVisible: Bool = true

    var id: String { code }
    var label: String { code.uppercased() }
    var rangeText: String { "\(clockString(fromMinutes: start))–\(clockString(fromMinutes: end))" }

    /// NTHU's official period table (same as `scheduleTimeSlots` in the web app).
    static let nthuDefault: [PeriodTime] = [
        ("1", "08:00", "08:50"), ("2", "09:00", "09:50"), ("3", "10:10", "11:00"),
        ("4", "11:10", "12:00"), ("n", "12:10", "13:00"), ("5", "13:20", "14:10"),
        ("6", "14:20", "15:10"), ("7", "15:30", "16:20"), ("8", "16:30", "17:20"),
        ("9", "17:30", "18:20"), ("a", "18:30", "19:20"), ("b", "19:30", "20:20"),
        ("c", "20:30", "21:20"), ("d", "21:30", "22:20"),
    ].map { PeriodTime(code: $0.0, start: minutes(fromClock: $0.1)!, end: minutes(fromClock: $0.2)!) }
}

struct ColorPalette: Identifiable, Hashable {
    let id: String
    let name: String
    let colors: [String]

    /// Same palettes as `timetableColors` in @courseweb/shared.
    static let presets: [ColorPalette] = [
        .init(id: "ashes", name: "Ashes", colors: ["#c7ae95", "#c7c795", "#aec795", "#95c7ae", "#95aec7", "#ae95c7", "#c795ae", "#c79595"]),
        .init(id: "chalk", name: "Chalk", colors: ["#fb9fb1", "#eda987", "#ddb26f", "#acc267", "#12cfc0", "#6fc2ef", "#e1a3ee", "#deaf8f"]),
        .init(id: "eighties", name: "Eighties", colors: ["#f2777a", "#f99157", "#ffcc66", "#99cc99", "#66cccc", "#6699cc", "#cc99cc", "#d27b53"]),
        .init(id: "google", name: "Google", colors: ["#cc342b", "#f96a38", "#fba922", "#198844", "#3971ed", "#79a4f9", "#a36ac7", "#ec9998"]),
        .init(id: "mocha", name: "Mocha", colors: ["#cb6077", "#d28b71", "#f4bc87", "#beb55b", "#7bbda4", "#8ab3b5", "#a89bb9", "#bb9584"]),
        .init(id: "monokai", name: "Monokai", colors: ["#f92672", "#fd971f", "#f4bf75", "#a6e22e", "#a1efe4", "#66d9ef", "#ae81ff", "#cc6633"]),
        .init(id: "ocean", name: "Ocean", colors: ["#bf616a", "#d08770", "#ebcb8b", "#a3be8c", "#96b5b4", "#8fa1b3", "#b48ead", "#ab7967"]),
        .init(id: "paraiso", name: "Paraiso", colors: ["#ef6155", "#f99b15", "#fec418", "#48b685", "#5bc4bf", "#06b6ef", "#815ba4", "#e96ba8"]),
        .init(id: "railscasts", name: "Railscasts", colors: ["#da4939", "#cc7833", "#ffc66d", "#a5c261", "#519f50", "#6d9cbe", "#b6b3eb", "#bc9458"]),
        .init(id: "tomorrow", name: "Tomorrow", colors: ["#cc6666", "#de935f", "#f0c674", "#b5bd68", "#8abeb7", "#81a2be", "#b294bb", "#a3685a"]),
        .init(id: "twilight", name: "Twilight", colors: ["#cf6a4c", "#cda869", "#f9ee98", "#8f9d6a", "#afc4db", "#7587a6", "#9b859d", "#9b703f"]),
        .init(id: "mono", name: "Mono", colors: ["#1f1f1f", "#3d3d3d", "#5c5c5c", "#7a7a7a", "#999999", "#b8b8b8", "#2e2e2e", "#6b6b6b"]),
    ]

    static let customID = "custom"
}

/// Every user preference. Stored as one JSON blob in the App Group so widgets read the same values.
struct AppSettings: Codable, Equatable {
    var language: AppLanguage = .system
    var appearance: AppearanceMode = .system
    /// 黑白模式: every theme colour is converted to grayscale.
    var monochrome: Bool = false
    var accentMode: AccentMode = .custom
    /// Custom accent, used when `accentMode == .custom`. Read colours through `resolvedAccentHex`.
    var accentHex: String = "#7C4DFF"
    var backgroundHex: String? = nil
    var paletteID: String = "chalk"
    var customPalette: [String] = ColorPalette.presets[1].colors
    /// Per-course colour overrides, keyed by course raw_id or custom item id.
    var courseColors: [String: String] = [:]
    var busLineColors: [String: String] = BusLine.defaultColors
    var showWeekend: Bool = false
    var periods: [PeriodTime] = PeriodTime.nthuDefault
    var busCardColorsFromLine: Bool = true
    /// 上課／下課提醒 (macOS notification banners).
    var notifyClassStart: Bool = true
    var classStartLead: Int = 10
    var notifyClassEnd: Bool = true
    var classEndLead: Int = 5
    /// Several reminders per class, in seconds before it starts / ends (e.g. [600, 30]). nil = use the single
    /// minute value above (settings from older versions).
    var classStartReminders: [Int]? = nil
    var classEndReminders: [Int]? = nil
    /// Menu bar panel sections, in display order (only listed ones are shown).
    var menuBarSections: [String] = ["classes", "campusBus", "gateBus", "events"]
    /// What the menu bar item shows: classOrIcon, nextBus, classThenBus, iconOnly.
    var menuBarLabel: String = "classOrIcon"
    /// Hybrid mode: original sources are used directly; NTHUMods only for what has no other source.
    var useNTHUModsAPI: Bool = true
    /// Closing the main window keeps the app in the menu bar (no Dock icon).
    var keepInMenuBarOnClose: Bool = true
    /// Launch straight into the menu bar without opening the main window.
    var startInMenuBar: Bool = false

    init() {}

    // Tolerate settings written by older versions that lack newer keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        language = (try? c.decode(AppLanguage.self, forKey: .language)) ?? d.language
        appearance = (try? c.decode(AppearanceMode.self, forKey: .appearance)) ?? d.appearance
        monochrome = (try? c.decode(Bool.self, forKey: .monochrome)) ?? d.monochrome
        accentMode = (try? c.decode(AccentMode.self, forKey: .accentMode)) ?? d.accentMode
        accentHex = (try? c.decode(String.self, forKey: .accentHex)) ?? d.accentHex
        backgroundHex = try? c.decode(String.self, forKey: .backgroundHex)
        paletteID = (try? c.decode(String.self, forKey: .paletteID)) ?? d.paletteID
        customPalette = (try? c.decode([String].self, forKey: .customPalette)) ?? d.customPalette
        courseColors = (try? c.decode([String: String].self, forKey: .courseColors)) ?? d.courseColors
        busLineColors = (try? c.decode([String: String].self, forKey: .busLineColors)) ?? d.busLineColors
        showWeekend = (try? c.decode(Bool.self, forKey: .showWeekend)) ?? d.showWeekend
        periods = (try? c.decode([PeriodTime].self, forKey: .periods)) ?? d.periods
        busCardColorsFromLine = (try? c.decode(Bool.self, forKey: .busCardColorsFromLine)) ?? d.busCardColorsFromLine
        notifyClassStart = (try? c.decode(Bool.self, forKey: .notifyClassStart)) ?? d.notifyClassStart
        classStartLead = (try? c.decode(Int.self, forKey: .classStartLead)) ?? d.classStartLead
        notifyClassEnd = (try? c.decode(Bool.self, forKey: .notifyClassEnd)) ?? d.notifyClassEnd
        classEndLead = (try? c.decode(Int.self, forKey: .classEndLead)) ?? d.classEndLead
        classStartReminders = try? c.decode([Int].self, forKey: .classStartReminders)
        classEndReminders = try? c.decode([Int].self, forKey: .classEndReminders)
        menuBarSections = (try? c.decode([String].self, forKey: .menuBarSections)) ?? d.menuBarSections
        menuBarLabel = (try? c.decode(String.self, forKey: .menuBarLabel)) ?? d.menuBarLabel
        useNTHUModsAPI = (try? c.decode(Bool.self, forKey: .useNTHUModsAPI)) ?? d.useNTHUModsAPI
        keepInMenuBarOnClose = (try? c.decode(Bool.self, forKey: .keepInMenuBarOnClose)) ?? d.keepInMenuBarOnClose
        startInMenuBar = (try? c.decode(Bool.self, forKey: .startInMenuBar)) ?? d.startInMenuBar
    }

    var palette: [String] {
        if paletteID == ColorPalette.customID { return customPalette.isEmpty ? ColorPalette.presets[0].colors : customPalette }
        return ColorPalette.presets.first { $0.id == paletteID }?.colors ?? ColorPalette.presets[0].colors
    }

    /// The accent actually shown, after applying `accentMode`.
    var resolvedAccentHex: String {
        switch accentMode {
        case .system: return AccentMode.systemHex
        case .white: return AccentMode.whiteHex
        case .dark: return AccentMode.darkHex
        case .custom: return accentHex
        }
    }

    /// Seconds before class starts for each reminder, longest first, no duplicates.
    var startReminderSeconds: [Int] {
        get { Self.normalized(classStartReminders ?? [classStartLead * 60]) }
        set { classStartReminders = Self.normalized(newValue) }
    }

    var endReminderSeconds: [Int] {
        get { Self.normalized(classEndReminders ?? [classEndLead * 60]) }
        set { classEndReminders = Self.normalized(newValue) }
    }

    static let maxReminders = 5

    private static func normalized(_ list: [Int]) -> [Int] {
        Array(Set(list.map { max(0, min($0, 7200)) })).sorted(by: >).prefix(maxReminders).map { $0 }
    }

    var visiblePeriods: [PeriodTime] { periods.filter(\.isVisible) }

    func period(code: String) -> PeriodTime? {
        periods.first { $0.code.lowercased() == code.lowercased() }
    }
}

/// Converts stored hex values into SwiftUI colours, applying 黑白模式.
struct Theme {
    let settings: AppSettings

    func rgb(_ hex: String) -> RGB {
        let base = RGB(hex: hex) ?? RGB(r: 0.5, g: 0.5, b: 0.5)
        return settings.monochrome ? base.grayscale : base
    }

    func color(_ hex: String) -> Color { rgb(hex).color }

    /// Readable text colour (black or white) on top of `hex`.
    func onColor(_ hex: String) -> Color {
        rgb(hex).luminance > 0.45 ? .black.opacity(0.85) : .white
    }

    var accent: Color { settings.monochrome ? .primary : color(settings.resolvedAccentHex) }
    var accentHex: String { settings.resolvedAccentHex }

    var background: Color? { settings.backgroundHex.map { color($0) } }

    /// Colour for a course or custom item. `index` is its position in the semester list.
    func courseHex(id: String, index: Int) -> String {
        if let custom = settings.courseColors[id] { return custom }
        let palette = settings.palette
        return palette[((index % palette.count) + palette.count) % palette.count]
    }

    func courseColor(id: String, index: Int) -> Color { color(courseHex(id: id, index: index)) }

    func lineHex(_ line: BusLine) -> String {
        settings.busLineColors[line.rawValue] ?? BusLine.defaultColors[line.rawValue] ?? "#888888"
    }

    func lineColor(_ line: BusLine) -> Color { color(lineHex(line)) }
}
