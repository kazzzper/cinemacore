import Foundation
import Testing
@testable import CinemacoreCore

/// Pins the timing arithmetic to `contracts/subtitle-timing-vectors.json`, the
/// fixture the Android suite reads too.
///
/// The two players apply the correction with the same formula but in different
/// languages; a shared fixture is what stops one of them drifting a frame.
struct SubtitleTimingVectorsTests {
    struct Mapping: Decodable {
        let name: String
        let position: Double
        let offset: Double
        let rate: Double
        let subtitleTime: Double
        let delay: Double
    }

    struct Calibration: Decodable {
        let name: String
        let positionA: Double
        let delayA: Double
        let positionB: Double
        let delayB: Double
        let offset: Double?
        let rate: Double?
    }

    struct Vectors: Decodable {
        let mappings: [Mapping]
        let calibrations: [Calibration]
    }

    static func load(startingAt file: String = #filePath) throws -> Vectors {
        var directory = URL(fileURLWithPath: file).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = directory.appendingPathComponent("contracts/subtitle-timing-vectors.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: candidate))
            }
            directory.deleteLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    @Test("Every mapping vector is reproduced")
    func mappings() throws {
        for vector in try Self.load().mappings {
            let timing = SubtitleTiming(offset: vector.offset, rate: vector.rate)
            #expect(
                abs(timing.subtitleTime(for: vector.position) - vector.subtitleTime) < 1e-6,
                "\(vector.name): subtitle time"
            )
            #expect(
                abs(timing.delay(at: vector.position) - vector.delay) < 1e-6,
                "\(vector.name): delay"
            )
        }
    }

    @Test("Every calibration vector is reproduced")
    func calibrations() throws {
        for vector in try Self.load().calibrations {
            let timing = SubtitleTiming.calibrated(
                positionA: vector.positionA,
                delayA: vector.delayA,
                positionB: vector.positionB,
                delayB: vector.delayB
            )
            guard let offset = vector.offset, let rate = vector.rate else {
                #expect(timing == nil, "\(vector.name): expected no calibration")
                continue
            }
            let resolved = try #require(timing, "\(vector.name): expected a calibration")
            #expect(abs(resolved.offset - offset) < 1e-6, "\(vector.name): offset")
            #expect(abs(resolved.rate - rate) < 1e-6, "\(vector.name): rate")
        }
    }
}
