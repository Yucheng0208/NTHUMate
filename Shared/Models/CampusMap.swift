import CoreLocation
import Foundation

/// Campus buildings from apps/web/public/data/nthu-main-campus.json (OpenStreetMap, ODbL),
/// slimmed into Shared/Resources/campus_map.json.
struct CampusMapData: Decodable {
    struct Building: Decodable, Identifiable, Hashable {
        let id: String
        let zh: String
        let en: String
        let lat: Double
        let lon: Double
        /// Venue prefix used in course data, e.g. "DELTA台達".
        let prefix: String?
        let aliases: [String]
        /// [lat, lon] points.
        let footprint: [[Double]]
        /// Metres; recorded in OpenStreetMap or estimated from floors / building type.
        var height: Double? = nil

        var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
        var polygon: [CLLocationCoordinate2D] { footprint.compactMap { $0.count == 2 ? .init(latitude: $0[0], longitude: $0[1]) : nil } }
        func name(_ l: ResolvedLanguage = currentLanguage) -> String {
            if l == .en, !en.isEmpty { return en }
            return zh.isEmpty ? en : zh
        }
        var hasCourses: Bool { prefix != nil }
        /// "24.79219, 120.99490"
        var coordinateText: String { String(format: "%.5f, %.5f", lat, lon) }

        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }
    }
    struct Area: Decodable { let kind: String; let polygon: [[Double]]
        var coordinates: [CLLocationCoordinate2D] { polygon.compactMap { $0.count == 2 ? .init(latitude: $0[0], longitude: $0[1]) : nil } }
    }
    struct Origin: Decodable { let lat: Double; let lon: Double }
    struct Bounds: Decodable { let south: Double; let west: Double; let north: Double; let east: Double }

    let origin: Origin
    let bounds: Bounds
    let buildings: [Building]
    let areas: [Area]

    static let shared: CampusMapData? = {
        guard let url = Bundle.main.url(forResource: "campus_map", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CampusMapData.self, from: data)
    }()

    /// Places outside the main-campus data, with approximate coordinates.
    static let extraPlaces: [Building] = [
        Building(id: "nanda-campus", zh: "南大校區", en: "Nanda Campus", lat: 24.7944, lon: 120.9658, prefix: "Nanda南大",
                 aliases: ["南大", "Nanda"], footprint: [], height: nil),
        Building(id: "north-gate", zh: "北校門", en: "North Main Gate", lat: 24.7966, lon: 120.9967, prefix: nil,
                 aliases: ["校門口", "Main Gate"], footprint: [], height: nil),
        Building(id: "south-gate", zh: "南門", en: "South Gate", lat: 24.7861, lon: 120.9928, prefix: nil,
                 aliases: ["南門停車場"], footprint: [], height: nil),
    ]

    var allPlaces: [Building] { buildings + Self.extraPlaces }

    /// The building a course venue like "DELTA台達210" or "GEN II綜二104" is in (longest prefix wins).
    func building(forVenue venue: String) -> Building? {
        let v = venue.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return nil }
        let candidates = allPlaces.compactMap { b -> (Building, Int)? in
            let keys = ([b.prefix].compactMap { $0 } + b.aliases).filter { !$0.isEmpty }
            let best = keys.filter { v.hasPrefix($0) }.map(\.count).max()
            return best.map { (b, $0) }
        }
        return candidates.max { $0.1 < $1.1 }?.0
    }

    func search(_ q: String) -> [Building] {
        let s = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !s.isEmpty else { return allPlaces.filter { !$0.zh.isEmpty || !$0.en.isEmpty } }
        if let b = building(forVenue: q) { return [b] + allPlaces.filter { $0 != b && matches($0, s) } }
        return allPlaces.filter { matches($0, s) }
    }

    private func matches(_ b: Building, _ s: String) -> Bool {
        b.zh.lowercased().contains(s) || b.en.lowercased().contains(s) || b.aliases.contains { $0.lowercased().contains(s) }
    }
}
