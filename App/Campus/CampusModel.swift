import SwiftUI

/// Live campus information: library seats, sports venues, weather, announcements, dining, laundry.
@MainActor
final class CampusModel: ObservableObject {
    private let api = APIClient()

    @Published private(set) var library: [LibraryZone] = []
    @Published private(set) var libraryUpdated: Date?
    @Published private(set) var venues: [VenueOccupancy] = []
    @Published private(set) var venuesUpdated: Date?
    @Published private(set) var weather: [WeatherDay] = []
    @Published private(set) var announcements: AnnouncementsResponse?
    @Published private(set) var dining: [DiningArea] = []
    @Published private(set) var directory: [DirectoryUnit] = []
    @Published var errors: [String: String] = [:]

    let laundry = LaundryLiveClient()

    /// Followed announcement source IDs (empty = follow all of the current language).
    @AppStorage("announcements.followed") private var followedRaw = ""
    var followedSources: Set<String> {
        get { Set(followedRaw.split(separator: ",").map(String.init)) }
        set { followedRaw = newValue.sorted().joined(separator: ","); objectWillChange.send() }
    }

    private func run(_ key: String, _ body: () async throws -> Void) async {
        do { try await body(); errors[key] = nil } catch { errors[key] = error.localizedDescription }
    }

    func refreshLibrary() async { await run("library") { library = try await api.fetchLibraryZones(); libraryUpdated = .now } }
    /// Direct source first; NTHUMods only as a fallback when enabled.
    private func direct<T>(_ primary: () async throws -> T, fallback: () async throws -> T) async throws -> T {
        do { return try await primary() } catch {
            guard nthumodsEnabled else { throw error }
            return try await fallback()
        }
    }

    func refreshVenues() async { await run("venues") { venues = try await direct(PEOOccupancy.fetch, fallback: api.fetchVenueOccupancy); venuesUpdated = .now } }
    func refreshWeather() async { await run("weather") { weather = try await direct(OpenMeteo.fetch, fallback: api.fetchWeather) } }
    func refreshAnnouncements() async { await run("announcements") { announcements = try await direct(NTHUSA.announcements, fallback: api.fetchAnnouncements) } }
    func refreshDining() async { await run("dining") { dining = try await direct(NTHUSA.dining, fallback: api.fetchDining) } }
    func refreshDirectory() async { await run("directory") { directory = try await direct(NTHUSA.directory, fallback: api.fetchDirectory) } }

    func refreshOverview() async {
        async let a: Void = refreshWeather()
        async let b: Void = refreshLibrary()
        async let c: Void = refreshVenues()
        async let d: Void = refreshDining()
        _ = await (a, b, c, d)
    }
}

/// Re-runs `action` every `seconds` while the view is visible.
struct PollingModifier: ViewModifier {
    let seconds: Double
    let action: () async -> Void
    func body(content: Content) -> some View {
        content.task {
            while !Task.isCancelled {
                await action()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }
}

extension View {
    func polling(every seconds: Double, _ action: @escaping () async -> Void) -> some View {
        modifier(PollingModifier(seconds: seconds, action: action))
    }
}

/// Simple meter used for seats / occupancy.
struct LevelBar: View {
    let ratio: Double
    let colorHex: String
    let theme: Theme
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(theme.color(colorHex)).frame(width: max(4, g.size.width * min(max(ratio, 0), 1)))
            }
        }
        .frame(height: 6)
    }
}

struct UpdatedFooter: View {
    let date: Date?
    let source: String
    var body: some View {
        HStack {
            if let date { Text(tr("更新於 ", "Updated ") + date.formatted(date: .omitted, time: .shortened)) }
            Text(tr("資料來源：", "Source: ") + source)
        }
        .font(.caption2).foregroundStyle(.secondary)
    }
}
