import CoreLocation
import Foundation

/// 周邊美食: restaurants, cafés and drink shops on and around the main campus.
/// Bundled snapshot of OpenStreetMap data (Shared/Resources/nearby_food.json, built by scripts/fetch_nearby_food.py).
struct NearbyFoodData: Decodable {
    struct Origin: Decodable { let name: String; let lat: Double; let lon: Double }

    struct Place: Decodable, Identifiable, Hashable {
        let id: String
        let name: String
        let nameEn: String?
        let kind: String
        let cuisine: [String]
        let lat: Double
        let lon: Double
        let onCampus: Bool
        /// Metres from 大門 (main gate on 光復路), in a straight line.
        let distance: Int
        let hours: String?
        let phone: String?
        let website: String?
        let address: String?

        func displayName(_ lang: ResolvedLanguage = currentLanguage) -> String {
            lang == .en ? (nameEn ?? name) : name
        }

        var category: FoodCategory { FoodCategory(kind: kind, cuisine: cuisine) }

        /// Straight-line metres from `location`, or from 大門 when nil.
        func metres(from location: CLLocation?) -> Int {
            guard let location else { return distance }
            return Int(location.distance(from: CLLocation(latitude: lat, longitude: lon)).rounded())
        }

        static func walkingMinutes(_ metres: Int) -> Int { max(1, Int((Double(metres) * 1.25 / 80).rounded())) }

        static func distanceText(_ metres: Int) -> String {
            metres < 1000 ? "\(metres) m" : String(format: "%.1f km", Double(metres) / 1000)
        }

        /// About 80 m a minute, plus a little for crossings.
        var walkingMinutes: Int { max(1, Int((Double(distance) * 1.25 / 80).rounded())) }

        var distanceText: String {
            distance < 1000 ? "\(distance) m" : String(format: "%.1f km", Double(distance) / 1000)
        }

        var cuisineText: String { cuisine.map(FoodCategory.cuisineName).joined(separator: "、") }

        var appleMapsURL: URL? {
            var c = URLComponents(string: "https://maps.apple.com/")
            c?.queryItems = [URLQueryItem(name: "ll", value: "\(lat),\(lon)"), URLQueryItem(name: "q", value: name)]
            return c?.url
        }

        var googleMapsURL: URL? {
            var c = URLComponents(string: "https://www.google.com/maps/search/")
            c?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: "\(name) \(lat),\(lon)")]
            return c?.url
        }
    }

    let generated: String
    let attribution: String
    let origin: Origin
    let places: [Place]

    static let shared: NearbyFoodData? = {
        guard let url = Bundle.main.url(forResource: "nearby_food", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(NearbyFoodData.self, from: data)
    }()
}

enum FoodCategory: String, CaseIterable, Identifiable {
    case all, meal, fastFood, cafe, drinks, dessert
    var id: String { rawValue }

    init(kind: String, cuisine: [String]) {
        switch kind {
        case "cafe", "coffee": self = cuisine.contains("bubble_tea") ? .drinks : .cafe
        case "beverages", "tea": self = .drinks
        case "fast_food": self = cuisine.contains("bubble_tea") ? .drinks : .fastFood
        case "bakery", "pastry", "ice_cream": self = .dessert
        default:
            if cuisine.contains("bubble_tea") || cuisine.contains("juice") { self = .drinks }
            else if cuisine.contains("dessert") || cuisine.contains("ice_cream") { self = .dessert }
            else if cuisine.contains("coffee_shop") { self = .cafe }
            else { self = .meal }
        }
    }

    var title: String {
        switch self {
        case .all: return tr("全部", "All")
        case .meal: return tr("餐廳", "Meals")
        case .fastFood: return tr("速食", "Fast food")
        case .cafe: return tr("咖啡", "Cafés")
        case .drinks: return tr("飲料", "Drinks")
        case .dessert: return tr("甜點麵包", "Desserts")
        }
    }

    var icon: String {
        switch self {
        case .all: return "fork.knife"
        case .meal: return "fork.knife"
        case .fastFood: return "takeoutbag.and.cup.and.straw"
        case .cafe: return "cup.and.saucer"
        case .drinks: return "mug"
        case .dessert: return "birthday.cake"
        }
    }

    /// OSM `cuisine` values → readable names.
    static func cuisineName(_ raw: String) -> String {
        let zh: [String: String] = [
            "chinese": "中式", "taiwanese": "台式", "japanese": "日式", "korean": "韓式", "italian": "義式",
            "american": "美式", "burger": "漢堡", "pizza": "披薩", "breakfast": "早餐", "brunch": "早午餐",
            "coffee_shop": "咖啡", "bubble_tea": "手搖飲", "steak_house": "牛排", "sandwich": "三明治",
            "dessert": "甜點", "regional": "在地小吃", "beef_noodle": "牛肉麵", "noodle": "麵食", "ramen": "拉麵",
            "teppanyaki": "鐵板燒", "dumplings": "水餃", "pasta": "義大利麵", "thai": "泰式", "vietnamese": "越式",
            "indian": "印度", "hot_pot": "火鍋", "barbecue": "燒烤", "chicken": "雞肉", "fried_chicken": "炸雞",
            "vegetarian": "素食", "vegan": "純素", "sushi": "壽司", "curry": "咖哩", "seafood": "海鮮",
            "juice": "果汁", "ice_cream": "冰品", "bakery": "麵包", "western": "西式", "buffet": "自助餐",
        ]
        if currentLanguage == .en { return raw.replacingOccurrences(of: "_", with: " ") }
        return zh[raw] ?? raw.replacingOccurrences(of: "_", with: " ")
    }
}
