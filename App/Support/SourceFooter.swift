import SwiftUI

/// "資料來源" bar pinned to the bottom of a page, naming every system / API the page reads from.
struct SourceFooter: View {
    let sources: [DataSource]
    @EnvironmentObject private var model: AppModel

    private var shown: [DataSource] {
        // NTHUMods is listed only while it is switched on.
        sources.filter { $0 != .nthumods || model.settings.useNTHUModsAPI }
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "server.rack").font(.caption2).foregroundStyle(.secondary)
                Text(tr("資料來源：", "Sources: ")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(shown.enumerated()), id: \.element) { i, s in
                    if i > 0 { Text("・").font(.caption2).foregroundStyle(.tertiary) }
                    if let url = s.url {
                        Link(s.name, destination: url).font(.caption2)
                    } else {
                        Text(s.name).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
        }
        .background(.bar)
    }
}

extension View {
    func sourceFooter(_ sources: DataSource...) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { SourceFooter(sources: sources) }
    }
}

/// Shown instead of a feature that only NTHUMods provides, while NTHUMods is switched off.
struct NTHUModsRequiredView: View {
    @EnvironmentObject private var model: AppModel
    let feature: String

    var body: some View {
        ContentUnavailableView {
            Label(tr("需要 NTHUMods 服務", "Needs NTHUMods"), systemImage: "icloud.slash")
        } description: {
            Text(tr("「\(feature)」的資料只有 NTHUMods 提供（學校沒有公開這些資料）。你已在設定中關閉 NTHUMods 服務。",
                    "“\(feature)” data is only provided by NTHUMods (the school doesn't publish it). NTHUMods is turned off in Settings."))
        } actions: {
            Button(tr("開啟 NTHUMods 服務", "Turn on NTHUMods")) { model.settings.useNTHUModsAPI = true }
                .buttonStyle(.borderedProminent)
        }
    }
}
