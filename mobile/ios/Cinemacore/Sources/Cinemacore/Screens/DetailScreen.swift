import SwiftUI
import CinemacoreCore

/// One title: art, metadata, cast, and the episode tree for a series.
struct DetailScreen: View {
    let app: AppModel
    let subject: Subject

    @State private var model: DetailViewModel
    @State private var isInWatchlist = false
    @State private var showsEpisodePicker = false
    @State private var downloadNotice: String?
    /// Targets waiting for the quality picker, and the rungs it resolved.
    @State private var qualityTargets: [DownloadTarget]?
    @State private var detectedResources: [ResourceDetector] = []
    @State private var isLoadingResources = false
    @State private var resourceError: String?
    @State private var qualityChoices: [StreamRendition] = []
    /// A resolve is in flight; the sheet appears when it lands.
    @State private var isResolvingQuality = false
    /// The source generation this screen's view model was built against.
    ///
    /// A detail page opened from a search result or a rail outlives a provider
    /// switch, and its view model captured the old repository in `init`. Left
    /// alone it keeps loading from a source the app is no longer using — which
    /// is one of the ways a switch looked like "the app needs restarting".
    @State private var builtGeneration: Int
    /// The saved position to offer when a season opens, and the season whose
    /// offer was declined, so it does not reappear on the same screen.
    @State private var continuePoint: ResumePoint?
    @State private var dismissedContinueSeason: Int?
    @State private var pendingResume: PlaybackRequest?
    @Environment(\.theme) private var theme

    init(subject: Subject, app: AppModel, season: Int? = nil) {
        self.subject = subject
        self.app = app
        _model = State(
            initialValue: DetailViewModel(subject: subject, repository: app.repository, season: season)
        )
        _builtGeneration = State(initialValue: app.repositoryGeneration)
    }

    /// The loaded detail carries the dub list and resource ids; the outer row
    /// passed into the screen often has neither. Playing from the outer copy
    /// silently dropped the audio dubs for films.
    private var playbackSubject: Subject {
        model.state.value?.subject ?? subject
    }

    private var playback: PlaybackRequest {
        PlaybackRequest(
            subject: playbackSubject,
            season: model.isSeries ? model.selectedSeason : nil,
            episode: model.selectedEpisode,
            resourceId: model.selectedLanguage?.resourceId
        )
    }

    /// Built from the row's own episode so the destination cannot pick up a
    /// stale selection when the tap and `selectEpisode` land in the same tick.
    private func playbackRequest(for episode: Episode) -> PlaybackRequest {
        PlaybackRequest(
            subject: playbackSubject,
            season: episode.season,
            episode: episode,
            resourceId: model.selectedLanguage?.resourceId
        )
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            StateView(
                state: model.state,
                emptyTitle: "Nothing to show",
                emptyMessage: "This title has no details yet.",
                emptyIcon: "film",
                retry: { await model.load() }
            ) { detail in
                ScrollView {
                    VStack(alignment: .leading, spacing: Layout.spacing5) {
                        hero(detail.subject)
                        actions(detail.subject)
                        metadata(detail.subject)

                        if let synopsis = detail.subject.synopsis, !synopsis.isEmpty {
                            Text(synopsis)
                                .font(Typography.body)
                                .foregroundStyle(theme.textSecondary.color)
                                .padding(.horizontal, Layout.spacing4)
                        }

                        if !detail.subject.cast.isEmpty {
                            castRow(detail.subject.cast)
                        }

                        if model.isSeries, !detail.seasons.isEmpty {
                            episodeSection
                        }

                        if !model.related.isEmpty {
                            RailView(
                                section: CatalogSection(title: "More like this", items: model.related),
                                posterWidth: 112
                            )
                        }
                    }
                    .padding(.bottom, Layout.spacing8)
                }
            }
        }
        .navigationTitle(subject.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { isInWatchlist = await app.toggleWatchlist(subject) }
                } label: {
                    Image(systemName: isInWatchlist ? "bookmark.fill" : "bookmark")
                }
                .tint(theme.brand.color)
                .accessibilityLabel(isInWatchlist ? "Remove from watchlist" : "Add to watchlist")
            }
        }
        .task {
            isInWatchlist = app.isInWatchlist(subject.id)
            // Returning from the player used to refetch the title and blank the
            // page behind a spinner; the loaded page is still valid.
            await model.loadIfNeeded()
            await offerContinue()
        }
        // A source switch replaces the catalogue underneath this page. Rebuilding
        // the view model against the new repository (and reloading) is what keeps
        // the page honest instead of showing the previous provider's episode tree.
        .onChange(of: app.repositoryGeneration) { _, generation in
            guard generation != builtGeneration else { return }
            builtGeneration = generation
            model = DetailViewModel(
                subject: subject,
                repository: app.repository,
                season: model.selectedSeason
            )
            Task { await model.load() }
        }
        .sheet(isPresented: $showsEpisodePicker) { episodePicker }
        .sheet(
            isPresented: Binding(
                get: { qualityTargets != nil },
                set: {
                    if !$0 {
                        qualityTargets = nil
                        isResolvingQuality = false
                        isLoadingResources = false
                        detectedResources = []
                        resourceError = nil
                    }
                }
            )
        ) {
            DownloadQualitySheet(
                choices: qualityChoices,
                detectedResources: detectedResources,
                isLoading: isResolvingQuality,
                isLoadingResources: isLoadingResources,
                resourceError: resourceError,
                onSelect: { choice in
                    guard let targets = qualityTargets else { return }
                    let picked = targets.map { $0.at(choice.quality) }
                    qualityTargets = nil
                    Task { await queue(picked) }
                },
                onSelectResource: { resource in
                    qualityTargets = nil
                    Task {
                        let outcome = await app.enqueueResourceDownload(
                            subject: downloadSubject,
                            resource: resource
                        )
                        downloadNotice = outcome.message
                    }
                },
                onCancel: {
                    qualityTargets = nil
                    isResolvingQuality = false
                    isLoadingResources = false
                    detectedResources = []
                    resourceError = nil
                }
            )
        }
        .alert("Download", isPresented: noticeIsPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloadNotice ?? "")
        }
        .sheet(item: $continuePoint) { point in
            continueCard(point)
        }
        .navigationDestination(isPresented: resumeDestination) {
            if let request = pendingResume {
                PlayerScreen(request: request, app: app)
            }
        }
    }

    // MARK: - Continue watching

    private var resumeDestination: Binding<Bool> {
        Binding(
            get: { pendingResume != nil },
            set: { if !$0 { pendingResume = nil } }
        )
    }

    private func selectSeason(_ season: Int) {
        model.selectSeason(season)
        dismissedContinueSeason = nil
        Task { await offerContinue() }
    }

    /// Offers the saved episode for the season on screen.
    ///
    /// Only the opened season is offered, and only when it is worth resuming: a
    /// title finished to the credits would otherwise ask to start it again.
    private func offerContinue() async {
        guard model.isSeries else { return }
        let season = model.selectedSeason
        guard dismissedContinueSeason != season else { return }
        guard let point = await app.resumePoint(for: subject.id),
              point.season == season,
              point.durationSeconds - point.positionSeconds > 60
        else { return }
        continuePoint = point
    }

    private func continueCard(_ point: ResumePoint) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing4) {
            Capsule()
                .fill(theme.separator.color)
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)

            Text("Continue watching")
                .font(Typography.metadata.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(theme.textSecondary.color)
                .textCase(.uppercase)

            Text(episodeLine(point))
                .font(.system(.title2, weight: .heavy))
                .foregroundStyle(theme.textPrimary.color)

            Text(remainingText(point))
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary.color)

            HStack(spacing: Layout.spacing3) {
                Button {
                    dismissedContinueSeason = model.selectedSeason
                    continuePoint = nil
                    pendingResume = PlaybackRequest(resume: point)
                } label: {
                    Label("Resume", systemImage: "play.fill")
                        .font(Typography.button)
                        .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.brand.color)

                Button("Not now") {
                    dismissedContinueSeason = model.selectedSeason
                    continuePoint = nil
                }
                .font(Typography.button)
                .frame(minHeight: Layout.minimumTarget)
            }
        }
        .padding(Layout.spacing5)
        .presentationDetents([.height(286)])
        .presentationBackground(theme.surface.color)
    }

    private func episodeLine(_ point: ResumePoint) -> String {
        "Season \(point.season ?? 1) · Episode \(point.episode ?? 1)"
    }

    private func remainingText(_ point: ResumePoint) -> String {
        let remaining = Int(((point.durationSeconds - point.positionSeconds) / 60).rounded(.up))
        return remaining > 1 ? "\(remaining) min left" : "A few minutes left"
    }

    // MARK: - Downloads

    /// The downloaded title, resolved once the detail call has the full subject.
    private var downloadSubject: Subject { model.state.value?.subject ?? subject }

    private func startDownload() {
        guard subject.isSeries else {
            resolveQuality([DownloadTarget()], season: nil, episode: nil)
            return
        }
        guard !model.episodes.isEmpty else {
            downloadNotice = "This series has no episodes to download yet."
            return
        }
        showsEpisodePicker = true
    }

    /// The season's episodes, with the whole-season action as the leading row —
    /// `SelectionSheet` already renders exactly that shape for the subtitle
    /// picker, so the picker is reused rather than rebuilt.
    private var episodePicker: some View {
        SelectionSheet(
            title: "Download \(subject.title)",
            items: model.episodes,
            label: { "\($0.number). \($0.displayTitle)" },
            isSelected: { _ in false },
            onSelect: { episode in
                showsEpisodePicker = false
                resolveQuality(
                    [DownloadTarget(season: episode.season, episode: episode)],
                    season: episode.season,
                    episode: episode
                )
            },
            detail: { $0.durationText },
            noneLabel: "Download Season \(model.selectedSeason) · \(model.episodes.count) episodes",
            onSelectNone: {
                showsEpisodePicker = false
                let targets = model.episodes.map { DownloadTarget(season: $0.season, episode: $0) }
                guard let first = targets.first else { return }
                resolveQuality(targets, season: first.season, episode: first.episode)
            }
        )
    }

    /// Asks the source what this target may be kept at, then shows the picker.
    ///
    /// Resolving before the sheet means an episode with nothing downloadable
    /// says so instead of offering an empty list; a whole season is resolved
    /// from its first episode, and every target is re-matched at dequeue time.
    private func resolveQuality(_ targets: [DownloadTarget], season: Int?, episode: Episode?) {
        guard !targets.isEmpty else {
            downloadNotice = "This series has no episodes to download yet."
            return
        }
        guard !isResolvingQuality else { return }
        isResolvingQuality = true
        qualityChoices = []
        detectedResources = []
        resourceError = nil
        let shouldDetect = app.settings.resourceDetectorsEnabled && (targets.count == 1 || season != nil)
        let detectEpisode = targets.count == 1 ? episode?.number : nil
        isLoadingResources = shouldDetect
        qualityTargets = targets
        Task {
            let options = await app.downloadQualityOptions(
                subjectID: downloadSubject.id,
                season: season,
                episode: episode?.number
            )
            isResolvingQuality = false
            guard qualityTargets != nil else { return }
            qualityChoices = options.choices

            if !shouldDetect {
                if options.choices.isEmpty {
                    qualityTargets = nil
                    downloadNotice = options.rejection
                        ?? "The provider offered no downloadable quality for that episode."
                }
                return
            }

            // Run resource detectors alongside download resolution so users
            // get third-party files inside the same Download quality sheet.
            do {
                let found = try await app.findResources(
                    title: downloadSubject.title,
                    year: downloadSubject.year,
                    season: season,
                    episode: detectEpisode
                )
                guard qualityTargets != nil else { return }
                detectedResources = found
            } catch let error as CinemacoreError {
                guard qualityTargets != nil else { return }
                resourceError = error.userMessage
            } catch {
                guard qualityTargets != nil else { return }
                resourceError = "Could not check extra download sources."
            }
            isLoadingResources = false
            if qualityChoices.isEmpty && detectedResources.isEmpty && resourceError == nil {
                qualityTargets = nil
                downloadNotice = options.rejection
                    ?? "No downloadable files were found for this title."
            }
        }
    }

    private func queue(_ targets: [DownloadTarget]) async {
        showsEpisodePicker = false
        downloadNotice = await app.enqueueDownload(subject: downloadSubject, targets: targets).message
    }

    private var noticeIsPresented: Binding<Bool> {
        Binding(
            get: { downloadNotice != nil },
            set: { if !$0 { downloadNotice = nil } }
        )
    }

    // MARK: - Sections

    private func hero(_ subject: Subject) -> some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: subject.posterURL)
                .frame(height: 320)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(BrandGradient.heroScrim(for: theme))

            VStack(alignment: .leading, spacing: Layout.spacing2) {
                Text(subject.isSeries ? "SERIES" : "FILM")
                    .font(.caption2.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(theme.accent.color)
                Text(subject.title)
                    .font(Typography.screenTitle)
                    .foregroundStyle(theme.textPrimary.color)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Layout.spacing4)
            .padding(.bottom, Layout.spacing4)
        }
        .frame(height: 320)
    }

    private func actions(_ subject: Subject) -> some View {
        HStack(spacing: Layout.spacing3) {
            NavigationLink(value: Route.player(playback)) {
                Label(
                    subject.isSeries && model.selectedEpisode != nil ? "Play Episode" : "Play",
                    systemImage: "play.fill"
                )
                .font(Typography.button)
                .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
            }
            .glassButton(prominent: true)

            if app.isEnabled(.downloads) {
                Button {
                    startDownload()
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                        .font(Typography.button)
                        .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
                }
                .glassButton()
            }

            if subject.isSeries, let episode = model.selectedEpisode {
                Text("S\(episode.season) E\(episode.number)")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
        }
        .padding(.horizontal, Layout.spacing4)
    }

    @ViewBuilder
    private func metadata(_ subject: Subject) -> some View {
        let chips = subject.genres + subject.dubs
        if !chips.isEmpty || subject.yearText != nil || subject.durationText != nil {
            ScrollView(.horizontal) {
                HStack(spacing: Layout.spacing2) {
                    if let year = subject.yearText { Chip(text: year) }
                    if let duration = subject.durationText { Chip(text: duration) }
                    ForEach(chips, id: \.self) { Chip(text: $0) }
                }
                .padding(.horizontal, Layout.spacing4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func castRow(_ cast: [CastMember]) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            Text("Cast")
                .font(Typography.sectionTitle)
                .foregroundStyle(theme.textPrimary.color)
                .padding(.horizontal, Layout.spacing4)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Layout.spacing4) {
                    ForEach(cast) { member in
                        NavigationLink(value: Route.person(member.name)) {
                            VStack(spacing: 6) {
                                RemoteImage(url: member.avatarURL)
                                    .frame(width: 64, height: 64)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(theme.separator.color, lineWidth: 0.5))
                                Text(member.name)
                                    .font(Typography.metadata.weight(.medium))
                                    .foregroundStyle(theme.textPrimary.color)
                                    .lineLimit(2)
                                if !member.role.isEmpty {
                                    Text(member.role)
                                        .font(Typography.badge)
                                        .foregroundStyle(theme.textSecondary.color)
                                        .lineLimit(2)
                                }
                            }
                            .frame(width: 84)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            HStack {
                Text("Episodes")
                    .font(Typography.sectionTitle)
                    .foregroundStyle(theme.textPrimary.color)
                Spacer()
                if model.seasons.count > 1 {
                    Menu {
                        ForEach(model.seasons) { season in
                            Button(season.title) { selectSeason(season.number) }
                        }
                    } label: {
                        Label("Season \(model.selectedSeason)", systemImage: "chevron.up.chevron.down")
                            .font(Typography.metadata)
                    }
                    .tint(theme.brand.color)
                }
            }
            .padding(.horizontal, Layout.spacing4)

            ForEach(model.episodes) { episode in
                episodeRow(episode)
            }
        }
    }

    /// One episode: play it, or download just it.
    ///
    /// The download control is a sibling of the `NavigationLink`, not a child.
    /// A button nested inside a link hands its tap to the link on iOS, so the
    /// old "download this episode" affordance — which only existed as a
    /// whole-season sheet — became the only way to get one episode. Splitting
    /// the row gives each action its own 44 pt target and makes the per-episode
    /// icon possible.
    private func episodeRow(_ episode: Episode) -> some View {
        HStack(spacing: Layout.spacing2) {
            NavigationLink(value: Route.player(playbackRequest(for: episode))) {
                HStack(spacing: Layout.spacing3) {
                    RemoteImage(url: episode.stillURL)
                        .frame(width: 96, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(episode.number). \(episode.displayTitle)")
                            .font(Typography.rowTitle)
                            .foregroundStyle(theme.textPrimary.color)
                            .lineLimit(2)
                        if let duration = episode.durationText {
                            Text(duration)
                                .font(Typography.metadata)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                    Spacer(minLength: 0)

                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.background.color)
                        .frame(width: 28, height: 28)
                        .background(theme.brand.color, in: Circle())
                        .accessibilityHidden(true)

                    if model.selectedEpisode?.id == episode.id {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.brand.color)
                    }
                }
                .contentShape(Rectangle())
                .frame(minHeight: Layout.minimumTarget)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { model.selectEpisode(episode) })
            .accessibilityHint("Plays this episode")

            if app.isEnabled(.downloads) {
                episodeDownloadButton(episode)
            }
        }
        .padding(.horizontal, Layout.spacing4)
    }

    /// What the queue already knows about this episode, so the icon can show it
    /// rather than offering a download the viewer already has.
    private func downloadState(for episode: Episode) -> DownloadStatus? {
        let matches = app.downloads.filter {
            $0.subjectID == subject.id
                && $0.season == episode.season
                && $0.episode == episode.number
        }
        // A finished copy outranks one still in flight: it is the state the
        // viewer cares about. Ranking lives here rather than reusing the core's
        // presentation order, which is internal to that module.
        if matches.contains(where: { $0.status == .completed }) { return .completed }
        for status in [DownloadStatus.downloading, .queued, .paused, .failed]
        where matches.contains(where: { $0.status == status }) {
            return status
        }
        return nil
    }

    private func episodeDownloadButton(_ episode: Episode) -> some View {
        let status = downloadState(for: episode)
        let symbol: String = switch status {
        case .completed: "arrow.down.circle.fill"
        case .queued, .downloading, .paused: "arrow.down.circle.dotted"
        case .failed: "arrow.down.circle"
        case nil: "arrow.down.circle"
        }
        return Button {
            resolveQuality(
                [DownloadTarget(season: episode.season, episode: episode)],
                season: episode.season,
                episode: episode
            )
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(status == .completed ? theme.brand.color : theme.textPrimary.color)
                .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
        }
        .buttonStyle(.plain)
        .disabled(status == .completed || status == .queued || status == .downloading)
        .opacity(status == .completed ? 1 : 0.9)
        .accessibilityLabel(
            status == .completed
                ? "Episode \(episode.number) is downloaded"
                : "Download episode \(episode.number)"
        )
        .accessibilityHint("Queues this episode for offline playback")
    }
}

/// The qualities one download may be kept at.
///
/// Shown before anything is queued, because the choice is a storage decision:
/// a 1080p season is gigabytes and the provider's ladder is the only place the
/// viewer can see that. Only rungs the engine can actually keep are resolved by
/// the caller, so every row here is a download that will run.
private struct DownloadQualitySheet: View {
    let choices: [StreamRendition]
    let detectedResources: [ResourceDetector]
    let isLoading: Bool
    let isLoadingResources: Bool
    let resourceError: String?
    let onSelect: (StreamRendition) -> Void
    let onSelectResource: (ResourceDetector) -> Void
    let onCancel: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            Group {
                if (isLoading || isLoadingResources) && choices.isEmpty && detectedResources.isEmpty {
                    VStack(spacing: Layout.spacing3) {
                        ProgressView()
                            .tint(theme.brand.color)
                        Text(isLoading ? "Loading available qualities…" : "Checking extra download sources…")
                            .font(Typography.metadata)
                            .foregroundStyle(theme.textSecondary.color)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Layout.spacing2) {
                            if !choices.isEmpty {
                                Text("The download keeps this quality. Playback can still pick another source later.")
                                    .font(Typography.metadata)
                                    .foregroundStyle(theme.textSecondary.color)
                                    .padding(.bottom, Layout.spacing2)

                                ForEach(choices) { choice in
                                    Button { onSelect(choice) } label: {
                                        HStack(spacing: Layout.spacing2) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(qualityLabel(choice))
                                                    .font(Typography.body.weight(.medium))
                                                    .foregroundStyle(theme.textPrimary.color)
                                                Text(detail(choice))
                                                    .font(Typography.metadata)
                                                    .foregroundStyle(theme.textSecondary.color)
                                            }
                                            Spacer(minLength: 0)
                                            if let size = choice.formattedSize {
                                                Text(size)
                                                    .font(Typography.metadata.weight(.semibold))
                                                    .foregroundStyle(theme.textPrimary.color)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(theme.surface.color, in: Capsule())
                                            }
                                            Image(systemName: "arrow.down.circle")
                                                .font(.system(size: 18))
                                                .foregroundStyle(theme.brand.color)
                                        }
                                        .padding(Layout.spacing3)
                                        .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget, alignment: .leading)
                                        .background(theme.surfaceElevated.color, in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Download \(qualityLabel(choice))")
                                    .accessibilityHint(detail(choice))
                                }
                            }

                            if isLoadingResources || !detectedResources.isEmpty || resourceError != nil {
                                Text("More sources")
                                    .font(Typography.rowTitle)
                                    .foregroundStyle(theme.textPrimary.color)
                                    .padding(.top, choices.isEmpty ? 0 : Layout.spacing3)
                                Text("Files come from a third-party site and may be slow or unavailable.")
                                    .font(.caption)
                                    .foregroundStyle(theme.textSecondary.color)
                            }

                            if isLoadingResources {
                                HStack(spacing: Layout.spacing2) {
                                    ProgressView()
                                        .tint(theme.brand.color)
                                    Text("Checking extra download sources…")
                                        .font(Typography.metadata)
                                        .foregroundStyle(theme.textSecondary.color)
                                }
                                .padding(.vertical, Layout.spacing2)
                            } else if let resourceError {
                                Text(resourceError)
                                    .font(Typography.metadata)
                                    .foregroundStyle(theme.textSecondary.color)
                                    .padding(.vertical, Layout.spacing1)
                            }

                            ForEach(detectedResources) { resource in
                                Button { onSelectResource(resource) } label: {
                                    HStack(spacing: Layout.spacing2) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(resource.name)
                                                .font(Typography.body.weight(.medium))
                                                .foregroundStyle(theme.textPrimary.color)
                                                .lineLimit(2)
                                            Text(resourceMeta(resource))
                                                .font(Typography.metadata)
                                                .foregroundStyle(theme.textSecondary.color)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.down.circle")
                                            .font(.system(size: 18))
                                            .foregroundStyle(theme.brand.color)
                                    }
                                    .padding(Layout.spacing3)
                                    .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget, alignment: .leading)
                                    .background(theme.surfaceElevated.color, in: RoundedRectangle(cornerRadius: 14))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(Layout.spacing4)
                    }
                }
            }
            .background(theme.background.color)
            .navigationTitle("Download quality")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.regularMaterial)
    }

    private func qualityLabel(_ choice: StreamRendition) -> String {
        choice.quality.isEmpty ? "Auto" : choice.quality
    }

    /// Container and size are what make two 1080p rows distinguishable: the same
    /// label can be an MP4 and an HLS rung, and only the former is downloadable.
    private func detail(_ choice: StreamRendition) -> String {
        var parts = [choice.container.displayName]
        if let size = choice.formattedSize { parts.append(size) }
        return parts.joined(separator: " · ")
    }

    private func resourceMeta(_ resource: ResourceDetector) -> String {
        var parts: [String] = []
        if let quality = resource.quality, !quality.isEmpty { parts.append(quality) }
        if let size = resource.size, !size.isEmpty { parts.append(size) }
        if let season = resource.season, let episode = resource.episode, season > 0, episode > 0 {
            parts.append("S\(season)E\(episode)")
        } else if let season = resource.season, season > 0 {
            parts.append("S\(season)")
        }
        parts.append(resource.provider ?? "third-party")
        return parts.joined(separator: " · ")
    }
}
