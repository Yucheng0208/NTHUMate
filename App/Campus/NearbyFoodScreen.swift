import MapKit
import SwiftUI

/// 周邊美食: places to eat on and around the main campus, by distance from 大門 (main gate on 光復路), with a map.
struct NearbyFoodScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var category = FoodCategory.all
    @AppStorage("food.offCampusOnly") private var offCampusOnly = false
    @AppStorage("food.maxWalk") private var maxWalk = 0      // minutes; 0 = any
    @State private var selected: NearbyFoodData.Place.ID?
    @State private var position: MapCameraPosition = .region(NearbyFoodScreen.gateRegion)
    @AppStorage("food.useLocation") private var useLocation = false
    @StateObject private var locator = LocationProvider()

    /// Show the Mac's position on the map when it is near campus. Distances always stay from 大門.
    private static let nearCampusMetres = 2500.0

    private var here: CLLocation? {
        guard useLocation, let loc = locator.location, let o = data?.origin else { return nil }
        return loc.distance(from: CLLocation(latitude: o.lat, longitude: o.lon)) <= Self.nearCampusMetres ? loc : nil
    }

    private var farAway: Bool {
        guard useLocation, let loc = locator.location, let o = data?.origin else { return false }
        return loc.distance(from: CLLocation(latitude: o.lat, longitude: o.lon)) > Self.nearCampusMetres
    }

    /// Most places are around 大門 (光復路／建功一路), not the middle of campus.
    static let gateRegion: MKCoordinateRegion = {
        let o = NearbyFoodData.shared?.origin
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: o?.lat ?? 24.7964, longitude: o?.lon ?? 120.9969),
                                  span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012))
    }()

    private let data = NearbyFoodData.shared

    private var places: [NearbyFoodData.Place] {
        let origin: CLLocation? = nil   // always from 大門
        return (data?.places ?? [])
            .filter { category == .all || $0.category == category }
            .filter { !offCampusOnly || !$0.onCampus }
            .filter { maxWalk == 0 || NearbyFoodData.Place.walkingMinutes($0.metres(from: origin)) <= maxWalk }
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || ($0.nameEn ?? "").localizedCaseInsensitiveContains(query) || $0.cuisineText.localizedCaseInsensitiveContains(query) }
            .sorted { $0.metres(from: origin) < $1.metres(from: origin) }
    }

    private var selectedPlace: NearbyFoodData.Place? { places.first { $0.id == selected } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Above the split (not a safe-area inset): the list inside HSplitView would slide under it.
                WrappingFilterBar {
                    FixedSegmented(selection: $category, options: FoodCategory.allCases.map { ($0, $0.title) }, segmentWidth: 64)
                    Picker(tr("步行", "Walk"), selection: $maxWalk) {
                        Text(tr("不限距離", "Any distance")).tag(0)
                        Text(tr("步行 5 分內", "≤ 5 min walk")).tag(5)
                        Text(tr("步行 10 分內", "≤ 10 min walk")).tag(10)
                        Text(tr("步行 15 分內", "≤ 15 min walk")).tag(15)
                    }
                    .labelsHidden().fixedSize()
                    Toggle(tr("只看校外", "Off campus only"), isOn: $offCampusOnly).toggleStyle(.checkbox)
                    Toggle(isOn: $useLocation) { Label(tr("顯示目前位置", "Show my location"), systemImage: "location") }
                        .toggleStyle(.button).controlSize(.small)
                        .help(tr("在學校附近時於地圖標出你的位置；距離一律以大門計算。位置只留在這台 Mac。", "Near campus, shows where you are on the map; distances are always from the main gate. Your location stays on this Mac."))
                    if useLocation { locationStatus }
                    Text(tr("\(places.count) 家", "\(places.count) places")).font(.caption).foregroundStyle(.secondary)
                }
                HSplitView {
                    list.frame(minWidth: 320, idealWidth: 380)
                    map.frame(minWidth: 320)
                }
            }
            .searchable(text: $query, prompt: tr("搜尋店名或料理", "Search name or cuisine"))
            .navigationTitle(tr("周邊美食", "Food Nearby"))
            .sourceFooter(.osm)
            .onAppear { if useLocation { locator.start() } }
            .onDisappear { locator.stop() }
            .onChange(of: useLocation) { _, on in
                if on { locator.start() } else { locator.stop() }
            }
            .onChange(of: here == nil) { _, noHere in
                // Centre on the user the first time we know they are near campus.
                if !noHere, let h = here {
                    withAnimation { position = .region(MKCoordinateRegion(center: h.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))) }
                }
            }
            .onChange(of: selected) { _, id in
                guard let p = places.first(where: { $0.id == id }) else { return }
                withAnimation {
                    position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon),
                                                          span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)))
                }
            }
        }
    }

    // MARK: List

    private var list: some View {
        // Own selection highlight: the system one turns grey secondary text white, unreadable on light accents.
        List {
            if let data {
                Section {
                    ForEach(places) { p in
                        row(p)
                            .contentShape(Rectangle())
                            .onTapGesture { selected = (selected == p.id ? nil : p.id) }
                            .listRowBackground(selected == p.id
                                ? RoundedRectangle(cornerRadius: 6).fill(model.theme.accent.opacity(0.16)).padding(.horizontal, 6)
                                : nil)
                    }
                } footer: {
                    Text(tr("距離為與\(data.origin.name)的直線距離，步行時間為估計值。資料：\(data.attribution)，\(data.generated) 更新；營業時間以店家公告為準。",
                            "Distances are straight-line from the \(data.origin.name) (main gate); walking times are estimates. Data: \(data.attribution), updated \(data.generated). Check opening hours with the shop."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if data == nil {
                ContentUnavailableView(tr("沒有資料", "No data"), systemImage: "fork.knife")
            } else if places.isEmpty {
                ContentUnavailableView(tr("找不到符合的店家", "No matching places"), systemImage: "magnifyingglass")
            }
        }
    }

    private func row(_ p: NearbyFoodData.Place) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: p.category.icon).foregroundStyle(model.theme.accent).frame(width: 20).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.displayName(model.language)).font(.body.weight(.medium)).lineLimit(1)
                    if p.onCampus {
                        Text(tr("校內", "On campus")).font(.caption2).padding(.horizontal, 5)
                            .background(model.theme.accent.opacity(0.15), in: Capsule())
                    }
                }
                let detail = [p.category.title, p.cuisineText].filter { !$0.isEmpty }.joined(separator: " · ")
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let hours = p.hours { Label(hours, systemImage: "clock").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                if selected == p.id { actions(p) }
            }
            Spacer(minLength: 0)
            let metres = p.distance
            VStack(alignment: .trailing, spacing: 1) {
                Text(tr("步行 \(NearbyFoodData.Place.walkingMinutes(metres)) 分", "\(NearbyFoodData.Place.walkingMinutes(metres)) min"))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                Text(NearbyFoodData.Place.distanceText(metres))
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var locationStatus: some View {
        if locator.isDenied {
            Text(tr("未允許定位：系統設定 → 隱私權與安全性 → 定位服務", "Location off: System Settings → Privacy & Security → Location Services"))
                .font(.caption).foregroundStyle(.orange)
        } else if here != nil {
            Text(tr("已在地圖標出你的位置", "You're on the map")).font(.caption).foregroundStyle(model.theme.accent)
        } else if farAway {
            Text(tr("你不在學校附近", "You're not near campus")).font(.caption).foregroundStyle(.secondary)
        } else if let err = locator.errorText {
            Text(tr("無法取得位置：", "Can't get location: ") + err).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else {
            ProgressView().controlSize(.mini)
        }
    }

    private func actions(_ p: NearbyFoodData.Place) -> some View {
        HStack(spacing: 12) {
            if let url = p.appleMapsURL { Link(destination: url) { Label(tr("Apple 地圖", "Apple Maps"), systemImage: "map") } }
            if let url = p.googleMapsURL { Link(destination: url) { Label("Google Maps", systemImage: "globe.asia.australia") } }
            if let phone = p.phone, let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                Link(destination: url) { Label(phone, systemImage: "phone") }
            }
            if let site = p.website, let url = URL(string: site.hasPrefix("http") ? site : "https://" + site) {
                Link(destination: url) { Label(tr("網站", "Website"), systemImage: "safari") }
            }
        }
        .font(.caption).padding(.top, 3)
    }

    // MARK: Map

    private var map: some View {
        Map(position: $position, selection: $selected) {
            if here != nil { UserAnnotation() }
            if let o = data?.origin {
                Marker(o.name, systemImage: "door.left.hand.open", coordinate: CLLocationCoordinate2D(latitude: o.lat, longitude: o.lon))
                    .tint(.gray)
            }
            ForEach(places) { p in
                Marker(p.displayName(model.language), systemImage: p.category.icon,
                       coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
                    .tint(p.id == selected ? Color.orange : model.theme.accent)
                    .tag(p.id)
            }
        }
        .mapControls {
            MapZoomStepper()
            MapCompass()
            if useLocation { MapUserLocationButton() }
        }
    }
}
