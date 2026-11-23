import SwiftUI

/// 校園通訊錄 grouped into blocks: one card per top-level unit, filterable by campus and unit type.
struct DirectoryScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var campus: CampusModel
    @State private var query = ""
    @AppStorage("directory.campus") private var campusFilter = DirectoryCampus.all
    @AppStorage("directory.kind") private var kindFilter = DirectoryKind.all

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(blocks) { block in DirectoryCard(block: block, query: query) }
                }
                .padding()
            }
            .overlay {
                if campus.directory.isEmpty {
                    ContentUnavailableView(tr("載入中…", "Loading…"), systemImage: "phone", description: Text(campus.errors["directory"] ?? ""))
                } else if blocks.isEmpty {
                    ContentUnavailableView(tr("找不到單位", "No matching units"), systemImage: "magnifyingglass")
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                FilterBar {
                    Picker("", selection: $campusFilter) {
                        ForEach(DirectoryCampus.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Picker("", selection: $kindFilter) {
                        ForEach(DirectoryKind.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    Text(tr("\(blocks.count) 個單位", "\(blocks.count) units")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: tr("搜尋單位或分機", "Search units or extensions"))
            .navigationTitle(tr("校園通訊錄", "Campus Directory"))
            .sourceFooter(.nthusa, .nthumods)
            .task { if campus.directory.isEmpty { await campus.refreshDirectory() } }
        }
    }

    private var blocks: [DirectoryBlock] {
        let roots = campus.directory.filter { $0.parentName == nil }
        let q = query.trimmingCharacters(in: .whitespaces)
        return roots.compactMap { root in
            var children = campus.directory.filter { $0.parentName == root.name }
            let full = DirectoryBlock(root: root, children: children)
            guard campusFilter == .all || full.campuses.contains(campusFilter),
                  kindFilter == .all || full.kind == kindFilter else { return nil }
            // A main-campus office shown under 南大校區 lists only its 南大 units.
            if campusFilter != .all, DirectoryBlock.campus(of: root) != campusFilter {
                children = children.filter { DirectoryBlock.campus(of: $0) == campusFilter }
            }
            let block = DirectoryBlock(root: root, children: children)
            if q.isEmpty { return block }
            if block.root.matches(q) { return block }
            let hits = children.filter { $0.matches(q) }
            return hits.isEmpty ? nil : DirectoryBlock(root: root, children: hits)
        }
    }
}

enum DirectoryCampus: String, CaseIterable, Identifiable {
    case all, main, nanda, taipei
    var id: String { rawValue }
    var name: String {
        switch self {
        case .all: return tr("全部校區", "All campuses")
        case .main: return tr("校本部", "Main")
        case .nanda: return tr("南大校區", "Nanda")
        case .taipei: return tr("台北", "Taipei")
        }
    }
}

enum DirectoryKind: String, CaseIterable, Identifiable {
    case all, office, college, other
    var id: String { rawValue }
    var name: String {
        switch self {
        case .all: return tr("全部", "All")
        case .office: return tr("行政單位", "Offices")
        case .college: return tr("學院與教學", "Colleges")
        case .other: return tr("其他", "Other")
        }
    }
}

struct DirectoryBlock: Identifiable {
    let root: DirectoryUnit
    let children: [DirectoryUnit]
    var id: String { root.id }

    private static let nandaColleges = ["竹師教育學院", "藝術學院"]

    static func campus(of unit: DirectoryUnit) -> DirectoryCampus {
        let text = unit.name + (unit.parentName ?? "")
        if text.contains("台北") || text.contains("臺北") { return .taipei }
        if text.contains("南大") || nandaColleges.contains(where: text.contains) { return .nanda }
        return .main
    }

    /// Campuses this block has units on (a main-campus office can have a 南大 branch).
    var campuses: Set<DirectoryCampus> { Set(([root] + children).map(Self.campus)) }

    var kind: DirectoryKind {
        let n = root.name
        if n.hasSuffix("學院") || n.contains("師資培育") || n.contains("停招系所") { return .college }
        if n.contains("其他") || n.contains("事務性") || n.contains("總機") || n.contains("救護") || n.contains("聯合大學") { return .other }
        return .office
    }

    var icon: String {
        switch kind {
        case .college: return "graduationcap"
        case .other: return "ellipsis.circle"
        default:
            let n = root.name
            if n.contains("校長") { return "building.columns" }
            if n.contains("圖書館") { return "books.vertical" }
            if n.contains("計算機") { return "network" }
            if n.contains("學務") { return "person.2" }
            if n.contains("總務") { return "wrench.and.screwdriver" }
            if n.contains("教務") { return "book" }
            return "building.2"
        }
    }
}

private extension DirectoryUnit {
    func matches(_ q: String) -> Bool {
        name.localizedCaseInsensitiveContains(q) || (self.extension ?? "").contains(q) || (phone ?? "").contains(q)
    }
}

struct DirectoryCard: View {
    @EnvironmentObject private var model: AppModel
    let block: DirectoryBlock
    let query: String
    @State private var expanded = false

    private var visibleChildren: [DirectoryUnit] {
        (expanded || !query.isEmpty) ? block.children : Array(block.children.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: block.icon).font(.title3).foregroundStyle(model.theme.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.root.name).font(.headline)
                    HStack(spacing: 6) {
                        ForEach(block.campuses.sorted { $0.rawValue < $1.rawValue }, id: \.self) { c in
                            Text(c.name).font(.caption2.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Spacer()
                ContactButtons(unit: block.root)
            }
            if !block.children.isEmpty { Divider() }
            ForEach(visibleChildren) { unit in
                HStack(alignment: .firstTextBaseline) {
                    Text(unit.name).font(.callout).lineLimit(2)
                    if DirectoryBlock.campus(of: unit) == .nanda, !block.root.name.contains("竹師"), !block.root.name.contains("藝術") {
                        Text(tr("南大", "Nanda")).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ContactButtons(unit: unit)
                }
            }
            if block.children.count > 6 && query.isEmpty {
                Button(expanded ? tr("收合", "Show less") : tr("顯示全部 \(block.children.count) 個單位", "Show all \(block.children.count)")) {
                    withAnimation { expanded.toggle() }
                }
                .buttonStyle(.link).font(.caption)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Extension numbers (selectable), call, mail and web links.
struct ContactButtons: View {
    let unit: DirectoryUnit
    var body: some View {
        HStack(spacing: 8) {
            if !unit.extensions.isEmpty {
                Text(unit.extensions.joined(separator: "、")).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .help(tr("分機", "Extension"))
            }
            if let url = unit.telURL(ext: unit.extensions.first) {
                Link(destination: url) { Image(systemName: "phone") }.help(unit.phone ?? "")
            }
            if let e = unit.email, !e.isEmpty, let url = URL(string: "mailto:\(e)") {
                Link(destination: url) { Image(systemName: "envelope") }.help(e)
            }
            if let w = unit.website ?? unit.url, let url = URL(string: w) {
                Link(destination: url) { Image(systemName: "safari") }.help(w)
            }
        }
        .font(.caption)
        .fixedSize()
    }
}
