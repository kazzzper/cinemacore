import Foundation
import Testing
@testable import CinemacoreCore

private struct GateVectors: Decodable {
    let gate_html: String
    let gate_fields: [String: String]
    let gate_size: String
    let gate_bytes: Int64
    let direct_html: String
    let direct_url: String
}

private func loadGateVectors() throws -> GateVectors {
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    for _ in 0..<10 {
        let candidate = dir.appendingPathComponent("contracts/resource-gate-vectors.json")
        if FileManager.default.fileExists(atPath: candidate.path) {
            return try JSONDecoder().decode(GateVectors.self, from: Data(contentsOf: candidate))
        }
        dir = dir.deletingLastPathComponent()
    }
    throw NSError(domain: "ResourceGateTests", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "contracts/resource-gate-vectors.json not found",
    ])
}

@Test func gateVectors_parseGateFormAndDirectLink() throws {
    let vectors = try loadGateVectors()
    let fields = try #require(ResourceGateResolver.gateForm(from: vectors.gate_html))
    for (key, value) in vectors.gate_fields {
        #expect(fields[key] == value)
    }
    let direct = try #require(ResourceGateResolver.directLink(from: vectors.direct_html))
    #expect(direct.absoluteString == vectors.direct_url)
    #expect(ResourceGateResolver.sizeLabel(from: vectors.gate_html) == vectors.gate_size)
    #expect(ResourceGateResolver.fileSize(from: vectors.gate_html) == vectors.gate_bytes)
    #expect(ResourceGateResolver.sizeText(from: vectors.gate_html) == vectors.gate_size)
}

@Test func gateParser_formatsExactBytesWhenLabelIsMissing() {
    let page = #"<a href="https://cdn.downloadwella.com/d/x/file.mkv">x</a> - 125850401 [/URL]"#
    #expect(ResourceGateResolver.sizeText(from: page) != nil)
    #expect(ResourceGateResolver.sizeText(from: "<html>no size</html>") == nil)
}

@Test func resourceDetector_withSizeEnrichesAPickerRow() {
    let hit = ResourceDetector(
        resourceId: "thenkiri:c/file.mkv",
        name: "file.mkv",
        provider: "thenkiri",
        kind: "download",
        url: "https://downloadwella.com/c/file.mkv.html",
        quality: "MKV",
        season: 1,
        episode: 2
    )
    let enriched = hit.withSize("120.0 MB")
    #expect(enriched.size == "120.0 MB")
    #expect(enriched.name == hit.name && enriched.quality == hit.quality)
    #expect(enriched.season == 1 && enriched.episode == 2)
}

@Test func gateParser_fallsBackToHumanSizeWhenExactCountIsMissing() {
    let page = #"<span class="statd">size</span><span>1.5 GB</span>"#
    #expect(ResourceGateResolver.sizeLabel(from: page) == "1.5 GB")
    #expect(ResourceGateResolver.fileSize(from: page) == Int64(1.5 * 1024 * 1024 * 1024))
    #expect(ResourceGateResolver.fileSize(from: "<html>no size</html>") == 0)
}

@Test func gateParser_rejectsPagesWithoutFormOrWrongHost() {
    #expect(ResourceGateResolver.gateForm(from: "<html><body>no form</body></html>") == nil)
    let wrong = #"<a href="https://downloadwella.com/other/page.html">x</a>"#
    #expect(ResourceGateResolver.directLink(from: wrong) == nil)
}

@Test func gateParser_acceptsWetafilesDirectLinkWithPort() throws {
    let page = #"<a href="https://nkweta1.wetafiles.com:443/d/token/file.mkv">dl</a>"#
    let direct = try #require(ResourceGateResolver.directLink(from: page))
    #expect(direct.absoluteString == "https://nkweta1.wetafiles.com:443/d/token/file.mkv")
}

@Test func resourceDetector_decodesDetectorFieldsAndKeepsDubFields() throws {
    let json = Data(#"""
    {"resourceId":"thenkiri:code/file.mkv","name":"file.mkv","provider":"thenkiri",
     "kind":"download","url":"https://downloadwella.com/code/file.mkv.html",
     "quality":"1080p","size":"2 GB","season":1,"episode":2}
    """#.utf8)
    let item = try JSONDecoder().decode(ResourceDetector.self, from: json)
    #expect(item.isDownload)
    #expect(item.quality == "1080p")
    #expect(item.season == 1 && item.episode == 2)

    let dub = try JSONDecoder().decode(
        ResourceDetector.self,
        from: Data(#"{"resourceId":"dub_1","name":"Hindi"}"#.utf8)
    )
    #expect(!dub.isDownload)
    #expect(dub.isDub)
}

@Test func settings_resourceDetectorsDefaultOff() throws {
    #expect(LibrarySettings().resourceDetectorsEnabled == false)
    let decoded = try JSONDecoder().decode(LibrarySettings.self, from: Data("{}".utf8))
    #expect(decoded.resourceDetectorsEnabled == false)
}
