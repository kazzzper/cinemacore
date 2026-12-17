import SwiftUI
import CinemacoreCore

/// Saved titles.
struct WatchlistScreen: View {
    let app: AppModel

    @State private var model: WatchlistViewModel
    @State private var confirmsClear = false
    @Environment(\.theme) private var theme

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: WatchlistViewModel(library: app.library))
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            StateView(
                state: model.state,
                emptyTitle: "Your watchlist is empty",
                emptyMessage: "Bookmark a title and it will show up here.",
                emptyIcon: "bookmark",
                retry: { await model.load() }
            ) { entries in
                ScrollView {
                    PosterGrid(
                        subjects: entries.map(\.subject),
                        onRemove: { subject in
                            Task {
                                await model.remove(subjectID: subject.id)
                                await app.refreshWatchlistIDs()
                            }
                        }
                    )
                }
            }
        }
        .navigationTitle("Watchlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Sort by", selection: sortKeyBinding) {
                        ForEach(WatchlistSortKey.allCases) { key in
                            Text(key.label).tag(key)
                        }
                    }
                    Divider()
                    Button {
                        let next = !app.settings.watchlistSortAscending
                        Task {
                            await app.updateSettings { $0.watchlistSortAscending = next }
                            await model.load()
                        }
                    } label: {
                        Label(
                            app.settings.watchlistSortAscending ? "Ascending" : "Descending",
                            systemImage: app.settings.watchlistSortAscending ? "arrow.up" : "arrow.down"
                        )
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort watchlist")
                .accessibilityValue(app.settings.watchlistSortKey.label)
                .disabled(model.state.value?.isEmpty ?? true)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear", role: .destructive) { confirmsClear = true }
                    .disabled(model.state.value?.isEmpty ?? true)
            }
        }
        .confirmationDialog(
            "Clear watchlist?",
            isPresented: $confirmsClear,
            titleVisibility: .visible
        ) {
            Button("Clear Watchlist", role: .destructive) {
                Task {
                    await model.clear()
                    await app.refreshWatchlistIDs()
                }
            }
        } message: {
            Text("Every saved title is removed. This cannot be undone.")
        }
        .refreshable { await model.load() }
        .task { await model.loadIfNeeded() }
    }

    /// The store orders the rows from the persisted key, so changing a sort
    /// saves the choice first and then reloads the list from disk.
    private var sortKeyBinding: Binding<WatchlistSortKey> {
        Binding(
            get: { app.settings.watchlistSortKey },
            set: { key in
                Task {
                    await app.updateSettings { $0.watchlistSortKey = key }
                    await model.load()
                }
            }
        )
    }
}
