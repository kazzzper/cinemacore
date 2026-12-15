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
