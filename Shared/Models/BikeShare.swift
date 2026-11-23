import Foundation

/// A YouBike station near campus.
struct BikeStation: Codable, Hashable, Identifiable {
    enum Provider: String, Codable, CaseIterable { case youbike }

    let provider: Provider
    let id: String
    let nameZh: String
    let nameEn: String
    let addressZh: String
    let lat: Double
    let lng: Double
    let capacity: Int
    let available: Int
    let regular: Int
    let electric: Int
    let emptyDocks: Int
    let isActive: Bool
    let updatedAt: String

    var key: String { "\(provider.rawValue):\(id)" }

    /// YouBike names look like "YouBike2.0_清華大學(光復路)"; drop the prefix for display.
    func name(_ l: ResolvedLanguage = currentLanguage) -> String {
        let raw = (l == .en && !nameEn.isEmpty) ? nameEn : nameZh
        for prefix in ["YouBike2.0_", "YouBike 2.0_", "YouBike2.0 "] where raw.hasPrefix(prefix) {
            return String(raw.dropFirst(prefix.count))
        }
        return raw
    }

    var fillRatio: Double { capacity > 0 ? Double(available) / Double(capacity) : 0 }
}

/// Shape of api.nthumods.com/youbike (services/api/src/youbike.ts).
private struct NTHUModsYouBike: Decodable {
    let id: String
    let nameZh: String
    let nameEn: String
    let addressZh: String?
    let totalCapacity: Int
    let availableBikes: Int
    let regularBikes: Int
    let eBikes: Int
    let emptyDocks: Int
    let lat: Double
    let lng: Double
    let status: Int
    let updatedAt: String?
}

/// Shape of the official https://apis.youbike.com.tw/json/station-yb2.json feed.
private struct RawYouBike: Decodable {
    struct Detail: Decodable { let yb2: Int?; let eyb: Int? }
    let station_no: String?
    let name_tw: String?
    let name_en: String?
    let address_tw: String?
    let parking_spaces: Int?
    let available_spaces: Int?
    let available_spaces_detail: Detail?
    let empty_spaces: Int?
    let lat: FlexDouble?
    let lng: FlexDouble?
    let status: Int?
    let updated_at: String?
}

/// Accepts 24.79 or "24.79".
private struct FlexDouble: Decodable {
    let value: Double
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d }
        else if let s = try? c.decode(String.self), let d = Double(s) { value = d }
        else { value = 0 }
    }
}

enum BikeShareClient {
    static let officialFeed = URL(string: "https://apis.youbike.com.tw/json/station-yb2.json")!

    /// NTHUMods API first; if it is down, read the official feed and apply the same campus filter.
    /// Official YouBike feed first; NTHUMods as a fallback when enabled.
    static func fetchYouBike(session: URLSession = .shared, timeout: TimeInterval = 12) async throws -> [BikeStation] {
        if let official = try? await fetchOfficial(session: session, timeout: timeout * 2), !official.isEmpty { return official }
        guard nthumodsEnabled else { throw APIError.invalidResponse }
        return try await fetchViaNTHUMods(session: session, timeout: timeout)
    }

    private static func fetchViaNTHUMods(session: URLSession, timeout: TimeInterval) async throws -> [BikeStation] {
        let request = URLRequest(url: AppConstants.apiBase.appendingPathComponent("youbike"), timeoutInterval: timeout)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.invalidResponse }
        return try JSONDecoder().decode([NTHUModsYouBike].self, from: data).map {
            BikeStation(provider: .youbike, id: $0.id, nameZh: $0.nameZh, nameEn: $0.nameEn, addressZh: $0.addressZh ?? "",
                        lat: $0.lat, lng: $0.lng, capacity: $0.totalCapacity, available: $0.availableBikes,
                        regular: $0.regularBikes, electric: $0.eBikes, emptyDocks: $0.emptyDocks,
                        isActive: $0.status == 1, updatedAt: $0.updatedAt ?? "")
        }
    }

    private static func fetchOfficial(session: URLSession, timeout: TimeInterval) async throws -> [BikeStation] {
        var request = URLRequest(url: officialFeed, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.invalidResponse }
        let raw = try JSONDecoder().decode([RawYouBike].self, from: data)
        return raw.filter(isCampus).map { r in
            BikeStation(provider: .youbike, id: r.station_no ?? "", nameZh: r.name_tw ?? "", nameEn: r.name_en ?? r.name_tw ?? "",
                        addressZh: r.address_tw ?? "", lat: r.lat?.value ?? 0, lng: r.lng?.value ?? 0,
                        capacity: r.parking_spaces ?? 0, available: r.available_spaces ?? 0,
                        regular: r.available_spaces_detail?.yb2 ?? 0, electric: r.available_spaces_detail?.eyb ?? 0,
                        emptyDocks: r.empty_spaces ?? 0, isActive: (r.status ?? 1) == 1, updatedAt: r.updated_at ?? "")
        }
    }

    /// Same rule as services/api/src/youbike.ts: Hsinchu City stations around the main or Nanda campus.
    private static func isCampus(_ r: RawYouBike) -> Bool {
        guard (r.station_no ?? "").hasPrefix("5004") else { return false }
        let lat = r.lat?.value ?? 0, lng = r.lng?.value ?? 0, name = r.name_tw ?? ""
        let inMain = (24.783...24.805).contains(lat) && (120.982...121.012).contains(lng)
        let inNanda = (24.78...24.797).contains(lat) && (120.955...120.982).contains(lng)
        return inMain || inNanda || name.contains("清華") || name.contains("清大")
    }
}
