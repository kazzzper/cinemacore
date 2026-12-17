import SwiftUI
import CinemacoreCore

/// The landing screen: a hero title above a stack of rails.
struct HomeScreen: View {
    let app: AppModel

    @State private var model: HomeViewModel
    /// The source generation `model` was built against, so a switch rebuilds it.
    @State private var builtGeneration: Int
    @State private var filters: [FilterGroup] = []
    @State private var filterSelection = FilterSelection()
    @State private var filteredTitles: [Subject]?
    @State private var showFilterSheet = false
    @Environment(\.theme) private var theme

    /// Compact on purpose: art plus actions stay under 390pt, so a small screen
    /// still shows the first rail without scrolling.
    private let heroArtHeight: CGFloat = 300

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: HomeViewModel(repository: app.repository))
        _builtGeneration = State(initialValue: app.repositoryGeneration)
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            VStack(spacing: 0) {
                if !app.isLive {
                    DemoSourceBanner(note: app.sourceNote, isLive: false)
                }

                topNavPills

                StateView(
                    state: model.state,
                    loading: .homeSkeleton,
                    emptyTitle: "No titles yet",
                    emptyMessage: "The catalog came back empty.",
                    emptyIcon: "popcorn",
                    retry: { await model.load() }
                ) { page in
                    rails(page)
                }
            }
        }
        .navigationTitle("Cinemacore")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if app.settings.liveTvEnabled {
                    NavigationLink(value: Route.liveTV) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "tv")
                                .font(.system(size: 16, weight: .semibold))
                            Circle()
                                .fill(theme.brand.color)
                                .frame(width: 6, height: 6)
                                .offset(x: 2, y: -2)
                        }
                    }
                    .accessibilityLabel("Live TV")
                }
                if app.settings.ottHubEnabled {
                    NavigationLink(value: Route.ottHub) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("OTT Hub")
                }
            }
        }
        .overlay {
            if showFilterSheet {
                netflixCategoriesOverlay
            }
        }
        .refreshable { await app.reloadHistory(); await model.load() }
        .task {
            // Cheap local read: the rail follows a resumed episode without
            // refetching the catalogue.
            await app.reloadHistory()
            await model.loadIfNeeded()
            filters = (try? await app.repository.filters(subjectType: 1)) ?? []
        }
        // A source switch swaps the repository out from under this view model.
        // Rebuilding it here — rather than remounting the whole navigation stack
        // — is what lets the switch happen without losing where the viewer was.
        .onChange(of: app.repositoryGeneration) { _, generation in
            guard generation != builtGeneration else { return }
            builtGeneration = generation
            model = HomeViewModel(repository: app.repository)
            Task { await model.load() }
        }
    }

    @ViewBuilder
    private func rails(_ page: Page) -> some View {
        let sections = model.visibleSections(
            hiding: app.settings.hiddenRails,
            order: app.settings.categoryOrder
        )
        let resume = app.settings.hiddenRails.contains(ContinueWatching.title)
            ? []
            : ContinueWatching.points(from: app.history)
        if sections.isEmpty && resume.isEmpty {
            EditorialEmptyPanel(
                title: "Every rail is hidden",
                message: "Turn a rail back on in Manage Categories to restore your home programme.",
                systemImage: "rectangle.stack.slash"
            ) {
                NavigationLink(value: Route.manageCategories) {
                    Text("Manage Categories")
                }
                .glassButton(prominent: true)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.spacing6) {
                    if let filteredTitles {
                        if filteredTitles.isEmpty {
                            EditorialEmptyPanel(
                                title: "No titles match",
                                message: "Clear a filter to see the rest of the catalogue.",
                                systemImage: "line.3.horizontal.decrease.circle"
                            ) { EmptyView() }
                        } else {
                            RailView(section: CatalogSection(title: "Filtered", items: filteredTitles))
                        }
                    } else {
                        if let featured = sections.first?.items.first {
                            hero(featured)
                        }
                        if !resume.isEmpty {
                            continueWatching(resume)
                        }
                        if !model.discovery.isEmpty && !app.settings.hiddenRails.contains("Discovery") {
                            discoverySpotlight(model.discovery)
                        }
                        let firstID = sections.first?.id
                        ForEach(sections) { section in
                            if section.id == firstID && section.items.count >= 3 {
                                topTenRail(section)
                            } else {
                                RailView(section: section)
                            }
                        }
                    }
                }
                .padding(.vertical, Layout.spacing4)
            }
        }
    }

    /// Pinned Netflix-style top navigation bar: Top Today + Categories ▾.
    private var topNavPills: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    NavigationLink(value: Route.rankings) {
                        Text("Top Today")
                            .netflixPillStyle(active: false, theme: theme)
                    }
                    .buttonStyle(.plain)

                    if !filters.isEmpty {
                        let active = !filterSelection.genre.isEmpty || !filterSelection.year.isEmpty
                        let label = [filterSelection.genre, filterSelection.year]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showFilterSheet = true }
                        } label: {
                            HStack(spacing: 5) {
                                Text(active ? label : "Categories")
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .netflixPillStyle(active: active, theme: theme)
                        }
                        .buttonStyle(.plain)

                        if active {
                            Button {
                                filterSelection = FilterSelection()
                                filteredTitles = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(theme.textPrimary.color)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(Color.white.opacity(0.08)))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear category filter")
                        }
                    }
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
        }
        .background(theme.background.color.opacity(0.92))
    }

    /// Full-screen Netflix-style centered category picker with bottom circular close button.
    private var netflixCategoriesOverlay: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.78))
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    Button {
                        filterSelection = FilterSelection()
                        filteredTitles = nil
                        withAnimation(.easeOut(duration: 0.2)) { showFilterSheet = false }
                    } label: {
                        Text("All Categories")
                            .font(
                                filterSelection.genre.isEmpty && filterSelection.year.isEmpty
                                    ? .title2.weight(.bold)
                                    : .title3.weight(.medium)
                            )
                            .foregroundStyle(
                                filterSelection.genre.isEmpty && filterSelection.year.isEmpty
                                    ? .white
                                    : theme.textSecondary.color
                            )
                    }
                    .buttonStyle(.plain)

                    ForEach(filters.filter { $0.key == "genre" || $0.key == "year" }) { group in
                        Text(group.key == "genre" ? "GENRES" : "YEARS")
                            .font(.caption2.weight(.bold))
                            .tracking(1.6)
                            .foregroundStyle(theme.accent.color)
                            .padding(.top, 8)

                        ForEach(group.values.prefix(18), id: \.self) { value in
                            let selected = group.key == "genre"
                                ? filterSelection.genre == value
                                : filterSelection.year == value
                            Button {
                                if group.key == "genre" {
                                    filterSelection.genre = selected ? "" : value
                                } else {
                                    filterSelection.year = selected ? "" : value
                                }
                                withAnimation(.easeOut(duration: 0.2)) { showFilterSheet = false }
                                Task { await applyFilters() }
                            } label: {
                                Text(value)
                                    .font(selected ? .title2.weight(.bold) : .title3.weight(.regular))
                                    .foregroundStyle(selected ? .white : theme.textSecondary.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 64)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            Button {
                withAnimation(.easeOut(duration: 0.2)) { showFilterSheet = false }
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.white))
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 28)
            .accessibilityLabel("Close categories")
        }
        .transition(.opacity)
    }

    private func applyFilters() async {
        if filterSelection.genre.isEmpty && filterSelection.year.isEmpty {
            filteredTitles = nil
            return
        }
        filteredTitles = (try? await app.repository.browse(selection: filterSelection)) ?? []
    }

    private func discoverySpotlight(_ items: [Subject]) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            RailHeader(title: "Discovery")

            ScrollView(.horizontal) {
                LazyHStack(spacing: Layout.spacing3) {
                    ForEach(items) { subject in
                        NavigationLink(value: Route.detail(subject)) {
                            EditorialSpotlightCard(
                                subject: subject,
                                eyebrow: (subject.kind ?? "featured").uppercased(),
                                hook: subject.metadataLine.isEmpty ? nil : subject.metadataLine
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollClipDisabled()
        }
    }

    private func topTenRail(_ section: CatalogSection) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            RailHeader(title: section.title)

            ScrollView(.horizontal) {
                LazyHStack(spacing: Layout.spacing3) {
                    ForEach(Array(section.items.prefix(10).enumerated()), id: \.element.id) { idx, subject in
                        NavigationLink(value: Route.detail(subject)) {
                            Top10PosterView(subject: subject, rank: idx + 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollClipDisabled()
        }
    }

    /// The app's own Continue Watching rail.
    ///
    /// A resume row has to open the title at the saved position, which a
    /// catalogue rail cannot do — it only carries a subject. It is also the one
    /// home row that cannot disappear with a provider session, because the
    /// points are stored on the device.
    private func continueWatching(_ points: [ResumePoint]) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            RailHeader(title: ContinueWatching.title)

            ScrollView(.horizontal) {
                LazyHStack(spacing: Layout.spacing3) {
                    ForEach(points) { point in
                        let req = PlaybackRequest(resume: point)
                        NavigationLink(value: Route.player(req)) {
                            ContinueWatchingCard(
                                subject: req.subject,
                                progress: point.progress,
                                subtitle: resumeLine(point)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(resumeLabel(point))
                    }
                }
                .padding(.horizontal, Layout.spacing4)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollClipDisabled()
        }
    }

    /// Three points of red on a dark track, pinned to the poster: the same
    /// progress language the downloads screen and the player scrubber use.
    private func resumeProgress(_ point: ResumePoint) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.45))
                Rectangle()
                    .fill(theme.brand.color)
                    .frame(
                        width: proxy.size.width * min(max(point.progress, 0), 1)
                    )
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    /// The facts that decide whether a tap continues: what episode, and how
    /// much of the sitting is left.
    private func resumeLine(_ point: ResumePoint) -> String {
        [point.episodeLabel, point.remainingText]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func resumeLabel(_ point: ResumePoint) -> String {
        let facts = resumeLine(point)
        return facts.isEmpty ? "Resume \(point.title)" : "Resume \(point.title), \(facts)"
    }

    private func posterURL(_ poster: String?) -> URL? {
        guard let poster, !poster.isEmpty else { return nil }
        return URL(string: poster.hasPrefix("//") ? "https:" + poster : poster)
    }

    /// The lead title of the first visible rail. Nothing renders when the rail
    /// is empty, so an empty page stays an empty page.
    ///
    /// The actions sit below the artwork rather than on it: glass over artwork
    /// is what `ADR 0003` rules out, and the detail screen's header does the
    /// same.
    private func hero(_ subject: Subject) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: subject.posterURL)
                    .frame(height: heroArtHeight)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    // Two scrims: a long dissolve into the canvas, plus a
                    // denser foot so the title holds over bright artwork.
                    .overlay(BrandGradient.heroScrim(for: theme))
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.55)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 180)
                    }

                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    Text("FEATURED")
                        .font(Typography.badge)
                        .kerning(1.4)
                        .foregroundStyle(theme.accent.color)

                    Text(subject.title)
                        .font(Typography.screenTitle)
                        .foregroundStyle(theme.textPrimary.color)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)

                    if !subject.metadataLine.isEmpty {
                        Text(subject.metadataLine)
                            .font(Typography.metadata)
                            .foregroundStyle(theme.textSecondary.color)
                            .lineLimit(1)
                    }
                }
                .padding(Layout.spacing4)
            }
            .clipShape(RoundedRectangle(cornerRadius: Layout.radiusLarge, style: .continuous))

            HeroActions(subject: subject, app: app)
        }
        .padding(.horizontal, Layout.spacing4)
    }
}

private extension View {
    func netflixPillStyle(active: Bool, theme: Theme) -> some View {
        self
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active ? .white : theme.textPrimary.color)
            .padding(.horizontal, 15)
            .frame(height: 34)
            .background(
                Capsule(style: .continuous)
                    .fill(active ? theme.brand.color : Color.white.opacity(0.08))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        active ? theme.brand.color : Color.white.opacity(0.22),
                        lineWidth: 0.5
                    )
            )
            .contentShape(Capsule(style: .continuous))
    }
}

/// Play, save, or read more — the three things a billboard is for.
///
/// Play keeps the full width because it is the one action the screen exists
/// for; save and details are icon buttons at the same height, so the row never
/// looks like three equal choices.
private struct HeroActions: View {
    let subject: Subject
    let app: AppModel

    @State private var saved = false
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Layout.spacing2) {
            NavigationLink(value: Route.player(PlaybackRequest(subject: subject))) {
                Label("Play", systemImage: "play.fill")
                    .font(Typography.button)
                    .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
            }
            .glassButton(prominent: true)

            iconButton(
                saved ? "bookmark.fill" : "bookmark",
                label: saved ? "Remove from watchlist" : "Add to watchlist"
            ) {
                saved = await app.toggleWatchlist(subject)
            }

            NavigationLink(value: Route.detail(subject)) {
                Image(systemName: "info.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.textPrimary.color)
                    .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
            }
            .glassButton()
            .accessibilityLabel("Details")
        }
        .task(id: subject.id) { saved = app.isInWatchlist(subject.id) }
    }

    private func iconButton(
        _ symbol: String,
        label: String,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.textPrimary.color)
                .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
        }
        .glassButton()
        .accessibilityLabel(label)
    }
}
