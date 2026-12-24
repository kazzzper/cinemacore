import Foundation

/// Persistent user state: watchlist, resume positions, and settings.
///
/// Kept behind a protocol so screens are testable without touching the disk,
/// and implemented on `Foundation` only so it runs under `swift test` on Linux.
/// Secrets never live here — the library holds catalog state, nothing more.
public protocol LibraryStoring: Sendable {
    func watchlist() async -> [WatchlistEntry]
    func isInWatchlist(subjectID: String) async -> Bool
    /// Toggling keeps the UI's single "bookmark" affordance honest.
    ///
    /// The result is routinely discarded, and the attribute must sit on the
    /// requirement — on the conformances alone, callers through the protocol
    /// still warn.
    @discardableResult
    func toggleWatchlist(_ subject: Subject) async -> Bool
    func removeFromWatchlist(subjectID: String) async
    func setWatchlistCategory(subjectID: String, category: String?) async
    func moveWatchlist(fromOffsets: IndexSet, toOffset: Int) async
    func clearWatchlist() async

    func history() async -> [ResumePoint]
    func resumePoint(for id: String) async -> ResumePoint?
    /// Records playback progress, ignoring non-resumable positions.
    func record(_ point: ResumePoint) async
    func removeHistory(id: String) async
    func clearHistory() async

    func settings() async -> LibrarySettings
    func updateSettings(_ transform: @Sendable (inout LibrarySettings) -> Void) async
}

/// User-adjustable settings. Mirrors the Android app's `PreferencesManager`
/// surface, minus the reverse-engineering knobs the Lab screen hides.
public struct LibrarySettings: Codable, Hashable, Sendable {
    /// Which catalog source to use. Built-in (native, no gateway) is the
    /// default; the gateway is a deliberate override.
    public var catalogSourceMode: String
    /// Base URL of the Cinemacore gateway, used only in gateway mode.
    public var gatewayURL: String?
    /// Preferred caption language, as a label or an ISO-639-1 code.
    ///
    /// Ranked first by the community lookup, and the language a locked picker
    /// starts on.
    public var preferredLanguage: String?
    /// Whether a fresh playback must start on ``preferredLanguage``, falling
    /// back to no captions rather than to a language the viewer does not read.
    public var lockSubtitleLanguage: Bool
    /// Corrections keyed by title, language and source — see
    /// ``SubtitleTiming/key(subjectID:language:provider:)``.
    public var subtitleTiming: [String: SubtitleTiming]
    /// Rail titles the user hid on Home.
    public var hiddenRails: Set<String>
    /// Order of the user's own categories, mirroring Manage Categories.
    public var categoryOrder: [String]
    /// Playback speed persisted across sessions.
    public var playbackSpeed: Double
    /// Autoplay the next episode when one finishes.
    public var autoPlayNext: Bool
    /// Which rendition a fresh playback should start on.
    public var videoQuality: VideoQualityPreference
    /// How the Watchlist screen orders its saved titles.
    public var watchlistSortKey: WatchlistSortKey
    public var watchlistSortAscending: Bool
    /// How the Downloads screen orders its queue.
    public var downloadSortKey: DownloadSortKey
    public var downloadSortAscending: Bool
    /// How the Downloads screen groups its queue.
    public var downloadGrouping: DownloadGrouping
    /// Whether the old ungrouped default has already been replaced by the show
    /// browser. Existing documents stored `.none` because that was the default,
    /// not because the viewer chose it.
    public var downloadGroupingMigrated: Bool
    /// Items allowed to download at once (1...10, default 3).
    public var maxConcurrentDownloads: Int
    /// Parallel HTTP Range connections per file (1...32, default 10).
    public var connectionsPerFile: Int
    /// Provider identity region (ISO-3166 alpha-2). Header, client info and
    /// timezone all come from this one value.
    public var providerRegion: String
    /// T-070 add-on flag, default on. Off removes the Live TV icon & requests.
    public var liveTvEnabled: Bool
    /// OTT Hub icon visibility on Home top bar, default on.
    public var ottHubEnabled: Bool
    /// Opt-in resource detectors (download files from third-party sites),
    /// default off. Off means no detector request and no downloads UI.
    public var resourceDetectorsEnabled: Bool
    /// User-defined watchlist categories for organizing saved titles.
    public var watchlistCategories: [String]
    /// T-069 Stremio addon URLs installed on the device; Cinemeta is preinstalled.
    public var stremioAddonUrls: [String]
    /// Whether the first-run walkthrough has been seen through (or skipped).
    ///
    /// Stored rather than inferred from an empty library: a viewer can clear
    /// their watchlist without wanting the tour again.
    public var hasCompletedOnboarding: Bool

    public init(
        catalogSourceMode: String = "builtIn",
        gatewayURL: String? = nil,
        preferredLanguage: String? = nil,
        lockSubtitleLanguage: Bool = false,
        subtitleTiming: [String: SubtitleTiming] = [:],
        hiddenRails: Set<String> = [],
        categoryOrder: [String] = [],
        playbackSpeed: Double = 1.0,
        autoPlayNext: Bool = true,
        videoQuality: VideoQualityPreference = .auto,
        watchlistSortKey: WatchlistSortKey = .dateAdded,
        watchlistSortAscending: Bool = false,
        downloadSortKey: DownloadSortKey = .dateAdded,
        downloadSortAscending: Bool = false,
        downloadGrouping: DownloadGrouping = .none,
        downloadGroupingMigrated: Bool = false,
        maxConcurrentDownloads: Int = DownloadTuning.defaultConcurrent,
        connectionsPerFile: Int = DownloadTuning.defaultConnections,
        providerRegion: String = ProviderRegion.defaultCode,
        liveTvEnabled: Bool = true,
        ottHubEnabled: Bool = true,
        resourceDetectorsEnabled: Bool = false,
        watchlistCategories: [String] = ["Favorites", "Watch Tonight", "Weekend"],
        stremioAddonUrls: [String] = StremioProtocol.defaultAddons,
        hasCompletedOnboarding: Bool = false
    ) {
        self.catalogSourceMode = catalogSourceMode
        self.gatewayURL = gatewayURL
        self.preferredLanguage = preferredLanguage
        self.lockSubtitleLanguage = lockSubtitleLanguage
        self.subtitleTiming = subtitleTiming
        self.hiddenRails = hiddenRails
        self.categoryOrder = categoryOrder
        self.playbackSpeed = playbackSpeed
        self.autoPlayNext = autoPlayNext
        self.videoQuality = videoQuality
        self.watchlistSortKey = watchlistSortKey
        self.watchlistSortAscending = watchlistSortAscending
        self.downloadSortKey = downloadSortKey
        self.downloadSortAscending = downloadSortAscending
        self.downloadGrouping = downloadGrouping
        self.downloadGroupingMigrated = downloadGroupingMigrated
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.connectionsPerFile = connectionsPerFile
        self.providerRegion = ProviderRegion.code(providerRegion)
        self.liveTvEnabled = liveTvEnabled
        self.ottHubEnabled = ottHubEnabled
        self.resourceDetectorsEnabled = resourceDetectorsEnabled
        self.watchlistCategories = watchlistCategories
        self.stremioAddonUrls = stremioAddonUrls
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    /// Always a validated code, even when an edited file stored junk.
    public var resolvedProviderRegion: ProviderRegion {
        ProviderRegion.resolve(providerRegion) ?? ProviderRegion.resolve(ProviderRegion.defaultCode)!
    }

    private enum CodingKeys: String, CodingKey {
        case catalogSourceMode, gatewayURL, preferredLanguage, lockSubtitleLanguage, subtitleTiming
        case hiddenRails, categoryOrder, playbackSpeed, autoPlayNext
        case videoQuality
        case watchlistSortKey, watchlistSortAscending
        case downloadSortKey, downloadSortAscending, downloadGrouping, downloadGroupingMigrated
        case maxConcurrentDownloads, connectionsPerFile, providerRegion, liveTvEnabled, ottHubEnabled, resourceDetectorsEnabled, watchlistCategories, stremioAddonUrls
        case hasCompletedOnboarding
    }

    /// Tolerant decoding: a document written by an older build is missing the
    /// keys added since, and one missing key must not discard the user's library.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        catalogSourceMode = try container.decodeIfPresent(String.self, forKey: .catalogSourceMode)
            ?? "builtIn"
        gatewayURL = try container.decodeIfPresent(String.self, forKey: .gatewayURL)
        preferredLanguage = try container.decodeIfPresent(String.self, forKey: .preferredLanguage)
        lockSubtitleLanguage = try container.decodeIfPresent(Bool.self, forKey: .lockSubtitleLanguage)
            ?? false
        subtitleTiming = try container.decodeIfPresent(
            [String: SubtitleTiming].self,
            forKey: .subtitleTiming
        ) ?? [:]
        hiddenRails = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenRails) ?? []
        categoryOrder = try container.decodeIfPresent([String].self, forKey: .categoryOrder) ?? []
        playbackSpeed = try container.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1.0
        autoPlayNext = try container.decodeIfPresent(Bool.self, forKey: .autoPlayNext) ?? true
        videoQuality = try container.decodeIfPresent(VideoQualityPreference.self, forKey: .videoQuality)
            ?? .auto
        // Decoded from a raw string so a value written by a newer build falls
        // back to the default instead of discarding the whole settings blob.
        let rawWatchlistSort = (try? container.decodeIfPresent(String.self, forKey: .watchlistSortKey)) ?? nil
        watchlistSortKey = rawWatchlistSort.flatMap(WatchlistSortKey.init(rawValue:)) ?? .dateAdded
        watchlistSortAscending = try container.decodeIfPresent(
            Bool.self,
            forKey: .watchlistSortAscending
        ) ?? false
        downloadSortKey = try container.decodeIfPresent(DownloadSortKey.self, forKey: .downloadSortKey)
            ?? .dateAdded
        downloadSortAscending = try container.decodeIfPresent(Bool.self, forKey: .downloadSortAscending)
            ?? false
        downloadGrouping = try container.decodeIfPresent(DownloadGrouping.self, forKey: .downloadGrouping)
            ?? .none
        downloadGroupingMigrated = try container.decodeIfPresent(
            Bool.self,
            forKey: .downloadGroupingMigrated
        ) ?? false
        maxConcurrentDownloads = min(
            max(
                try container.decodeIfPresent(Int.self, forKey: .maxConcurrentDownloads)
                    ?? DownloadTuning.defaultConcurrent,
                DownloadTuning.minConcurrent
            ),
            DownloadTuning.maxConcurrent
        )
        connectionsPerFile = min(
            max(
                try container.decodeIfPresent(Int.self, forKey: .connectionsPerFile)
                    ?? DownloadTuning.defaultConnections,
                DownloadTuning.minConnections
            ),
            DownloadTuning.maxConnections
        )
        providerRegion = ProviderRegion.code(
            try container.decodeIfPresent(String.self, forKey: .providerRegion) ?? ""
        )
        liveTvEnabled = try container.decodeIfPresent(Bool.self, forKey: .liveTvEnabled) ?? true
        ottHubEnabled = try container.decodeIfPresent(Bool.self, forKey: .ottHubEnabled) ?? true
        resourceDetectorsEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .resourceDetectorsEnabled
        ) ?? false
        watchlistCategories = try container.decodeIfPresent([String].self, forKey: .watchlistCategories)
            ?? ["Favorites", "Watch Tonight", "Weekend"]
        stremioAddonUrls = try container.decodeIfPresent([String].self, forKey: .stremioAddonUrls)
            ?? StremioProtocol.defaultAddons
        hasCompletedOnboarding = try container.decodeIfPresent(
            Bool.self,
            forKey: .hasCompletedOnboarding
        ) ?? false
    }

    /// The gateway used when gateway mode is chosen without a URL.
    public static let defaultGatewayURL = "http://127.0.0.1:8080"

    /// The effective source mode, tolerating a value from an older document.
    public var sourceMode: CatalogResolver.SourceMode {
        CatalogResolver.SourceMode(rawValue: catalogSourceMode) ?? .builtIn
    }
}

/// The on-disk document. One file keeps the write path atomic and the whole
/// state trivially inspectable.
private struct LibraryDocument: Codable, Sendable {
    var watchlist: [WatchlistEntry] = []
    var history: [ResumePoint] = []
    var settings = LibrarySettings()

    private enum CodingKeys: String, CodingKey { case watchlist, history, settings }

    /// Declaring `init(from:)` suppresses the synthesized memberwise initializer,
    /// so the empty document is spelled out explicitly.
    init() {}

    /// See ``LibrarySettings/init(from:)``: a missing key must not destroy data.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        watchlist = try container.decodeIfPresent([WatchlistEntry].self, forKey: .watchlist) ?? []
        history = try container.decodeIfPresent([ResumePoint].self, forKey: .history) ?? []
        settings = try container.decodeIfPresent(LibrarySettings.self, forKey: .settings) ?? LibrarySettings()
    }
}

/// JSON-file backed ``LibraryStoring``.
///
/// An actor because every screen can mutate it; writes are coalesced behind a
/// single serialized context rather than scattered across call sites.
public actor FileLibraryStore: LibraryStoring {
    private let fileURL: URL
    private let fileManager: FileManager
    private var document: LibraryDocument
    private var isLoaded = false

    /// History is capped so a long-lived install cannot grow without bound.
    private let historyLimit = 300

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
        self.document = LibraryDocument()
    }

    public init(directory: URL, fileManager: FileManager = .default) {
        self.init(
            fileURL: directory.appendingPathComponent("library.json"),
            fileManager: fileManager
        )
    }

    // MARK: - Watchlist

    public func watchlist() -> [WatchlistEntry] {
        load()
        return WatchlistSorting.sorted(
            document.watchlist,
            key: document.settings.watchlistSortKey,
            ascending: document.settings.watchlistSortAscending
        )
    }

    public func isInWatchlist(subjectID: String) -> Bool {
        load()
        return document.watchlist.contains { $0.subject.id == subjectID }
    }

    @discardableResult
    public func toggleWatchlist(_ subject: Subject) -> Bool {
        load()
        if let index = document.watchlist.firstIndex(where: { $0.subject.id == subject.id }) {
            document.watchlist.remove(at: index)
            persist()
            return false
        }
        document.watchlist.append(WatchlistEntry(subject: subject))
        persist()
        return true
    }

    public func removeFromWatchlist(subjectID: String) {
        load()
        document.watchlist.removeAll { $0.subject.id == subjectID }
        persist()
    }

    public func setWatchlistCategory(subjectID: String, category: String?) {
        load()
        guard let idx = document.watchlist.firstIndex(where: { $0.subject.id == subjectID }) else { return }
        let trimmed = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        document.watchlist[idx].category = (trimmed?.isEmpty ?? true) ? nil : trimmed
        persist()
    }

    public func moveWatchlist(fromOffsets: IndexSet, toOffset: Int) {
        load()
        var ordered = WatchlistSorting.sorted(
            document.watchlist,
            key: .custom,
            ascending: true
        )
        let moving = fromOffsets.sorted().map { ordered[$0] }
        for index in fromOffsets.sorted(by: >) {
            ordered.remove(at: index)
        }
        let target = min(max(toOffset - fromOffsets.filter { $0 < toOffset }.count, 0), ordered.count)
        ordered.insert(contentsOf: moving, at: target)
        for index in ordered.indices {
            ordered[index].orderIndex = index
        }
        document.watchlist = ordered
        document.settings.watchlistSortKey = .custom
        persist()
    }

    public func clearWatchlist() {
        load()
        document.watchlist.removeAll()
        persist()
    }

    // MARK: - History

    public func history() -> [ResumePoint] {
        load()
        return document.history.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func resumePoint(for id: String) -> ResumePoint? {
        load()
        return document.history.first { $0.id == id }
    }

    public func record(_ point: ResumePoint) {
        load()
        guard point.isResumable else {
            // A finished title should stop offering to resume, so drop the row
            // rather than persisting a 99%-complete position.
            document.history.removeAll { $0.id == point.id }
            persist()
            return
        }
        if let index = document.history.firstIndex(where: { $0.id == point.id }) {
            document.history[index] = point
        } else {
            document.history.append(point)
        }
        if document.history.count > historyLimit {
            document.history.sort { $0.updatedAt > $1.updatedAt }
            document.history.removeLast(document.history.count - historyLimit)
        }
        persist()
    }

    public func removeHistory(id: String) {
        load()
        document.history.removeAll { $0.id == id }
        persist()
    }

    public func clearHistory() {
        load()
        document.history.removeAll()
        persist()
    }

    // MARK: - Settings

    public func settings() -> LibrarySettings {
        load()
        return document.settings
    }

    public func updateSettings(_ transform: @Sendable (inout LibrarySettings) -> Void) {
        load()
        transform(&document.settings)
        persist()
    }

    // MARK: - Persistence

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: fileURL) else { return }
        // A corrupt or older document must not take the app down; start clean.
        guard let decoded = try? JSONDecoder.library.decode(LibraryDocument.self, from: data) else {
            return
        }
        document = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder.library.encode(document) else { return }
        try? fileManager.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// Non-persistent store for tests and SwiftUI previews.
public actor InMemoryLibraryStore: LibraryStoring {
    private var document = LibraryDocument()

    public init(settings: LibrarySettings = LibrarySettings()) {
        document.settings = settings
    }

    public func watchlist() -> [WatchlistEntry] {
        WatchlistSorting.sorted(
            document.watchlist,
            key: document.settings.watchlistSortKey,
            ascending: document.settings.watchlistSortAscending
        )
    }

    public func isInWatchlist(subjectID: String) -> Bool {
        document.watchlist.contains { $0.subject.id == subjectID }
    }

    @discardableResult
    public func toggleWatchlist(_ subject: Subject) -> Bool {
        if let index = document.watchlist.firstIndex(where: { $0.subject.id == subject.id }) {
            document.watchlist.remove(at: index)
            return false
        }
        document.watchlist.append(WatchlistEntry(subject: subject))
        return true
    }

    public func removeFromWatchlist(subjectID: String) {
        document.watchlist.removeAll { $0.subject.id == subjectID }
    }

    public func setWatchlistCategory(subjectID: String, category: String?) {
        guard let idx = document.watchlist.firstIndex(where: { $0.subject.id == subjectID }) else { return }
        let trimmed = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        document.watchlist[idx].category = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    public func moveWatchlist(fromOffsets: IndexSet, toOffset: Int) {
        var ordered = WatchlistSorting.sorted(document.watchlist, key: .custom, ascending: true)
        let moving = fromOffsets.sorted().map { ordered[$0] }
        for index in fromOffsets.sorted(by: >) {
            ordered.remove(at: index)
        }
        let target = min(max(toOffset - fromOffsets.filter { $0 < toOffset }.count, 0), ordered.count)
        ordered.insert(contentsOf: moving, at: target)
        for index in ordered.indices {
            ordered[index].orderIndex = index
        }
        document.watchlist = ordered
        document.settings.watchlistSortKey = .custom
    }

    public func clearWatchlist() { document.watchlist.removeAll() }

    public func history() -> [ResumePoint] {
        document.history.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func resumePoint(for id: String) -> ResumePoint? {
        document.history.first { $0.id == id }
    }

    public func record(_ point: ResumePoint) {
        guard point.isResumable else {
            document.history.removeAll { $0.id == point.id }
            return
        }
        if let index = document.history.firstIndex(where: { $0.id == point.id }) {
            document.history[index] = point
        } else {
            document.history.append(point)
        }
    }

    public func removeHistory(id: String) { document.history.removeAll { $0.id == id } }
    public func clearHistory() { document.history.removeAll() }

    public func settings() -> LibrarySettings { document.settings }

    public func updateSettings(_ transform: @Sendable (inout LibrarySettings) -> Void) {
        transform(&document.settings)
    }
}

extension JSONEncoder {
    static let library: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}

extension JSONDecoder {
    static let library: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
