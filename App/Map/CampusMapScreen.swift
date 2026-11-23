import MapKit
import SwiftUI

/// 校園地圖: building outlines on Apple Maps, search by name or classroom code, approximate coordinates,
/// this term's courses in the building and directions.
struct CampusMapScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @State private var query = ""
    @State private var selected: CampusMapData.Building?
    @State private var position: MapCameraPosition = .region(CampusMapScreen.campusRegion)
    @State private var courses: [CatalogCourse] = []
    @AppStorage("map.style") private var satellite = false
    @AppStorage("map.mode3D") private var mode3D = false
    @AppStorage("map.showAll") private var showAllLabels = false

    private let data = CampusMapData.shared

    static let campusRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 24.7918, longitude: 120.9925),
        span: MKCoordinateSpan(latitudeDelta: 0.0135, longitudeDelta: 0.0125))

    private var results: [CampusMapData.Building] { data?.search(query) ?? [] }

    /// Buildings where my next class or today's classes are.
    private var todayBuildings: Set<String> {
        guard let data else { return [] }
        let entries = TimetableBuilder.entries(on: .now, from: model.entries)
        return Set(entries.compactMap { data.building(forVenue: $0.location)?.id })
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                sidebar.frame(width: 280)
                Divider()
                ZStack(alignment: .bottomLeading) {
                    if mode3D, let data {
                        Campus3DView(data: data, selected: $selected, highlighted: todayBuildings,
                                     accent: NSColor(model.theme.accent), monochrome: model.settings.monochrome,
                                     labelLanguage: model.language)
                    } else {
                        map
                    }
                    if let b = selected { infoCard(b).padding(12).frame(maxWidth: 380) }
                }
            }
            .navigationTitle(tr("校園地圖", "Campus Map"))
            .sourceFooter(.osm, .openCourseData, .nthusa)
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    FixedSegmented(selection: $mode3D, options: [(false, tr("2D 地圖", "2D map")), (true, tr("3D 校園", "3D campus"))], segmentWidth: 90)
                    if !mode3D {
                        FixedSegmented(selection: $satellite, options: [(false, tr("標準", "Standard")), (true, tr("衛星", "Satellite"))], segmentWidth: 66)
                        Toggle(tr("顯示所有建築名稱", "Label every building"), isOn: $showAllLabels).toggleStyle(.checkbox)
                    } else {
                        Text(tr("拖曳旋轉・捲動縮放・雙指平移・點建築查看", "Drag to rotate · scroll to zoom · two-finger pan · click a building"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !mode3D {
                        Button(tr("回到校本部", "Main campus")) { withAnimation { position = .region(Self.campusRegion) } }
                        if let nanda = CampusMapData.extraPlaces.first {
                            Button(tr("南大校區", "Nanda")) { focus(nanda) }
                        }
                    }
                    Spacer()
                    Text("© OpenStreetMap contributors").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .task { if courses.isEmpty, !model.semesterID.isEmpty {
                courses = (try? await CourseCatalogStore.shared.courses(semester: model.semesterID)) ?? []
            } }
            .onAppear(perform: consumePendingVenue)
            .onChange(of: model.pendingMapVenue) { _, _ in consumePendingVenue() }
        }
    }

    private func consumePendingVenue() {
        guard let v = model.pendingMapVenue, let b = data?.building(forVenue: v) else { return }
        model.pendingMapVenue = nil
        focus(b)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            TextField(tr("搜尋建築或教室（如 台達 210）", "Search a building or room (e.g. DELTA 210)"), text: $query)
                .textFieldStyle(.roundedBorder).padding(10)
            List(selection: Binding(get: { selected?.id }, set: { id in
                if let b = data?.allPlaces.first(where: { $0.id == id }) { focus(b) }
            })) {
                if query.isEmpty && !todayBuildings.isEmpty {
                    Section(tr("今天上課的建築", "Today's class buildings")) {
                        ForEach(results.filter { todayBuildings.contains($0.id) }) { row($0).tag($0.id) }
                    }
                }
                Section(query.isEmpty ? tr("有上課教室的建築", "Teaching buildings") : tr("搜尋結果", "Results")) {
                    ForEach(results.filter { query.isEmpty ? $0.hasCourses : true }) { row($0).tag($0.id) }
                }
                if query.isEmpty {
                    Section(tr("其他建築", "Other buildings")) {
                        ForEach(results.filter { !$0.hasCourses && !$0.zh.isEmpty }) { row($0).tag($0.id) }
                    }
                }
            }
        }
    }

    private func row(_ b: CampusMapData.Building) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(b.name(model.language)).lineLimit(1)
            HStack(spacing: 6) {
                if let p = b.prefix { Text(p).font(.caption2.weight(.semibold)).foregroundStyle(model.theme.accent) }
                Text(b.coordinateText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    private func focus(_ b: CampusMapData.Building) {
        selected = b
        withAnimation {
            position = .region(MKCoordinateRegion(center: b.coordinate,
                                                  span: MKCoordinateSpan(latitudeDelta: b.id == "nanda-campus" ? 0.008 : 0.0035,
                                                                         longitudeDelta: b.id == "nanda-campus" ? 0.008 : 0.0035)))
        }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $position, selection: Binding(get: { selected?.id }, set: { id in
            if let b = data?.allPlaces.first(where: { $0.id == id }) { selected = b } else { selected = nil }
        })) {
            if let data {
                ForEach(Array(data.areas.enumerated()), id: \.offset) { _, a in
                    MapPolygon(coordinates: a.coordinates)
                        .foregroundStyle(a.kind == "water" ? Color.blue.opacity(0.25) : Color.green.opacity(0.18))
                }
                ForEach(data.buildings) { b in
                    let isSel = selected?.id == b.id
                    let isToday = todayBuildings.contains(b.id)
                    if b.polygon.count >= 3 {
                        MapPolygon(coordinates: b.polygon)
                            .foregroundStyle((isSel ? model.theme.accent : isToday ? Color.orange : (b.hasCourses ? model.theme.accent : Color.gray))
                                .opacity(isSel ? 0.55 : (b.hasCourses || isToday ? 0.28 : 0.15)))
                            .stroke(isSel ? model.theme.accent : Color.secondary.opacity(0.5), lineWidth: isSel ? 2 : 0.6)
                    }
                    if isSel || isToday || showAllLabels || b.hasCourses {
                        Annotation(b.name(model.language), coordinate: b.coordinate, anchor: .center) {
                            Circle().fill(isToday ? Color.orange : model.theme.accent).frame(width: isSel ? 12 : 7, height: isSel ? 12 : 7)
                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        }
                        .annotationTitles(isSel || isToday || showAllLabels ? .visible : .automatic)
                        .tag(b.id)
                    }
                }
                ForEach(CampusMapData.extraPlaces) { p in
                    Marker(p.name(model.language), systemImage: p.id == "nanda-campus" ? "building.columns" : "door.left.hand.open", coordinate: p.coordinate)
                        .tint(model.theme.accent)
                        .tag(p.id)
                }
            }
        }
        .mapStyle(satellite ? .hybrid : .standard(pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
            MapZoomStepper()
        }
    }

    // MARK: Info card

    private func infoCard(_ b: CampusMapData.Building) -> some View {
        let here = b.prefix.map { p in courses.filter { c in c.course.venues.contains { $0.hasPrefix(p) } } } ?? []
        let dining = campus.dining.filter { area in
            area.building.contains(b.zh) || b.aliases.contains { !$0.isEmpty && area.building.contains($0) }
        }.flatMap(\.restaurants)
        let today = TimetableBuilder.entries(on: .now, from: model.entries).filter { CampusMapData.shared?.building(forVenue: $0.location)?.id == b.id }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.name(model.language)).font(.headline)
                    if model.language == .zh, !b.en.isEmpty { Text(b.en).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { selected = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Label(b.coordinateText, systemImage: "location").font(.caption.monospacedDigit()).textSelection(.enabled)
                    .help(tr("大致座標（WGS84）", "Approximate coordinates (WGS84)"))
                if let p = b.prefix { Text(tr("教室代碼 \(p)", "Room code \(p)")).font(.caption).foregroundStyle(.secondary) }
            }
            if !today.isEmpty {
                Text(tr("今天在這裡上課", "Your classes here today")).font(.caption.weight(.semibold)).foregroundStyle(.orange)
                ForEach(today) { e in Text("\(e.timeText)  \(e.title)  \(e.location)").font(.caption) }
            }
            if !here.isEmpty {
                Text(tr("本學期 \(here.count) 門課在此上課", "\(here.count) courses meet here this term")).font(.caption).foregroundStyle(.secondary)
            }
            if !dining.isEmpty {
                let open = dining.filter { $0.openStatus().isOpen }
                Text(tr("餐飲：\(open.count)/\(dining.count) 營業中", "Food: \(open.count)/\(dining.count) open")).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let url = URL(string: "maps://?daddr=\(b.lat),\(b.lon)&dirflg=w") {
                    Link(destination: url) { Label(tr("步行導航", "Walking directions"), systemImage: "figure.walk") }
                }
                if let url = URL(string: "https://www.google.com/maps/search/?api=1&query=\(b.lat),\(b.lon)") {
                    Link(destination: url) { Label("Google Maps", systemImage: "map") }
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(b.coordinateText, forType: .string)
                } label: { Label(tr("複製座標", "Copy coordinates"), systemImage: "doc.on.doc") }
            }
            .buttonStyle(.borderless).font(.caption)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 6, y: 2)
    }
}
