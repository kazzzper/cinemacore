import SwiftUI
import CinemacoreCore

/// T-070 Live TV add-on browser.
///
/// The tab only exists while the local flag is on, and this screen also guards
/// its fetch, so flag-off makes zero add-on requests. A channel entry already
/// carries its streams, so a tap plays the first HLS URL with no extra call and
/// no MovieBox headers.
struct LiveTVScreen: View {
    let app: AppModel

    @State private var countries: [LiveCountry] = []
    @State private var loadingCountries = true
    @State private var countriesFailed = false
    @State private var selectedCountry: LiveCountry?
    @State private var channels: [LiveChannel] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var loadingChannels = false
    @State private var channelsLoaded = false
    @State private var channelsFailed = false
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            CinemaAtmosphere()
            if !app.settings.liveTvEnabled {
                EditorialEmptyPanel(
                    title: "Live TV is turned off",
                    message: "Enable Live TV to browse live channels by country.",
                    systemImage: "tv"
                ) {
                    Button("Enable Live TV") {
                        Task {
                            await app.updateSettings { $0.liveTvEnabled = true }
                            await loadCountries()
                        }
                    }
                    .glassButton(prominent: true)
                }
            } else if let country = selectedCountry {
                channelList(country)
            } else {
                countryList
            }
        }
        .navigationTitle("Live TV")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.repositoryGeneration) {
            guard app.settings.liveTvEnabled else { return }
            await loadCountries()
        }
    }

    private var countryList: some View {
        Group {
            if loadingCountries {
                ProgressView()
            } else if countriesFailed {
                VStack(spacing: Layout.spacing3) {
                    Text("Live TV could not be reached.")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                    Button("Try again") { Task { await loadCountries() } }
                        .font(Typography.button)
                }
            } else if countries.isEmpty {
                EditorialEmptyPanel(
                    title: "No Live TV channels available",
                    message: "Live TV requires the Built-in Direct or Gateway source.",
                    systemImage: "tv.slash"
                ) {
                    NavigationLink(value: Route.serverHub) {
                        Text("Source & Server Hub")
                    }
                    .glassButton(prominent: true)
                }
            } else {
                List(countries) { country in
                    Button {
                        selectedCountry = country
                        channels = []
                        channelsLoaded = false
                        page = 1
                        hasMore = false
                        Task { await loadChannels(country, page: 1, append: false) }
                    } label: {
                        HStack(spacing: Layout.spacing2) {
                            if let flag = country.flag, !flag.isEmpty {
                                Text(flag)
                            }
                            Text("\(country.name) · \(country.code)")
                                .foregroundStyle(theme.textPrimary.color)
                        }
                    }
                    .listRowBackground(theme.surface.color)
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func channelList(_ country: LiveCountry) -> some View {
        Group {
            if loadingChannels && channels.isEmpty {
                ProgressView()
            } else if channelsFailed && channels.isEmpty {
                VStack(spacing: Layout.spacing3) {
                    Text("Channels could not be loaded.")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                    Button("Try again") {
                        Task { await loadChannels(country, page: 1, append: false) }
                    }
                    .font(Typography.button)
                }
            } else if channelsLoaded && channels.isEmpty && !hasMore {
                // GB-style empty answer is a designed state, not an error or toast.
                Text("Not available in this region")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            } else {
                List {
                    Section {
                        ForEach(channels) { channel in
                            if let url = channel.hlsURL {
                                NavigationLink(value: Route.player(PlaybackRequest(
                                    subject: Subject(
                                        id: "live:\(channel.id)",
                                        title: channel.title,
                                        poster: channel.logo,
                                        kind: "movie"
                                    ),
                                    directURL: url.absoluteString
                                ))) {
                                    Text(channel.title)
                                        .foregroundStyle(theme.textPrimary.color)
                                }
                                .onAppear {
                                    if hasMore, !loadingChannels, channel.id == channels.last?.id {
                                        Task { await loadChannels(country, page: page + 1, append: true) }
                                    }
                                }
                            } else {
                                Text(channel.title)
                                    .foregroundStyle(theme.textSecondary.color)
                                    .onAppear {
                                        if hasMore, !loadingChannels, channel.id == channels.last?.id {
                                            Task { await loadChannels(country, page: page + 1, append: true) }
                                        }
                                    }
                            }
                        }
                    } header: {
                        HStack {
                            Button {
                                selectedCountry = nil
                            } label: {
                                Label("Countries", systemImage: "chevron.left")
                            }
                            Spacer()
                            Text("\(country.name) · \(country.code)")
                        }
                    }
                    if hasMore && loadingChannels {
                        Section {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func loadCountries() async {
        loadingCountries = true
        countriesFailed = false
        defer { loadingCountries = false }
        do {
            countries = try await app.repository.liveCountries()
        } catch is CancellationError {
            return
        } catch {
            countriesFailed = true
        }
    }

    private func loadChannels(_ country: LiveCountry, page nextPage: Int, append: Bool) async {
        loadingChannels = true
        channelsFailed = false
        defer { loadingChannels = false }
        do {
            let result = try await app.repository.liveChannels(country: country.code, page: nextPage)
            channels = append ? channels + result.items : result.items
            page = max(result.page, nextPage)
            hasMore = result.hasMore
            channelsLoaded = true
        } catch is CancellationError {
            return
        } catch {
            channelsFailed = true
        }
    }
}
