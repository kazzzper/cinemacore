import SwiftUI
import CinemacoreCore

/// T-069: browse installed Stremio addons on the device.
///
/// Each addon is fetched independently; a broken addon is skipped so the rest of
/// the list still opens. Tapping a stream hands its URL to the existing player
/// through the direct-URL path, with no gateway call and no provider headers.
struct StremioScreen: View {
    let app: AppModel

    @State private var manifests: [StremioManifest] = []
    @State private var loading = true
    @State private var skipped = 0
    @State private var draftURL = ""
    @State private var addFailed = false
    @State private var selectedAddon: StremioManifest?
    @State private var selectedCatalog: StremioCatalogDef?
    @State private var metas: [StremioMeta] = []
    @State private var selectedMeta: StremioMeta?
    @State private var streams: [StremioStream] = []
    @State private var loadingContent = false

    @Environment(\.theme) private var theme
    private let client = StremioClient()

    private var hasSelection: Bool {
        selectedMeta != nil || selectedCatalog != nil || selectedAddon != nil
    }

    private var selectedType: String {
        selectedMeta?.type ?? selectedCatalog?.type ?? "movie"
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()
            VStack(spacing: 0) {
                if hasSelection {
                    HStack {
                        Button("Back") { goBack() }
                        Spacer()
                    }
                    .padding(.horizontal, Layout.spacing4)
                    .padding(.top, Layout.spacing2)
                }
                content
            }
        }
        .navigationTitle(titleText)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.settings.stremioAddonUrls) {
            await loadAddons()
        }
    }

    private var titleText: String {
        if let meta = selectedMeta { return meta.name }
        if let catalog = selectedCatalog { return catalog.name ?? catalog.id }
        if let addon = selectedAddon { return addon.displayName }
        return "Stremio add-ons"
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if selectedMeta != nil {
            streamsList
        } else if let catalog = selectedCatalog {
            metasList(catalog)
        } else if let addon = selectedAddon {
            catalogsList(addon)
        } else {
            addonsList
        }
    }

    private var metaID: String { selectedMeta?.id ?? "" }

    private var streamsList: some View {
        List {
            if loadingContent {
                ProgressView().frame(maxWidth: .infinity)
            } else if streams.isEmpty {
                Text("No playable streams from this add-on.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
            ForEach(streams) { stream in
                streamRow(stream)
            }
        }
        .scrollContentBackground(.hidden)
        .task(id: "\(selectedAddon?.stableID ?? ""):\(metaID):\(selectedType)") {
            guard let addon = selectedAddon, let meta = selectedMeta else { return }
            loadingContent = true
            streams = await client.streams(manifest: addon, type: selectedType, id: meta.id) ?? []
            loadingContent = false
        }
    }

    @ViewBuilder
    private func streamRow(_ stream: StremioStream) -> some View {
        if let meta = selectedMeta {
            NavigationLink(value: Route.player(PlaybackRequest(
                subject: Subject(
                    id: "stremio:\(meta.id)",
                    title: meta.name,
                    poster: meta.poster,
                    kind: "movie"
                ),
                directURL: stream.url
            ))) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stream.label)
                        .font(Typography.sectionTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    if let title = stream.title, !title.isEmpty {
                        Text(title)
                            .font(Typography.metadata)
                            .foregroundStyle(theme.textSecondary.color)
                            .lineLimit(2)
                    }
                }
            }
            .listRowBackground(theme.surface.color)
        }
    }

    private func metasList(_ catalog: StremioCatalogDef) -> some View {
        List {
            if loadingContent {
                ProgressView().frame(maxWidth: .infinity)
            } else if metas.isEmpty {
                Text("This catalog has no cards.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
            ForEach(metas) { meta in
                Button {
                    selectedMeta = meta
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meta.name)
                            .font(Typography.sectionTitle)
                            .foregroundStyle(theme.textPrimary.color)
                        let details = [meta.releaseInfo, meta.imdbRating.map { "★ \($0)" }]
                            .compactMap { $0 }
                            .joined(separator: " · ")
                        if !details.isEmpty {
                            Text(details)
                                .font(Typography.metadata)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                }
                .listRowBackground(theme.surface.color)
            }
        }
        .scrollContentBackground(.hidden)
        .task(id: "\(selectedAddon?.stableID ?? ""):\(catalog.stableID)") {
            guard let addon = selectedAddon else { return }
            loadingContent = true
            metas = await client.catalog(manifest: addon, type: catalog.type, id: catalog.id) ?? []
            loadingContent = false
        }
    }

    private func catalogsList(_ addon: StremioManifest) -> some View {
        List {
            if addon.catalogs.isEmpty {
                Text("This add-on lists no catalogs.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
            ForEach(addon.catalogs) { catalog in
                Button {
                    selectedCatalog = catalog
                } label: {
                    Text(catalog.name?.isEmpty == false ? catalog.name! : catalog.id)
                        .foregroundStyle(theme.textPrimary.color)
                }
                .listRowBackground(theme.surface.color)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var skippedLabel: String {
        let suffix = skipped == 1 ? "" : "s"
        return "\(skipped) add-on\(suffix) skipped (unreachable or invalid)."
    }

    private var addonsList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing3) {
                addForm
                if skipped > 0 {
                    Text(skippedLabel)
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                }
                manifestRows
                if manifests.isEmpty {
                    Text("No add-ons loaded. Add a manifest URL above.")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                }
            }
            .padding(.horizontal, Layout.spacing4)
            .padding(.vertical, Layout.spacing3)
        }
    }

    private var addForm: some View {
        VStack(alignment: .leading, spacing: Layout.spacing2) {
            TextField("https://addon.example.com/manifest.json", text: $draftURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add") { addAddon() }
            if addFailed {
                Text("Enter an http:// or https:// add-on URL.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
        }
    }

    private var manifestRows: some View {
        ForEach(manifests) { manifest in
            addonRow(manifest)
        }
    }

    private func addonRow(_ manifest: StremioManifest) -> some View {
        HStack {
            Button {
                selectedAddon = manifest
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(manifest.displayName)
                        .font(Typography.sectionTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    Text("\(manifest.catalogs.count) catalog\(manifest.catalogs.count == 1 ? "" : "s") · \(manifest.baseURL)")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button("Remove") {
                Task { await remove(manifest) }
            }
            .font(Typography.metadata)
        }
        .listRowBackground(theme.surface.color)
    }

    private func goBack() {
        if selectedMeta != nil {
            selectedMeta = nil
            streams = []
        } else if selectedCatalog != nil {
            selectedCatalog = nil
            metas = []
        } else {
            selectedAddon = nil
        }
    }

    private func loadAddons() async {
        loading = true
        var loaded: [StremioManifest] = []
        var failed = 0
        for url in app.settings.stremioAddonUrls {
            if let manifest = await client.fetchManifest(url: url) {
                loaded.append(manifest)
            } else {
                failed += 1
            }
        }
        manifests = loaded
        skipped = failed
        loading = false
    }

    private func addAddon() {
        guard let canonical = StremioProtocol.normalizeManifestURL(draftURL) else {
            addFailed = true
            return
        }
        let base = String(canonical.dropLast("/manifest.json".count))
        addFailed = false
        draftURL = ""
        Task {
            await app.updateSettings { settings in
                let normalized = settings.stremioAddonUrls.map { StremioProtocol.normalizeManifestURL($0) }
                if !normalized.contains(canonical) {
                    settings.stremioAddonUrls.append(base)
                }
            }
        }
    }

    private func remove(_ manifest: StremioManifest) async {
        await app.updateSettings { settings in
            settings.stremioAddonUrls.removeAll {
                StremioProtocol.normalizeManifestURL($0)?.replacingOccurrences(of: "/manifest.json", with: "") == manifest.baseURL
            }
        }
    }
}
