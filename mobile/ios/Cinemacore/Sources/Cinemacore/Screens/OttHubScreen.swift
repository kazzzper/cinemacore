import SwiftUI
import CinemacoreCore

/// T-068: one row per streaming service the catalogue exposes. Services with no
/// titles are hidden by the repository, and a failed row is skipped rather than
/// failing the screen.
struct OttHubScreen: View {
    let app: AppModel

    @State private var rows: [CinemacoreCore.Section] = []
    @State private var loading = true
    @State private var failed = false
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            CinemaAtmosphere()
            if loading {
                ProgressView()
            } else if failed {
                Text("Streaming services could not be loaded.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            } else if rows.isEmpty {
                Text("No streaming services are available for this source.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Layout.spacing5) {
                        ForEach(rows, id: \.title) { section in
                            RailView(section: CatalogSection(title: section.title, items: section.items))
                        }
                    }
                    .padding(.vertical, Layout.spacing4)
                }
            }
        }
        .navigationTitle("OTT Hub")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.repositoryGeneration) {
            await load()
        }
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        do {
            rows = try await app.repository.ott()
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }
}
