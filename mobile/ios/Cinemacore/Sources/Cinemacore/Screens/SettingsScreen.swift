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

    private var sourceBinding: Binding<CatalogResolver.SourceMode> {
        Binding(
            get: { app.settings.sourceMode },
            set: { mode in Task { await app.setSourceMode(mode) } }
        )
    }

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
                    Picker("Catalog source", selection: sourceBinding) {
                        Text("Built-in (direct)").tag(CatalogResolver.SourceMode.builtIn)
                        Text("StreamHype (web)").tag(CatalogResolver.SourceMode.streamHype)
                        Text("Gateway server").tag(CatalogResolver.SourceMode.gateway)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()

                    LabeledContent("Status") {
                        HStack(spacing: 6) {
                            if app.isSwitchingSource {
                                ProgressView().controlSize(.mini)
                            } else {
                                Circle()
                                    .fill(app.isLive ? Color.green : theme.accent.color)
                                    .frame(width: 8, height: 8)
                            }
                            Text(app.isSwitchingSource ? "Switching source…" : app.sourceNote)
                                .foregroundStyle(theme.textSecondary.color)
                        }
                    }
                    .accessibilityLabel("Data source status")
                    .accessibilityValue(app.isSwitchingSource ? "Switching source" : app.sourceNote)

                    if let failure = app.sourceSwitchError {
                        VStack(alignment: .leading, spacing: Layout.spacing2) {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(Typography.metadata)
                                .foregroundStyle(theme.accent.color)
                            Text("The previous source is still in use.")
                                .font(Typography.metadata)
                                .foregroundStyle(theme.textSecondary.color)
                            Button {
                                Task { await app.retrySourceSwitch() }
                            } label: {
                                Label("Try again", systemImage: "arrow.clockwise")
                                    .font(Typography.button)
                            }
                            .buttonStyle(.borderless)
                            .frame(minHeight: Layout.minimumTarget)
                        }
                    }
                } header: {
                    Text("Data source")
                } footer: {
                    Text(sourceFooter)
                }

                if app.settings.sourceMode == .gateway {
                    Section {
                        TextField("http://192.168.1.20:8080", text: $gatewayDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        Button("Apply and reconnect") {
                            Task {
                                await app.setGatewayURL(
                                    gatewayDraft.isEmpty ? nil : gatewayDraft
                                )
                            }
                        }
                        .disabled(gatewayDraft == (app.settings.gatewayURL ?? ""))
                    } header: {
                        Text("Gateway")
                    } footer: {
                        Text("Use your machine's LAN address; 127.0.0.1 on the phone is the phone itself.")
                    }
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

                Section {
                    Toggle(
                        "Autoplay next episode",
                        isOn: Binding(
                            get: { app.settings.autoPlayNext },
                            set: { value in
                                Task { await app.updateSettings { $0.autoPlayNext = value } }
                            }
                        )
                    )
                    .tint(theme.brand.color)

                    Picker(
                        "Video quality",
                        selection: Binding(
                            get: { app.settings.videoQuality },
                            set: { value in
                                Task { await app.updateSettings { $0.videoQuality = value } }
                            }
                        )
                    ) {
                        ForEach(VideoQualityPreference.allCases) { preference in
                            Text(preference.label).tag(preference)
                        }
                    }
                    .tint(theme.brand.color)
                } header: {
                    Text("Playback")
                } footer: {
                    Text("The quality a title starts on. A source that does not offer it falls back to the next best rendition. Takes effect on the next playback.")
                }

                Section {
                    Picker(
                        "Language",
                        selection: Binding(
                            get: { app.settings.preferredLanguage ?? "" },
                            set: { value in
                                Task {
                                    await app.updateSettings {
                                        $0.preferredLanguage = value.isEmpty ? nil : value
                                    }
                                }
                            }
                        )
                    ) {
                        Text("Any").tag("")
                        ForEach(SubtitleLanguages.all) { language in
                            Text(language.name).tag(language.code)
                        }
                    }
                    .tint(theme.brand.color)

                    Toggle(
                        "Always start on this language",
                        isOn: Binding(
                            get: { app.settings.lockSubtitleLanguage },
                            set: { value in
                                Task { await app.updateSettings { $0.lockSubtitleLanguage = value } }
                            }
                        )
                    )
                    .tint(theme.brand.color)
                    .disabled((app.settings.preferredLanguage ?? "").isEmpty)
                } header: {
                    Text("Subtitles")
                } footer: {
                    Text("Ranks community subtitles in the language you read. With the lock on, a title with no track in that language starts with subtitles off instead of another language.")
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
