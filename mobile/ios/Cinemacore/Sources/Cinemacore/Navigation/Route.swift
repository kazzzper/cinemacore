import SwiftUI
import CinemacoreCore

/// What the user asked to play.
///
/// Carried as a value so the player is a pure function of its input rather than
/// reaching back into a shared view model.
struct PlaybackRequest: Hashable, Identifiable {
    let subject: Subject
    let season: Int?
    let episode: Episode?
    let resourceId: String?
    /// Plain HLS/direct URL from an add-on (Live TV, Stremio). No provider
    /// headers are attached when this is set.
    let directURL: String?

    init(
        subject: Subject,
        season: Int? = nil,
        episode: Episode? = nil,
        resourceId: String? = nil,
        directURL: String? = nil
    ) {
        self.subject = subject
        self.season = season
        self.episode = episode
        self.resourceId = resourceId
        self.directURL = directURL
    }

    /// A movie is "season 0, episode 0" in the provider's vocabulary.
    var isMovie: Bool { episode == nil }

    var id: String {
        var value = subject.id
        if let season { value += "-s\(season)" }
        if let episode { value += "e\(episode.number)" }
        if let resourceId { value += "-r\(resourceId)" }
        return value
    }

    /// The identifier history is keyed by.
    ///
    /// Delegates to the store's own key builder so this spelling cannot drift
    /// away from ``ResumePoint/id`` and silently break resume.
    var historyID: String {
        ResumePoint.makeID(subjectID: subject.id, season: season, episode: episode?.number)
    }

    var title: String {
        guard let episode else { return subject.title }
        return "\(subject.title) · \(episode.displayTitle)"
    }
}

extension PlaybackRequest {
    /// The request a stored resume row needs, so Home and History cannot build
    /// the episode from the same point two different ways.
    init(resume point: ResumePoint) {
        let episode = point.season.flatMap { season in
            point.episode.map { number in
                Episode(subjectID: point.subjectID, season: season, number: number)
            }
        }
        self.init(
            subject: Subject(
                id: point.subjectID,
                title: point.title,
                poster: point.poster,
                kind: point.episode == nil ? "movie" : "series"
            ),
            season: point.season,
            episode: episode
        )
    }

    /// Rebuilds the minimal request a stored row needs (history, downloads).
    ///
    /// The player re-resolves the full title from the provider, so only the
    /// identifying fields have to survive the round trip through the library.
    init(subjectID: String, title: String, poster: String?, season: Int?, episode: Int?) {
        let subject = Subject(
            id: subjectID,
            title: title,
            poster: poster,
            kind: episode == nil ? "movie" : "series"
        )
        let episodeValue = season.flatMap { season in
            episode.map { Episode(subjectID: subjectID, season: season, number: $0) }
        }
        self.init(subject: subject, season: season, episode: episodeValue)
    }
}

/// Every push destination in the app.
enum Route: Hashable {
    case detail(Subject)
    /// The same page, opened at a season.
    ///
    /// This is the way back from a downloaded episode to the rest of its
    /// season: the download row already knows the subject and the season it
    /// came from, so the catalogue opens where the viewer left it.
    case catalog(Subject, season: Int?)
    case player(PlaybackRequest)
    case history
    /// The source's ranked list, with its category chips.
    case rankings
    case manageCategories
    case docs
    case lab
    case featureTracking
    case serverHub
    case playbackPreferences
    /// T-067: one cast member and the catalogue titles that credit them.
    case person(String)
    /// T-069: device-side Stremio addon browser.
    case stremio
    /// T-068: one row per streaming service.
    case ottHub
    case liveTV
}

/// Maps a ``Route`` to its screen.
///
/// One place, so a new destination cannot be reachable from one tab and missing
/// from another.
struct RouteDestination: View {
    let route: Route
    let app: AppModel

    var body: some View {
        switch route {
        case .detail(let subject):
            DetailScreen(subject: subject, app: app)
        case .catalog(let subject, let season):
            DetailScreen(subject: subject, app: app, season: season)
        case .player(let request):
            PlayerScreen(request: request, app: app)
        case .history:
            HistoryScreen(app: app)
        case .rankings:
            RankingScreen(app: app)
        case .manageCategories:
            ManageCategoriesScreen(app: app)
        case .docs:
            DocsScreen()
        case .lab:
            LabScreen(app: app)
        case .featureTracking:
            FeatureTrackingScreen(app: app)
        case .serverHub:
            ServerHubScreen(app: app)
        case .playbackPreferences:
            PlaybackPreferencesScreen(app: app)
        case .person(let name):
            PersonScreen(app: app, name: name)
        case .stremio:
            StremioScreen(app: app)
        case .ottHub:
            OttHubScreen(app: app)
        case .liveTV:
            LiveTVScreen(app: app)
        }
    }
}

extension View {
    /// Installs the shared destination table on a navigation stack.
    func appRoutes(_ app: AppModel) -> some View {
        navigationDestination(for: Route.self) { route in
            RouteDestination(route: route, app: app)
        }
    }
}
