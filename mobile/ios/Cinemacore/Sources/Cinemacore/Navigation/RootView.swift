import SwiftUI
import CinemacoreCore

/// The tab shell. Five tabs, matching the Android build's navigation bar.
struct RootView: View {
    @Bindable var app: AppModel

    @State private var selection: TabID = .home
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var watchlistPath = NavigationPath()
    @State private var downloadsPath = NavigationPath()
    @State private var settingsPath = NavigationPath()
    @State private var livePath = NavigationPath()

    enum TabID: Hashable {
        case home, search, watchlist, downloads, settings, live
    }

    var body: some View {
        tabsView
            .tint(Theme.app.brand.color)
            // A feature turned off while its tab is open must hand the view
            // back, or the app would keep showing a screen it no longer offers.
            .onChange(of: app.enabledFeatures) { _, _ in
                if !isVisible(selection) { selection = .home }
            }
            .overlay { fullScreenGate }
            // The dismissible gates are real presentations, so their detents and
            // presentation background take effect; an overlay ignores both.
            .sheet(item: sheetGate) { gate in
                sheetContent(gate)
            }
            // A locked title's "Change region" action lands on the region
            // picker instead of dead-ending on a retry that cannot pass.
            .onReceive(NotificationCenter.default.publisher(for: .openRegionSettings)) { _ in
                selection = .settings
                settingsPath = NavigationPath()
                settingsPath.append(Route.playbackPreferences)
            }
    }

    @ViewBuilder
    private var tabsView: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $selection) {
                Tab("Home", systemImage: "house.fill", value: TabID.home) { homeStack }
                if app.isEnabled(.search) {
                    Tab("Search", systemImage: "magnifyingglass", value: TabID.search) { searchStack }
                }
                if app.isEnabled(.watchlist) {
                    Tab("Watchlist", systemImage: "bookmark.fill", value: TabID.watchlist) {
                        watchlistStack
                    }
                }
                if app.isEnabled(.downloads) {
                    Tab("Downloads", systemImage: "arrow.down.circle.fill", value: TabID.downloads) {
                        downloadsStack
                    }
                }
                if app.settings.liveTvEnabled {
                    Tab("Live", systemImage: "tv.fill", value: TabID.live) { liveStack }
                }
                Tab("Settings", systemImage: "gearshape.fill", value: TabID.settings) { settingsStack }
            }
        } else {
            TabView(selection: $selection) {
                homeStack.tabItem { Label("Home", systemImage: "house.fill") }.tag(TabID.home)
                if app.isEnabled(.search) {
                    searchStack.tabItem { Label("Search", systemImage: "magnifyingglass") }
                        .tag(TabID.search)
                }
                if app.isEnabled(.watchlist) {
                    watchlistStack.tabItem { Label("Watchlist", systemImage: "bookmark.fill") }
                        .tag(TabID.watchlist)
                }
                if app.isEnabled(.downloads) {
                    downloadsStack.tabItem {
                        Label("Downloads", systemImage: "arrow.down.circle.fill")
                    }
                    .tag(TabID.downloads)
                }
                if app.settings.liveTvEnabled {
                    liveStack.tabItem { Label("Live", systemImage: "tv.fill") }
                        .tag(TabID.live)
                }
                settingsStack.tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(TabID.settings)
            }
        }
    }

    /// Home and Settings are the shell itself; the others are features a viewer
    /// can switch off on this device.
    private func isVisible(_ tab: TabID) -> Bool {
        switch tab {
        case .home, .settings: true
        case .live: app.settings.liveTvEnabled
        case .search: app.isEnabled(.search)
        case .watchlist: app.isEnabled(.watchlist)
        case .downloads: app.isEnabled(.downloads)
        }
    }

    private var homeStack: some View {
        NavigationStack(path: $homePath) { HomeScreen(app: app).appRoutes(app) }
    }
    private var searchStack: some View {
        NavigationStack(path: $searchPath) { SearchScreen(app: app).appRoutes(app) }
    }
    private var watchlistStack: some View {
        NavigationStack(path: $watchlistPath) { WatchlistScreen(app: app).appRoutes(app) }
    }
    private var downloadsStack: some View {
        NavigationStack(path: $downloadsPath) { DownloadsScreen(app: app).appRoutes(app) }
    }
    private var liveStack: some View {
        NavigationStack(path: $livePath) { LiveTVScreen(app: app).appRoutes(app) }
    }
    private var settingsStack: some View {
        NavigationStack(path: $settingsPath) { SettingsScreen(app: app).appRoutes(app) }
    }

    /// `LockoutScreen` and `ForceUpdateScreen` are takeovers, so they stay in
    /// the overlay; only the dismissible gates are presented.
    @ViewBuilder
    private var fullScreenGate: some View {
        if let gate = app.previewGate, !gate.isModalSheet {
            switch gate {
            case .lockout:
                LockoutScreen { app.previewGate = nil }
            case .forceUpdate:
                ForceUpdateScreen { app.previewGate = nil }
            case .appUpdate, .joinCommunity:
                EmptyView()
            }
        }
    }

    private var sheetGate: Binding<GatePreview?> {
        Binding(
            get: { app.previewGate.flatMap { $0.isModalSheet ? $0 : nil } },
            set: { app.previewGate = $0 }
        )
    }

    @ViewBuilder
    private func sheetContent(_ gate: GatePreview) -> some View {
        switch gate {
        case .appUpdate:
            AppUpdateDialog { app.previewGate = nil }
        case .joinCommunity:
            JoinCommunitySheet { app.previewGate = nil }
        case .lockout, .forceUpdate:
            EmptyView()
        }
    }
}
