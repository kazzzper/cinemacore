import SwiftUI
import CinemacoreCore

/// Personalized Watchlist: search within saved titles, filter by type or
/// custom collections, create lists, and drag-to-arrange in custom order.
struct WatchlistScreen: View {
    let app: AppModel

    @State private var model: WatchlistViewModel
    @State private var searchQuery = ""
    @State private var selectedCategory = "All"
    @State private var isArranging = false
    @State private var confirmsClear = false
    @State private var showNewCategoryAlert = false
    @State private var newCategoryName = ""
    @FocusState private var isSearchFocused: Bool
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
                let visible = filtered(entries)
                VStack(spacing: 0) {
                    searchBar
                    categoryPills(entries: entries)

                    if visible.isEmpty {
                        EditorialEmptyPanel(
                            title: "No matching titles",
                            message: "Try another search term or switch watchlist category.",
                            systemImage: "magnifyingglass"
                        ) {
                            Button("Show All") {
                                searchQuery = ""
                                selectedCategory = "All"
                            }
                            .glassButton(prominent: true)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isArranging {
                        arrangeList(visible)
                    } else {
                        ScrollView {
                            PosterGrid(
                                subjects: visible.map(\.subject),
                                onRemove: { subject in
                                    Task {
                                        await model.remove(subjectID: subject.id)
                                        await app.refreshWatchlistIDs()
                                    }
                                }
                            )
                            .padding(.top, Layout.spacing2)
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                .disabled((model.state.value?.isEmpty ?? true) || isArranging)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(isArranging ? "Done" : "Arrange") {
                    withAnimation { isArranging.toggle() }
                }
                .disabled(model.state.value?.isEmpty ?? true)

                Menu {
                    Button {
                        newCategoryName = ""
                        showNewCategoryAlert = true
                    } label: {
                        Label("New Category", systemImage: "folder.badge.plus")
                    }
                    Divider()
                    Button(role: .destructive) {
                        confirmsClear = true
                    } label: {
                        Label("Clear Watchlist", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(model.state.value?.isEmpty ?? true)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isSearchFocused = false }
            }
        }
        .alert("New Watchlist Category", isPresented: $showNewCategoryAlert) {
            TextField("e.g. Weekend, Sci-Fi", text: $newCategoryName)
            Button("Add") {
                let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                Task {
                    await app.updateSettings { settings in
                        if !settings.watchlistCategories.contains(trimmed) {
                            settings.watchlistCategories.append(trimmed)
                        }
                    }
                    selectedCategory = trimmed
                }
            }
            Button("Cancel", role: .cancel) {}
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

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary.color)
                TextField("Search watchlist", text: $searchQuery)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(theme.textPrimary.color)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.textSecondary.color)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.surfaceElevated.color)
            )

            if isSearchFocused {
                Button {
                    isSearchFocused = false
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textPrimary.color)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(theme.surfaceElevated.color))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
            }
        }
        .padding(.horizontal, Layout.spacing4)
        .padding(.top, Layout.spacing2)
    }

    private func categoryPills(entries: [WatchlistEntry]) -> some View {
        let base = ["All", "Movies", "Series"]
        let custom = app.settings.watchlistCategories
        let extra = entries.compactMap(\.category).filter { !custom.contains($0) }
        let allPills = base + custom + Array(Set(extra)).sorted()

        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(allPills, id: \.self) { pill in
                    let selected = selectedCategory == pill
                    Button {
                        selectedCategory = pill
                    } label: {
                        Chip(text: pill, prominent: selected)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    newCategoryName = ""
                    showNewCategoryAlert = true
                } label: {
                    Chip(text: "+ List", prominent: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Layout.spacing4)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
    }

    private func arrangeList(_ entries: [WatchlistEntry]) -> some View {
        List {
            ForEach(entries) { entry in
                HStack(spacing: 12) {
                    RemoteImage(url: entry.subject.posterURL)
                        .frame(width: 44, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.subject.title)
                            .font(Typography.rowTitle)
                            .foregroundStyle(theme.textPrimary.color)
                            .lineLimit(1)
                        Text(entry.category ?? (entry.subject.isSeries ? "Series" : "Movie"))
                            .font(Typography.metadata)
                            .foregroundStyle(theme.textSecondary.color)
                    }

                    Spacer()

                    Menu {
                        Button("None") {
                            Task { await model.setCategory(subjectID: entry.subject.id, category: nil) }
                        }
                        ForEach(app.settings.watchlistCategories, id: \.self) { cat in
                            Button {
                                Task { await model.setCategory(subjectID: entry.subject.id, category: cat) }
                            } label: {
                                if entry.category == cat {
                                    Label(cat, systemImage: "checkmark")
                                } else {
                                    Text(cat)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "tag")
                            .foregroundStyle(theme.brand.color)
                            .frame(width: 36, height: 36)
                    }
                }
                .listRowBackground(theme.surface.color)
            }
            .onMove { from, to in
                Task { await model.move(fromOffsets: from, toOffset: to) }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
    }

    private func filtered(_ entries: [WatchlistEntry]) -> [WatchlistEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let matchesCategory: Bool = switch selectedCategory {
            case "All": true
            case "Movies": !entry.subject.isSeries
            case "Series": entry.subject.isSeries
            default: entry.category == selectedCategory
            }
            let matchesQuery = q.isEmpty || entry.subject.title.localizedCaseInsensitiveContains(q)
            return matchesCategory && matchesQuery
        }
    }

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
