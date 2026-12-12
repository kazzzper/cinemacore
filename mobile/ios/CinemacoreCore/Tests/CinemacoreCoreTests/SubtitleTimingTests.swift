import Foundation
import Testing
@testable import CinemacoreCore

struct SubtitleTimingTests {
    @Test("Identity leaves the document untouched")
    func identityMapping() {
        let timing = SubtitleTiming.identity
        #expect(timing.subtitleTime(for: 12.5) == 12.5)
        #expect(timing.delay(at: 12.5) == 0)
        #expect(timing.isIdentity)
    }

    @Test("A positive offset shows the caption later")
    func offsetDelays() {
        let timing = SubtitleTiming(offset: 1.5)
        // At 10 s the player reads the cue that belongs at 8.5 s.
        #expect(timing.subtitleTime(for: 10) == 8.5)
        #expect(timing.delay(at: 10) == 1.5)
        #expect(!timing.isIdentity)
    }

    @Test("A negative offset shows the caption earlier")
    func offsetAdvances() {
        let timing = SubtitleTiming(offset: -0.4)
        #expect(abs(timing.subtitleTime(for: 10) - 10.4) < 1e-9)
        #expect(abs(timing.delay(at: 10) + 0.4) < 1e-9)
    }

    @Test("A rate above 1 slows a track that runs ahead")
    func rateCompensates() {
        let timing = SubtitleTiming(rate: 1.04)
        // Ten minutes in, a track that ran 4% fast is read 23 seconds back.
        #expect(abs(timing.delay(at: 600) - 23.0769) < 0.001)
    }

    @Test("A constant delay calibrates to an offset with no drift")
    func calibratesConstantDelay() throws {
        let timing = try #require(SubtitleTiming.calibrated(
            positionA: 60, delayA: 1.2,
            positionB: 600, delayB: 1.2
        ))
        #expect(abs(timing.rate - 1) < 1e-9)
        #expect(abs(timing.offset - 1.2) < 1e-9)
        #expect(abs(timing.delay(at: 300) - 1.2) < 1e-9)
    }

    @Test("A growing delay calibrates to a rate")
    func calibratesDrift() throws {
        // Four percent slow: 100 s adds four seconds of delay.
        let timing = try #require(SubtitleTiming.calibrated(
            positionA: 60, delayA: 0,
            positionB: 160, delayB: 4
        ))
        #expect(abs(timing.rate - (100.0 / 96.0)) < 1e-9)
        #expect(abs(timing.delay(at: 60)) < 1e-9)
        #expect(abs(timing.delay(at: 160) - 4) < 1e-9)
    }

    @Test("Two samples too close together do not calibrate")
    func rejectsShortSpan() {
        #expect(SubtitleTiming.calibrated(
            positionA: 60, delayA: 0,
            positionB: 90, delayB: 1
        ) == nil)
    }

    @Test("Contradictory samples do not calibrate")
    func rejectsNegativeScale() {
        // A delay that grows faster than the clock means the samples disagree.
        #expect(SubtitleTiming.calibrated(
            positionA: 0, delayA: 0,
            positionB: 60, delayB: 90
        ) == nil)
    }

    @Test("Calibration is clamped")
    func clampsCalibration() throws {
        let timing = try #require(SubtitleTiming.calibrated(
            positionA: 0, delayA: 0,
            positionB: 60, delayB: 12
        ))
        // 60 / 48 = 1.25, clipped to the 1.10 ceiling.
        #expect(timing.rate == 1.10)
    }

    @Test("Storage keys separate title, language and source")
    func keys() {
        let a = SubtitleTiming.key(subjectID: "42", language: "English", provider: .provider)
        let b = SubtitleTiming.key(subjectID: "42", language: "english", provider: .provider)
        let c = SubtitleTiming.key(subjectID: "42", language: "English", provider: .community)
        #expect(a == b)
        #expect(a != c)
        #expect(a == "42|english|provider")
    }

    @Test("Language matching tolerates the spellings the sources emit")
    func languageMatching() {
        #expect(SubtitleLanguages.matches("English", "en"))
        #expect(SubtitleLanguages.matches("eng", "en"))
        #expect(SubtitleLanguages.matches("English (US)", "en"))
        #expect(SubtitleLanguages.matches("German", "de"))
        #expect(SubtitleLanguages.matches("ger", "de"))
        #expect(SubtitleLanguages.matches("Hindi", "hi"))
        #expect(!SubtitleLanguages.matches("Bengali", "en"))
        #expect(!SubtitleLanguages.matches("English", "hi"))
    }
}
