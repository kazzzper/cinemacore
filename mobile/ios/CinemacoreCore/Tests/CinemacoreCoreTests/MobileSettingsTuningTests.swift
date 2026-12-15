import Foundation
import Testing
@testable import CinemacoreCore

@Suite("Download limits and provider region")
struct MobileSettingsTuningTests {
    @Test("download tuning clamps out-of-range values and keeps the defaults")
    func tuningClamp() {
        #expect(DownloadTuning().maxConcurrent == 3)
        #expect(DownloadTuning().connectionsPerFile == 10)
        #expect(DownloadTuning(maxConcurrent: 0, connectionsPerFile: 0).maxConcurrent == 1)
        #expect(DownloadTuning(maxConcurrent: 99, connectionsPerFile: 0).maxConcurrent == 10)
        #expect(DownloadTuning(maxConcurrent: 3, connectionsPerFile: 99).connectionsPerFile == 32)
        #expect(DownloadTuning(maxConcurrent: 3, connectionsPerFile: -1).connectionsPerFile == 1)
    }

    @Test("settings default both limits and tolerate a missing document key")
    func settingsDecode() throws {
        let decoded = try JSONDecoder().decode(LibrarySettings.self, from: Data("{}".utf8))
        #expect(decoded.maxConcurrentDownloads == 3)
        #expect(decoded.connectionsPerFile == 10)
        #expect(decoded.providerRegion == "IN")
    }

    @Test("provider region accepts only ISO alpha-2 and defaults empty to IN")
    func regionResolve() {
        #expect(ProviderRegion.resolve("") == ProviderRegion.resolve("IN"))
        #expect(ProviderRegion.resolve("us")?.code == "US")
        #expect(ProviderRegion.resolve("US")?.timezone == "America/New_York")
        #expect(ProviderRegion.resolve("GB")?.timezone == "Europe/London")
        #expect(ProviderRegion.resolve("ZZ")?.timezone == "UTC")
        #expect(ProviderRegion.resolve("USA") == nil)
        #expect(ProviderRegion.resolve("1A") == nil)
        #expect(ProviderRegion.resolve("  ") == ProviderRegion.resolve("IN"))
    }

    @Test("client info carries the same region and timezone as the header")
    func clientInfoConsistency() throws {
        let region = try #require(ProviderRegion.resolve("GB"))
        let info = MovieBoxSession.Identity(region: region.code, timezone: region.timezone).clientInfo
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(info.utf8)) as? [String: Any]
        )
        #expect(json["region"] as? String == "GB")
        #expect(json["timezone"] as? String == "Europe/London")
    }
}
