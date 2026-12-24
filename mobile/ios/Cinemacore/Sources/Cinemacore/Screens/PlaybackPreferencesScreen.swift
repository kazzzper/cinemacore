import SwiftUI
import CinemacoreCore

/// Dedicated management page with tactile pill pickers for playback quality and subtitles.
struct PlaybackPreferencesScreen: View {
    let app: AppModel

    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            ScrollView {
                VStack(alignment: .leading, spacing: Layout.spacing6) {
                    qualitySection
                    downloadSection
                    regionSection
                    subtitlesSection
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, Layout.spacing5)
            }
        }
        .navigationTitle("Playback & Subtitles")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var qualitySection: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            sectionHeader("DEFAULT VIDEO QUALITY")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 96), spacing: 10)],
                spacing: 10
            ) {
                ForEach(VideoQualityPreference.allCases) { preference in
                    let selected = app.settings.videoQuality == preference
                    pillButton(title: preference.label, selected: selected) {
                        Task { await app.updateSettings { $0.videoQuality = preference } }
                    }
                }
            }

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
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )

            Toggle(
                "Live TV",
                isOn: Binding(
                    get: { app.settings.liveTvEnabled },
                    set: { value in
                        Task { await app.updateSettings { $0.liveTvEnabled = value } }
                    }
                )
            )
            .tint(theme.brand.color)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )

            Toggle(
                "OTT Hub",
                isOn: Binding(
                    get: { app.settings.ottHubEnabled },
                    set: { value in
                        Task { await app.updateSettings { $0.ottHubEnabled = value } }
                    }
                )
            )
            .tint(theme.brand.color)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )

            Toggle(
                "Find downloads (resource detectors)",
                isOn: Binding(
                    get: { app.settings.resourceDetectorsEnabled },
                    set: { value in
                        Task { await app.updateSettings { $0.resourceDetectorsEnabled = value } }
                    }
                )
            )
            .tint(theme.brand.color)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )
            Text("Finds download files from third-party sites. Off by default; files may be slow or unavailable.")
                .font(.caption)
                .foregroundStyle(theme.textSecondary.color)

            Text("The quality a title starts on. A source that does not offer it falls back to the next best rendition.")
                .font(.caption)
                .foregroundStyle(theme.textSecondary.color)
        }
    }

    private var downloadSection: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            sectionHeader("DOWNLOADS")

            Stepper(
                "Simultaneous downloads: \(app.settings.maxConcurrentDownloads)",
                value: Binding(
                    get: { app.settings.maxConcurrentDownloads },
                    set: { value in
                        Task {
                            await app.updateSettings {
                                $0.maxConcurrentDownloads = min(
                                    max(value, DownloadTuning.minConcurrent),
                                    DownloadTuning.maxConcurrent
                                )
                            }
                        }
                    }
                ),
                in: DownloadTuning.minConcurrent...DownloadTuning.maxConcurrent
            )
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )

            Stepper(
                "Connections per file: \(app.settings.connectionsPerFile)",
                value: Binding(
                    get: { app.settings.connectionsPerFile },
                    set: { value in
                        Task {
                            await app.updateSettings {
                                $0.connectionsPerFile = min(
                                    max(value, DownloadTuning.minConnections),
                                    DownloadTuning.maxConnections
                                )
                            }
                        }
                    }
                ),
                in: DownloadTuning.minConnections...DownloadTuning.maxConnections
            )
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )

            Text("Extra transfers stay queued until a slot is free. More connections can speed up large files on a fast link.")
                .font(.caption)
                .foregroundStyle(theme.textSecondary.color)
        }
    }

    private var regionSection: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            sectionHeader("PROVIDER REGION")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 108), spacing: 10)],
                spacing: 10
            ) {
                ForEach(ProviderRegion.all, id: \.code) { region in
                    let selected = app.settings.resolvedProviderRegion.code == region.code
                    pillButton(
                        title: "\(region.code) · \(region.name)",
                        selected: selected
                    ) {
                        Task { await app.setProviderRegion(region.code) }
                    }
                }
            }

            Text("Used for the region header, client info and timezone. Changing it starts a fresh provider session.")
                .font(.caption)
                .foregroundStyle(theme.textSecondary.color)
        }
    }

    private var subtitlesSection: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            sectionHeader("PREFERRED SUBTITLE LANGUAGE")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 108), spacing: 10)],
                spacing: 10
            ) {
                pillButton(
                    title: "Any",
                    selected: (app.settings.preferredLanguage ?? "").isEmpty
                ) {
                    Task { await app.updateSettings { $0.preferredLanguage = nil } }
                }

                ForEach(SubtitleLanguages.all) { language in
                    let selected = app.settings.preferredLanguage == language.code
                    pillButton(title: language.name, selected: selected) {
                        Task { await app.updateSettings { $0.preferredLanguage = language.code } }
                    }
                }
            }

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
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )
            .disabled((app.settings.preferredLanguage ?? "").isEmpty)

            Text("Ranks community subtitles in the language you read. With the lock on, a title with no track in that language starts with subtitles off.")
                .font(.caption)
                .foregroundStyle(theme.textSecondary.color)
        }
    }

    private func pillButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? .white : theme.textPrimary.color)
                .frame(maxWidth: .infinity, minHeight: Layout.minimumTarget)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected ? theme.brand.color : theme.surface.color)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            selected ? theme.brand.color : Color.white.opacity(0.1),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(theme.textSecondary.color)
    }
}
