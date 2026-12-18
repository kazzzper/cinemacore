import SwiftUI
import UIKit
import CinemacoreCore

/// Settings, including the data-source switch.
struct SettingsScreen: View {
    let app: AppModel

    @State private var gatewayDraft = ""
    @State private var copiedVersion = false
    @Environment(\.theme) private var theme
    private let version = AppVersion()

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            List {
                Section {
                    HStack(spacing: Layout.spacing3) {
                        CinemacoreMark(size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cinemacore")
                                .font(Typography.sectionTitle)
                                .foregroundStyle(theme.textPrimary.color)
                            Text("Cinema, curated.")
                                .font(Typography.metadata)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    NavigationLink(value: Route.serverHub) {
                        LabeledContent {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(app.isAvailable ? theme.accent.color : theme.brand.color)
                                    .frame(width: 8, height: 8)
                                Text(app.isAvailable ? "Live" : "Offline")
                                    .font(Typography.metadata)
                                    .foregroundStyle(theme.textSecondary.color)
                            }
                        } label: {
                            Label("Source & Server Hub", systemImage: "server.rack")
                        }
                    }
                    NavigationLink(value: Route.playbackPreferences) {
                        Label("Playback & Subtitles", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink(value: Route.stremio) {
                        Label("Stremio add-ons", systemImage: "puzzlepiece.extension")
                    }
                    NavigationLink(value: Route.ottHub) {
                        Label("OTT Hub", systemImage: "tv.inset.filled")
                    }
                    NavigationLink(value: Route.liveTV) {
                        Label("Live TV", systemImage: "tv")
                    }
                } header: {
                    Text("Manage")
                }

                Section {
                    if app.isEnabled(.history) {
                        NavigationLink(value: Route.history) {
                            Label("History", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    if app.isEnabled(.categories) {
                        NavigationLink(value: Route.manageCategories) {
                            Label("Manage Categories", systemImage: "square.grid.2x2")
                        }
                    }

                    Button {
                        Task { await app.clearWatchHistory() }
                    } label: {
                        Label("Clear watch history", systemImage: "clock.badge.xmark")
                    }

                    // Search remembers its last few terms per device; clearing
                    // them here is the only place that state is reachable.
                    Button {
                        UserDefaults.standard.set("", forKey: "search.recent")
                    } label: {
                        Label("Clear recent searches", systemImage: "magnifyingglass")
                    }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Clearing history removes every Continue watching position on this device.")
                }

                Section("About") {
                    NavigationLink(value: Route.docs) {
                        Label("Docs", systemImage: "book")
                    }
                    NavigationLink(value: Route.lab) {
                        Label("Lab", systemImage: "wrench.and.screwdriver")
                    }
                    Button {
                        UIPasteboard.general.string = version.display
                        // A plain confirmation, no motion: the row used to stay
                        // on "Copied" for the life of the screen, hiding the
                        // version it exists to show.
                        copiedVersion = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedVersion = false
                        }
                    } label: {
                        LabeledContent {
                            HStack(spacing: Layout.spacing2) {
                                Text(version.display)
                                    .monospacedDigit()
                                    .foregroundStyle(theme.textSecondary.color)
                                if copiedVersion {
                                    Label("Copied", systemImage: "checkmark")
                                        .font(Typography.badge)
                                        .foregroundStyle(theme.brand.color)
                                } else {
                                    Image(systemName: "doc.on.doc")
                                        .font(Typography.badge)
                                        .foregroundStyle(theme.textSecondary.color)
                                }
                            }
                        } label: {
                            Text("Version")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copiedVersion ? "Version copied" : "Copy version")
                }

                Section("Diagnostics") {
                    NavigationLink(value: Route.featureTracking) {
                        Label("Feature tracking", systemImage: "chart.bar.doc.horizontal")
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task { gatewayDraft = app.settings.gatewayURL ?? "" }
    }

    private var sourceFooter: String {
        switch app.settings.sourceMode {
        case .gateway:
            "The gateway is your own Cinemacore server (go run ./cmd/cinemacore)."
        case .streamHype:
            "Catalog from TMDB; playback opens the StreamHype web player in-app. Downloads and offline play are not offered on this source. StreamHype's published TMDB key is used by default; set TMDBAPIKey in Info.plist or TMDB_API_KEY in the environment to use your own."
        case .builtIn:
            "Built-in talks to the catalog directly — no server required."
        }
    }
}
