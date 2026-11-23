import SwiftUI
import WidgetKit
import AppIntents

// MARK: - Bus widget configuration

enum BusLineOption: String, AppEnum {
    case allCampus, red, green, allNanda, route1, route2

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Bus line"
    static var caseDisplayRepresentations: [BusLineOption: DisplayRepresentation] = [
        .allCampus: "Campus shuttle (all)",
        .red: "Red Line",
        .green: "Green Line",
        .allNanda: "Nanda shuttle (all)",
        .route1: "Nanda Route 1",
        .route2: "Nanda Route 2",
    ]

    var lines: Set<BusLine> {
        switch self {
        case .allCampus: return [.red, .green]
        case .red: return [.red]
        case .green: return [.green]
        case .allNanda: return [.route1, .route2]
        case .route1: return [.route1]
        case .route2: return [.route2]
        }
    }

    var isCampus: Bool { [.allCampus, .red, .green].contains(self) }

    var title: String {
        switch self {
        case .allCampus: return tr("校園公車", "Campus Shuttle")
        case .allNanda: return tr("南大區間車", "Nanda Shuttle")
        case .red: return BusLine.red.name
        case .green: return BusLine.green.name
        case .route1: return tr("南大 ", "Nanda ") + BusLine.route1.name
        case .route2: return tr("南大 ", "Nanda ") + BusLine.route2.name
        }
    }
}

enum BusDirectionOption: String, AppEnum {
    case up, down

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Direction"
    static var caseDisplayRepresentations: [BusDirectionOption: DisplayRepresentation] = [
        .up: "To TSMC Bldg. / Nanda",
        .down: "To Main Gate / Main Campus",
    ]

    var direction: BusDirection { self == .up ? .up : .down }
}

struct BusWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Bus"
    static var description = IntentDescription("Upcoming NTHU shuttle departures.")

    @Parameter(title: "Line", default: .allCampus)
    var line: BusLineOption

    @Parameter(title: "Direction", default: .up)
    var direction: BusDirectionOption

    init() {}
    init(line: BusLineOption, direction: BusDirectionOption) {
        self.line = line
        self.direction = direction
    }
}

// MARK: - Shared widget styling

extension View {
    /// Applies the user's appearance / background / 黑白 settings inside a widget.
    func widgetThemed(_ settings: AppSettings) -> some View {
        let theme = Theme(settings: settings)
        let scheme = settings.appearance.colorScheme
        return self
            .tint(theme.accent)
            .environment(\.locale, settings.language.resolved.locale)
            .modifier(OptionalColorScheme(scheme: scheme))
            .containerBackground(for: .widget) {
                if let bg = theme.background {
                    bg
                } else if let scheme {
                    scheme == .dark ? Color(white: 0.11) : Color.white
                } else {
                    Color.clear.background(.background)
                }
            }
    }
}

private struct OptionalColorScheme: ViewModifier {
    let scheme: ColorScheme?
    func body(content: Content) -> some View {
        if let scheme { content.environment(\.colorScheme, scheme) } else { content }
    }
}

struct WidgetHeader: View {
    let icon: String
    let title: String
    var trailing: String? = nil
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(color)
            Text(title).font(.caption.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if let trailing { Text(trailing).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .widgetAccentable()
    }
}

/// Shown when the widget cannot read the app's saved data (App Group not shared).
struct AppGroupNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "exclamationmark.lock").font(.title3).foregroundStyle(.orange)
            Text(tr("小工具讀不到 App 資料", "Widget can't read app data")).font(.caption.weight(.semibold))
            Text(tr("請開啟 NTHU Mate；若仍顯示此訊息，需在 Xcode 以 Apple ID 簽署 App。",
                    "Open NTHU Mate. If this stays, sign the app with an Apple ID team in Xcode."))
                .font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
