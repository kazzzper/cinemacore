import CinemacoreCore
import SwiftUI

/// One detector row and the title it belongs to.
private struct ResourceHit: Identifiable, Sendable {
    let id: String
    let subject: Subject
    let resource: ResourceDetector
}

/// Downloads section entry: search a title (with optional year and episode)
/// and queue the files a resource detector finds. Off by default; the caller
/// only shows this when the setting is on.
struct FindDownloadsPanel: View {
    let app: AppModel

    @State private var expanded = false
    @State private var title = ""
    @State private var year = ""
    @State private var season = ""
    @State private var episode = ""
    @State private var hits: [ResourceHit] = []
    @State private var message: String?
    @State private var busy = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing2) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: Layout.spacing2) {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(theme.brand.color)
                    Text("Find downloads")
                        .font(Typography.rowTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(Typography.metadata.weight(.semibold))
                        .foregroundStyle(theme.textSecondary.color)
                }
                .frame(minHeight: Layout.minimumTarget)
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    Text("Files come from a third-party site. They may be slow or unavailable.")
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary.color)
                    TextField("Title", text: $title)
                        .textFieldStyle(.roundedBorder)
                    HStack(spacing: Layout.spacing2) {
                        TextField("Year", text: $year)
                            .textFieldStyle(.roundedBorder)
                        TextField("Season", text: $season)
                            .textFieldStyle(.roundedBorder)
                        TextField("Episode", text: $episode)
                            .textFieldStyle(.roundedBorder)
                    }
                    .keyboardType(.numberPad)
                    Button(busy ? "Working…" : "Find") {
                        Task { await search() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                    ForEach(hits) { hit in
                        row(hit)
                    }
                }
                .padding(Layout.spacing3)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.surface.color)
                )
            }
        }
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, Layout.spacing2)
    }

    private func search() async {
        let query = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        busy = true
        message = nil
        defer { busy = false }
        let found = await app.findResources(
            title: query,
            year: Int(year.trimmingCharacters(in: .whitespaces)),
            season: Int(season.trimmingCharacters(in: .whitespaces)),
            episode: Int(episode.trimmingCharacters(in: .whitespaces))
        )
        hits = found.map { resource in
            let subject = Subject(
                id: "resource:\(resource.resourceId)",
                title: query,
                kind: season.trimmingCharacters(in: .whitespaces).isEmpty ? "movie" : "series"
            )
            return ResourceHit(id: resource.resourceId, subject: subject, resource: resource)
        }
        if hits.isEmpty {
            message = "No download files found for this title."
        }
    }

    private func row(_ hit: ResourceHit) -> some View {
        HStack(alignment: .center, spacing: Layout.spacing2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.resource.name)
                    .font(.subheadline)
                    .foregroundStyle(theme.textPrimary.color)
                    .lineLimit(2)
                Text(Self.meta(hit.resource))
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Download") {
                Task {
                    busy = true
                    let outcome = await app.enqueueResourceDownload(
                        subject: hit.subject,
                        resource: hit.resource
                    )
                    message = outcome.message
                    busy = false
                }
            }
            .buttonStyle(.bordered)
            .disabled(busy)
        }
        .frame(minHeight: Layout.minimumTarget)
    }

    static func meta(_ resource: ResourceDetector) -> String {
        var parts: [String] = []
        if let quality = resource.quality, !quality.isEmpty { parts.append(quality) }
        if let size = resource.size, !size.isEmpty { parts.append(size) }
        if let season = resource.season, let episode = resource.episode, season > 0, episode > 0 {
            parts.append("S\(season)E\(episode)")
        }
        if parts.isEmpty { parts.append(resource.provider ?? "Download") }
        return parts.joined(separator: " · ")
    }
}

/// Search screen block: runs detectors for the top results and shows the
/// files they find. Hidden when the setting is off or nothing matches.
struct SearchDownloadsBlock: View {
    let app: AppModel
    let subjects: [Subject]

    @State private var hits: [ResourceHit] = []
    @State private var message: String?
    @State private var busy = false
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if !hits.isEmpty {
                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    Text("Downloads")
                        .font(Typography.sectionTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                    ForEach(hits) { hit in
                        HStack(alignment: .center, spacing: Layout.spacing2) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.subject.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.textPrimary.color)
                                    .lineLimit(1)
                                Text(hit.resource.name)
                                    .font(.caption)
                                    .foregroundStyle(theme.textSecondary.color)
                                    .lineLimit(2)
                                Text(FindDownloadsPanel.meta(hit.resource))
                                    .font(.caption)
                                    .foregroundStyle(theme.textSecondary.color)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Button("Download") {
                                Task {
                                    busy = true
                                    let outcome = await app.enqueueResourceDownload(
                                        subject: hit.subject,
                                        resource: hit.resource
                                    )
                                    message = outcome.message
                                    busy = false
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        }
                        .frame(minHeight: Layout.minimumTarget)
                    }
                }
                .padding(Layout.spacing4)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.surface.color)
                )
                .padding(.horizontal, Layout.spacing4)
            }
        }
        .task(id: "\(app.settings.resourceDetectorsEnabled)-\(subjects.prefix(3).map(\.id).joined(separator: ","))") {
            await load()
        }
    }

    private func load() async {
        guard app.settings.resourceDetectorsEnabled else {
            hits = []
            return
        }
        var found: [ResourceHit] = []
        for subject in subjects.prefix(3) {
            let resources = await app.findResources(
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
        }
        hits = found
    }
}
