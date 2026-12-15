import Foundation
import Testing
@testable import CinemacoreCore

private func sharedFixture(_ name: String) throws -> Data {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<6 { url.deleteLastPathComponent() }
    url.appendPathComponent("contracts/fixtures/\(name)")
    return try Data(contentsOf: url)
}

@Suite("Discovery and extras decoders")
struct DiscoveryExtrasTests {
    @Test("discovery fixture decodes subjects")
    func discoveryDecodesSharedFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<ItemsPage>.self, from: sharedFixture("discovery.json"))
        let items = (envelope.data?.items ?? []).map(\.subject)
        #expect(!items.isEmpty)
        #expect(items[0].id.isEmpty == false)
        #expect(items[0].title.isEmpty == false)
    }

    @Test("subtitle search fixture decodes caption hits")
    func subtitleSearchDecodesSharedFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<SubtitleSearchWire>.self, from: sharedFixture("subtitle-search.json"))
        #expect((envelope.data?.items ?? []).count == 2)
        let first = try #require(envelope.data?.items?.first)
        #expect(first.url.hasSuffix(".vtt"))
        #expect(first.lanName == "English")
    }

    @Test("filter schema fixture exposes genre and year")
    func filterSchemaDecodesSharedFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<FilterSchemaWire>.self, from: sharedFixture("filter-items.json"))
        let groups = (envelope.data?.typeList ?? []).flatMap { $0.items ?? [] }
        #expect(groups.contains(where: { $0.filterType == "genre" && ($0.filterVals ?? []).contains("Action") }))
        #expect(groups.contains(where: { $0.filterType == "year" && ($0.filterVals ?? []).contains("2025") }))
    }

    @Test("live TV country fixture decodes every country")
    func liveCountriesDecodeSharedFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<LiveCountriesWire>.self, from: sharedFixture("tv-country-list.json"))
        let countries = (envelope.data?.items ?? []).compactMap { item -> LiveCountry? in
            let code = (item.countryCode ?? "").uppercased()
            guard !code.isEmpty else { return nil }
            return LiveCountry(code: code, name: item.countryName ?? "", flag: item.countryFlag)
        }
        #expect(countries.count >= 145)
        #expect(countries.first?.code == "AF")
        #expect(countries.first?.name.isEmpty == false)
    }

    @Test("live TV US fixture pages ten channels and marks more")
    func liveChannelsDecodeUsFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<LiveChannelPageWire>.self, from: sharedFixture("tv-channel-list-US.json"))
        let items = (envelope.data?.items ?? []).compactMap(\.channel)
        #expect(items.count == 10)
        #expect(items.first?.hlsURL != nil)
        #expect(envelope.data?.pager?.hasMore == true)
    }

    @Test("live TV GB fixture decodes as designed empty region")
    func liveChannelsDecodeGbEmptyFixture() throws {
        let envelope = try JSONDecoder().decode(Envelope<LiveChannelPageWire>.self, from: sharedFixture("tv-channel-list-GB-empty.json"))
        let items = (envelope.data?.items ?? []).compactMap(\.channel)
        #expect(items.isEmpty)
        #expect(envelope.data?.pager?.hasMore == false)
    }

    @Test("stremio fixture manifest normalizes URL and lists catalogs")
    func stremioManifestDecodesSharedFixture() throws {
        let manifest = try #require(StremioProtocol.parseManifest(
            manifestURL: "https://v3-cinemeta.strem.io/",
            data: sharedFixture("stremio-manifest.json")
        ))
        #expect(manifest.id == "org.cinemeta")
        #expect(manifest.baseURL == "https://v3-cinemeta.strem.io")
        #expect(manifest.catalogs.map(\.stableID) == ["movie:top"])
        #expect(manifest.catalogs.first?.name == "Popular Movies")
        #expect(StremioProtocol.normalizeManifestURL("ftp://bad") == nil)
    }

    @Test("stremio catalog fixture yields cards and skips nameless entries")
    func stremioCatalogDecodesSharedFixture() throws {
        let metas = StremioProtocol.catalog(data: try sharedFixture("stremio-catalog.json"), type: "movie")
        #expect(metas.count == 1)
        #expect(metas.first?.name == "Inception")
        #expect(metas.first?.releaseInfo == "2010")
    }

    @Test("stremio streams fixture drops torrent-only entries and labels qualities")
    func stremioStreamsDecodeSharedFixture() throws {
        let streams = StremioProtocol.streams(data: try sharedFixture("stremio-streams.json"))
        #expect(streams.count == 1)
        #expect(streams.first?.label == "1080P")
        #expect(streams.first?.url.hasSuffix(".m3u8") == true)
    }

    @Test("browse matcher narrows and skips unmapped values")
    func filterMatcherNarrows() {
        let subject = Subject(id: "1", title: "Alpha", year: 2025, genres: ["Action"])
        #expect(FilterMatcher.matches(subject, selection: FilterSelection(genre: "action")))
        #expect(FilterMatcher.matches(subject, selection: FilterSelection(year: "2025")))
        #expect(FilterMatcher.matches(subject, selection: FilterSelection(year: "2020s")))
        #expect(!FilterMatcher.matches(subject, selection: FilterSelection(genre: "NotAGenre")))
        #expect(!FilterMatcher.matches(subject, selection: FilterSelection(year: "1999")))
    }
}
