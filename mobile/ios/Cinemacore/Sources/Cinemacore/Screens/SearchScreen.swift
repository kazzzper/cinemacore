import SwiftUI
import CinemacoreCore

/// Free-text search with type-ahead suggestions.
struct SearchScreen: View {
    let app: AppModel

    @State private var model: SearchViewModel
    @State private var query = ""
    /// The source generation `model` was built against, so a switch rebuilds it.
    @State private var builtGeneration: Int
    /// Recent searches, newest first, one per line. Local to the device: a
    /// search is not something the catalogue needs to know about.
    @AppStorage("search.recent") private var recentRaw = ""
    @FocusState private var isSearchFocused: Bool
    @Environment(\.theme) private var theme

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: SearchViewModel(repository: app.repository))
        _builtGeneration = State(initialValue: app.repositoryGeneration)
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            VStack(spacing: 0) {
                searchBar

                if case .idle = model.state {
                    idleState
                } else {
                    StateView(
                        state: model.state,
                        loading: .spinner,
                        emptyTitle: "No matches",
                        emptyMessage: "Try a different title, genre, or year.",
                        emptyIcon: "magnifyingglass",
                        retry: { await model.submit(query) }
                    ) { subjects in
                        ScrollView {
                            suggestRow
                            PosterGrid(subjects: subjects)
                                .padding(.top, Layout.spacing3)
                            if app.settings.resourceDetectorsEnabled {
                                SearchDownloadsBlock(app: app, subjects: subjects)
                                    .padding(.top, Layout.spacing4)
                            }
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
        }
        // The field's own clear control empties the text; resetting the model
        // here keeps the results and suggestions from outliving the query.
        .onChange(of: query) { _, value in
            if value.isEmpty {
                model.clear()
            } else {
                model.queryChanged(value)
            }
        }
        .task { await model.loadTrending() }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isSearchFocused = false }
            }
        }
        // A source switch changes which catalogue a query runs against. The
        // current results belong to the old one, so they are dropped and the
        // query is re-run rather than left pointing at a source no longer in use.
        .onChange(of: app.repositoryGeneration) { _, generation in
            guard generation != builtGeneration else { return }
            builtGeneration = generation
            model = SearchViewModel(repository: app.repository)
            Task {
                await model.loadTrending()
                if !query.isEmpty { await model.submit(query) }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textSecondary.color)

                TextField("Movies, series, genres", text: $query)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(theme.textPrimary.color)
                    .onSubmit {
                        isSearchFocused = false
                        run(query)
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.textSecondary.color)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: Layout.minimumTarget)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.surfaceElevated.color)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75)
            )

            if isSearchFocused || !query.isEmpty {
                Button {
                    isSearchFocused = false
                    query = ""
                    model.clear()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textPrimary.color)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(theme.surfaceElevated.color))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
            }
        }
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, Layout.spacing2)
    }

    // MARK: - Idle

    /// The first thing a viewer sees in Search is not an empty state; it is
    /// the place their last few queries come back to. A blank screen with a
    /// magnifying glass wasted the one moment where the app could help.
    private var idleState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing5) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Find something to watch")
                        .font(Typography.screenTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    Text("Search by title, genre, or year.")
                        .font(Typography.body)
                        .foregroundStyle(theme.textSecondary.color)
                }

                // The words the source is trending are a better first tap than
                // an empty field: they are what most viewers would have typed.
                if !model.hotWords.isEmpty {
                    VStack(alignment: .leading, spacing: Layout.spacing3) {
                        Text("Trending searches")
                            .font(Typography.sectionTitle)
                            .foregroundStyle(theme.textPrimary.color)
                        ScrollView(.horizontal) {
                            HStack(spacing: Layout.spacing2) {
                                ForEach(model.hotWords, id: \.self) { word in
                                    Button {
                                        run(word)
                                    } label: {
                                        Chip(text: word)
                                            .frame(minHeight: Layout.minimumTarget)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }

                rankingEntry

                if !recents.isEmpty {
                    VStack(alignment: .leading, spacing: Layout.spacing3) {
                        HStack {
                            Text("Recent")
                                .font(Typography.sectionTitle)
                                .foregroundStyle(theme.textPrimary.color)
                            Spacer()
                            Button("Clear") { recentRaw = "" }
                                .font(Typography.metadata.weight(.semibold))
                                .foregroundStyle(theme.textSecondary.color)
                                .frame(minHeight: Layout.minimumTarget)
                        }

                        ScrollView(.horizontal) {
                            HStack(spacing: Layout.spacing2) {
                                ForEach(recents, id: \.self) { term in
                                    Button {
                                        run(term)
                                    } label: {
                                        Chip(text: term)
                                            .frame(minHeight: Layout.minimumTarget)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }
            }
            .padding(Layout.spacing4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// The ranked list had no door anywhere in the app; the idle search screen
    /// is where a viewer with nothing in mind is already standing.
    private var rankingEntry: some View {
        NavigationLink(value: Route.rankings) {
            HStack(spacing: Layout.spacing3) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.brand.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Top today")
                        .font(Typography.body.weight(.semibold))
                        .foregroundStyle(theme.textPrimary.color)
                    Text("The source's own ranking")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Typography.metadata.weight(.semibold))
                    .foregroundStyle(theme.textSecondary.color)
            }
            .padding(Layout.spacing4)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surfaceElevated.color)
            )
            .frame(minHeight: Layout.minimumTarget)
        }
        .buttonStyle(.plain)
    }

    private var recents: [String] {
        recentRaw.split(separator: "\n").map(String.init)
    }

    private func remember(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = recents.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        recentRaw = list.prefix(8).joined(separator: "\n")
    }

    /// Every path that actually searches goes through here, so a query cannot
    /// reach the catalogue without also being remembered.
    private func run(_ term: String) {
        query = term
        remember(term)
        Task { await model.submit(term) }
    }

    @ViewBuilder
    private var suggestRow: some View {
        if !model.suggestions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.spacing2) {
                    ForEach(model.suggestions, id: \.self) { suggestion in
                        Button {
                            run(suggestion)
                        } label: {
                            Chip(text: suggestion)
                                .frame(minHeight: Layout.minimumTarget)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
            }
        }
    }
}
