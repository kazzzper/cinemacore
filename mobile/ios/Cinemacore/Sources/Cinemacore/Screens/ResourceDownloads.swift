import CinemacoreCore
import SwiftUI

/// One detector row and the title it belongs to.
private struct ResourceHit: Identifiable, Sendable {
    let id: String
    let subject: Subject
    let resource: ResourceDetector
}

/// Compact Downloads-screen entry point. Opens a sheet where the user can pick
/// a catalog title (or type one directly) and fetch detected files without
/// cluttering the local queue with a 4-field form.
struct FindDownloadsPanel: View {
    let app: AppModel

    @State private var showsSheet = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            showsSheet = true
        } label: {
            HStack(spacing: Layout.spacing2) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.brand.color)
                Text("Find downloads")
                    .font(Typography.rowTitle)
                    .foregroundStyle(theme.textPrimary.color)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Typography.metadata.weight(.semibold))
                    .foregroundStyle(theme.textSecondary.color)
            }
            .padding(.horizontal, Layout.spacing3)
            .frame(minHeight: Layout.minimumTarget)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.surface.color)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, Layout.spacing2)
        .sheet(isPresented: $showsSheet) {
            FindDownloadsSheet(app: app)
        }
    }

    static func meta(_ resource: ResourceDetector) -> String {
        var parts: [String] = []
        if let quality = resource.quality, !quality.isEmpty { parts.append(quality) }
        if let size = resource.size, !size.isEmpty { parts.append(size) }
        if let season = resource.season, let episode = resource.episode, season > 0, episode > 0 {
            parts.append("S\(season)E\(episode)")
        } else if let season = resource.season, season > 0 {
            parts.append("S\(season)")
        }
        if parts.isEmpty { parts.append(resource.provider ?? "Download") }
        return parts.joined(separator: " · ")
    }

    static func errorMessage(_ error: Error) -> String {
        if let core = error as? CinemacoreError {
            return core.userMessage
        }
        return "Could not search for downloads. Try again."
    }
}

/// Sheet launched from Downloads: search the catalog first so downloads attach
/// to a real Subject (poster, catalog ID, grouping), with a direct fallback for
/// titles not in the catalog.
struct FindDownloadsSheet: View {
    let app: AppModel

    @State private var query = ""
    @State private var catalogResults: [Subject] = []
    @State private var selectedSubject: Subject?
    @State private var seasonText = ""
    @State private var episodeText = ""
    @State private var hits: [ResourceHit] = []
    @State private var searching = false
    @State private var errorMessage: String?
    @State private var emptyMessage: String?
    @State private var statusMessage: String?
    @State private var resolvingIDs: Set<String> = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Files come from a third-party site. They may be slow or unavailable.")
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary.color)

                    HStack(spacing: Layout.spacing2) {
                        TextField("Movie or show title", text: $query)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await searchCatalog() } }
                        Button {
                            Task { await searchCatalog() }
                        } label: {
                            if searching && selectedSubject == nil {
                                ProgressView()
                            } else {
                                Text("Search")
                            }
                        }
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                    }

                    if let subject = selectedSubject {
                        HStack(spacing: Layout.spacing2) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(subject.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.textPrimary.color)
                                if let year = subject.yearText {
                                    Text(year)
                                        .font(.caption)
                                        .foregroundStyle(theme.textSecondary.color)
                                }
                            }
                            Spacer(minLength: 0)
                            Button("Change") {
                                selectedSubject = nil
                                hits = []
                                errorMessage = nil
                                emptyMessage = nil
                            }
                            .font(.caption)
                        }

                        if subject.isSeries {
                            HStack(spacing: Layout.spacing2) {
                                TextField("Season (opt.)", text: $seasonText)
                                    .keyboardType(.numberPad)
                                TextField("Episode (opt.)", text: $episodeText)
                                    .keyboardType(.numberPad)
                                Button("Find") {
                                    Task { await loadResources(for: subject) }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(searching)
                            }
                        }
                    }
                }

                if selectedSubject == nil && !catalogResults.isEmpty {
                    Section("Pick a title") {
                        ForEach(catalogResults.prefix(6)) { subject in
                            Button {
                                selectedSubject = subject
                                seasonText = ""
                                episodeText = ""
                                Task { await loadResources(for: subject) }
                            } label: {
                                HStack(spacing: Layout.spacing2) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(subject.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(theme.textPrimary.color)
                                        Text([subject.yearText, subject.isSeries ? "Series" : "Movie"].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(theme.textSecondary.color)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(theme.textSecondary.color)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                        Button("Retry") {
                            if let subject = selectedSubject {
                                Task { await loadResources(for: subject) }
                            } else {
                                Task { await searchDirect() }
                            }
                        }
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                }

                if searching && selectedSubject != nil {
                    Section {
                        HStack(spacing: Layout.spacing2) {
                            ProgressView()
                            Text("Searching download sources…")
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                } else if !hits.isEmpty {
                    Section("Available files (\(hits.count))") {
                        ForEach(hits) { hit in
                            ResourceHitRow(
                                hit: hit,
                                showTitle: false,
                                isResolving: resolvingIDs.contains(hit.id),
                                onDownload: { Task { await download(hit) } }
                            )
                        }
                    }
                } else if let emptyMessage {
                    Section {
                        Text(emptyMessage)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                }
            }
            .navigationTitle("Find downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func searchCatalog() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searching = true
        errorMessage = nil
        emptyMessage = nil
        statusMessage = nil
        selectedSubject = nil
        hits = []
        defer { searching = false }

        do {
            let matches = try await app.repository.search(trimmed)
            catalogResults = matches
            if matches.isEmpty {
                await searchDirect()
            }
        } catch {
            // Catalog unavailable — still allow direct detector lookup.
            catalogResults = []
            await searchDirect()
        }
    }

    private func searchDirect() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searching = true
        errorMessage = nil
        emptyMessage = nil
        defer { searching = false }
        do {
            let found = try await app.findResources(title: trimmed)
            hits = found.map { resource in
                let subject = Subject(
                    id: "resource:\(resource.resourceId)",
                    title: trimmed,
                    kind: (resource.season ?? 0) > 0 ? "series" : "movie"
                )
                return ResourceHit(id: resource.resourceId, subject: subject, resource: resource)
            }
            if hits.isEmpty {
                emptyMessage = "No download files found for \"\(trimmed)\"."
            }
        } catch {
            errorMessage = FindDownloadsPanel.errorMessage(error)
        }
    }

    private func loadResources(for subject: Subject) async {
        searching = true
        errorMessage = nil
        emptyMessage = nil
        statusMessage = nil
        hits = []
        defer { searching = false }

        let season = Int(seasonText.trimmingCharacters(in: .whitespaces))
        let episode = Int(episodeText.trimmingCharacters(in: .whitespaces))
        do {
            let found = try await app.findResources(
                title: subject.title,
                year: subject.year,
                season: season,
                episode: episode
            )
            hits = found.map { ResourceHit(id: $0.resourceId, subject: subject, resource: $0) }
            if hits.isEmpty {
                emptyMessage = "No download files found for \"\(subject.title)\"."
            }
        } catch {
            errorMessage = FindDownloadsPanel.errorMessage(error)
        }
    }

    private func download(_ hit: ResourceHit) async {
        resolvingIDs.insert(hit.id)
        defer { resolvingIDs.remove(hit.id) }
        let outcome = await app.enqueueResourceDownload(subject: hit.subject, resource: hit.resource)
        statusMessage = outcome.message
    }
}

/// Detail-screen sheet: runs detectors for the exact Subject (title, year,
/// poster, optional season/episode) so queued downloads belong to the real title.
struct SubjectDownloadsSheet: View {
    let app: AppModel
    let subject: Subject
    let season: Int?
    let episode: Int?

    @State private var hits: [ResourceHit] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var resolvingIDs: Set<String> = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Files come from a third-party site. They may be slow or unavailable.")
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary.color)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                }

                if loading {
                    Section {
                        HStack(spacing: Layout.spacing2) {
                            ProgressView()
                            Text("Searching download sources…")
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                } else if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                        Button("Retry") { Task { await load() } }
                    }
                } else if hits.isEmpty {
                    Section {
                        Text("No download files found for \"\(subject.title)\".")
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                } else {
                    Section("Available files (\(hits.count))") {
                        ForEach(hits) { hit in
                            ResourceHitRow(
                                hit: hit,
                                showTitle: false,
                                isResolving: resolvingIDs.contains(hit.id),
                                onDownload: { Task { await download(hit) } }
                            )
                        }
                    }
                }
            }
            .navigationTitle("Find downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let found = try await app.findResources(
                title: subject.title,
                year: subject.year,
                season: season,
                episode: episode
            )
            hits = found.map { ResourceHit(id: $0.resourceId, subject: subject, resource: $0) }
        } catch {
            errorMessage = FindDownloadsPanel.errorMessage(error)
        }
    }

    private func download(_ hit: ResourceHit) async {
        resolvingIDs.insert(hit.id)
        defer { resolvingIDs.remove(hit.id) }
        let outcome = await app.enqueueResourceDownload(subject: hit.subject, resource: hit.resource)
        statusMessage = outcome.message
    }
}

/// Search screen block: opt-in instead of auto-firing up to 3x(1+5) requests
/// on every search. Hidden when the setting is off or there are no subjects.
struct SearchDownloadsBlock: View {
    let app: AppModel
    let subjects: [Subject]

    @State private var requested = false
    @State private var loading = false
    @State private var hits: [ResourceHit] = []
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var resolvingIDs: Set<String> = []
    @Environment(\.theme) private var theme

    private var subjectKey: String {
        subjects.prefix(3).map(\.id).joined(separator: ",")
    }

    var body: some View {
        Group {
            if app.settings.resourceDetectorsEnabled && !subjects.isEmpty {
                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    if !requested {
                        Button {
                            requested = true
                            Task { await load() }
                        } label: {
                            Label("Find downloads for top results", systemImage: "arrow.down.circle")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Text("Downloads")
                            .font(Typography.sectionTitle)
                            .foregroundStyle(theme.textPrimary.color)
                        if loading {
                            HStack(spacing: Layout.spacing2) {
                                ProgressView()
                                Text("Searching download sources…")
                                    .font(.caption)
                                    .foregroundStyle(theme.textSecondary.color)
                            }
                        }
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                        if !loading && hits.isEmpty && errorMessage == nil {
                            Text("No download files found for these results.")
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                        ForEach(hits) { hit in
                            ResourceHitRow(
                                hit: hit,
                                showTitle: true,
                                isResolving: resolvingIDs.contains(hit.id),
                                onDownload: { Task { await download(hit) } }
                            )
                        }
                    }
                }
                .padding(Layout.spacing3)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.surface.color)
                )
                .padding(.horizontal, Layout.spacing4)
            }
        }
        .onChange(of: subjectKey) { _, _ in
            requested = false
            hits = []
            errorMessage = nil
            statusMessage = nil
        }
    }

    private func load() async {
        guard app.settings.resourceDetectorsEnabled else { return }
        loading = true
        errorMessage = nil
        statusMessage = nil
        defer { loading = false }

        var found: [ResourceHit] = []
        var firstError: Error?
        for subject in subjects.prefix(3) {
            do {
                let resources = try await app.findResources(
                    title: subject.title,
                    year: subject.year,
                    season: nil,
                    episode: nil
                )
                for resource in resources.prefix(3) {
                    found.append(
                        ResourceHit(id: resource.resourceId, subject: subject, resource: resource)
                    )
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        hits = found
        if hits.isEmpty, let firstError {
            errorMessage = FindDownloadsPanel.errorMessage(firstError)
        }
    }

    private func download(_ hit: ResourceHit) async {
        resolvingIDs.insert(hit.id)
        defer { resolvingIDs.remove(hit.id) }
        let outcome = await app.enqueueResourceDownload(subject: hit.subject, resource: hit.resource)
        statusMessage = outcome.message
    }
}

private struct ResourceHitRow: View {
    let hit: ResourceHit
    let showTitle: Bool
    let isResolving: Bool
    let onDownload: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: Layout.spacing2) {
            VStack(alignment: .leading, spacing: 2) {
                if showTitle {
                    Text(hit.subject.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textPrimary.color)
                        .lineLimit(1)
                }
                Text(hit.resource.name)
                    .font(.subheadline)
                    .foregroundStyle(theme.textPrimary.color)
                    .lineLimit(2)
                Text(FindDownloadsPanel.meta(hit.resource))
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                onDownload()
            } label: {
                if isResolving {
                    ProgressView()
                } else {
                    Text("Download")
                }
            }
            .buttonStyle(.bordered)
            .disabled(isResolving)
        }
        .frame(minHeight: Layout.minimumTarget)
    }
}
