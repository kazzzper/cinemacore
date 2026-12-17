import SwiftUI
import CinemacoreCore

/// T-067: one cast member and the titles in the catalogue that credit them.
struct PersonScreen: View {
    let app: AppModel
    let name: String

    @State private var state: LoadState<Person> = .idle
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            StateView(
                state: state,
                emptyTitle: "No titles yet",
                emptyMessage: "No titles in this catalogue credit this person.",
                emptyIcon: "person.crop.circle",
                retry: { await load() }
            ) { person in
                ScrollView {
                    VStack(alignment: .leading, spacing: Layout.spacing4) {
                        HStack(spacing: Layout.spacing3) {
                            RemoteImage(url: person.avatar.flatMap(URL.init(string:)))
                                .frame(width: 72, height: 72)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name)
                                    .font(Typography.sectionTitle)
                                    .foregroundStyle(theme.textPrimary.color)
                                if let role = person.role, !role.isEmpty {
                                    Text(role)
                                        .font(Typography.metadata)
                                        .foregroundStyle(theme.textSecondary.color)
                                }
                            }
                        }
                        .padding(.horizontal, Layout.spacing4)

                        if !person.titles.isEmpty {
                            RailView(
                                section: CatalogSection(title: "Titles", items: person.titles)
                            )
                        } else {
                            EditorialEmptyPanel(
                                title: "No titles yet",
                                message: "No titles in this catalogue credit this person.",
                                systemImage: "person.crop.circle"
                            ) { EmptyView() }
                        }
                    }
                    .padding(.vertical, Layout.spacing4)
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        state = .loading
        do {
            let person = try await app.repository.person(name: name)
            state = person.titles.isEmpty ? .empty : .loaded(person)
        } catch {
            state = error.requiresGate ? .locked(error) : .failed(error)
        }
    }
}
