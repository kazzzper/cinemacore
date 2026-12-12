import Foundation

/// A viewer's correction for a caption track that is out of step with the picture.
///
/// `offset` moves the whole track, which fixes a file cut for a different
/// introduction. `rate` stretches it, which is the only thing that fixes the
/// progressive drift of a track matched to a different release: at 25 fps
/// against 23.976 fps the captions run roughly four percent slow, which grows
/// from a tenth of a second to minutes over one episode.
///
/// The mapping is expressed as "which moment of the subtitle document belongs at
/// this moment of the film", so the cue parser stays untimed and every source
/// (provider, community, downloaded) is corrected by the same arithmetic.
public struct SubtitleTiming: Codable, Hashable, Sendable {
    /// Seconds; positive shows the caption later.
    public var offset: Double
    /// 1 is untimed; above 1 slows a track that runs ahead of the picture.
    public var rate: Double

    public static let identity = SubtitleTiming()

    /// Bounds a corrupt document or an over-eager tap cannot escape.
    public static let offsetLimit = 30.0
    public static let rateRange = 0.90...1.10
    /// The nudge a single tap makes: the smallest difference a viewer reliably
    /// sees, so correction stays a few taps rather than a search.
    public static let step = 0.1

    /// Two samples closer together than this cannot separate drift from
    /// rounding: a tenth of a second over thirty seconds looks like a ten
    /// percent rate error.
    public static let minimumCalibrationSpan = 60.0

    public init(offset: Double = 0, rate: Double = 1) {
        self.offset = offset
        self.rate = rate
    }

    /// Identity to the precision the control shows.
    public var isIdentity: Bool {
        abs(offset) < 0.05 && abs(rate - 1) < 0.0005
    }

    /// The subtitle-document time that belongs at a media position.
    public func subtitleTime(for position: Double) -> Double {
        (position - offset) / rate
    }

    /// How far the caption on screen is from where it belongs.
    public func delay(at position: Double) -> Double {
        position - subtitleTime(for: position)
    }

    public func clamped() -> SubtitleTiming {
        SubtitleTiming(
            offset: min(max(offset, -Self.offsetLimit), Self.offsetLimit),
            rate: min(max(rate, Self.rateRange.lowerBound), Self.rateRange.upperBound)
        )
    }

    /// The timing that reproduces two observed delays.
    ///
    /// Solving `s = (m - offset) / rate` for two `(position, delay)` pairs gives
    /// `rate = span / (span - drift)`; a constant delay reduces to `rate = 1`
    /// and `offset = delay`, which is why one nudge cannot produce a drift
    /// correction by accident.
    public static func calibrated(
        positionA: Double,
        delayA: Double,
        positionB: Double,
        delayB: Double
    ) -> SubtitleTiming? {
        let span = positionB - positionA
        guard span >= minimumCalibrationSpan else { return nil }
        let drift = delayB - delayA
        let scaled = span - drift
        // A drift larger than the distance between the samples would need a
        // negative rate: the samples contradict each other.
        guard scaled > 0 else { return nil }
        let rate = span / scaled
        let offset = positionA - rate * (positionA - delayA)
        let timing = SubtitleTiming(offset: offset, rate: rate).clamped()
        return timing.isIdentity ? nil : timing
    }

    /// One correction per title, language and source.
    ///
    /// A release-matched track is only as good as the release, so the same
    /// title in another language, or from another source, must not inherit a
    /// correction meant for a different file.
    public static func key(subjectID: String, language: String, provider: SubtitleSource) -> String {
        let language = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(subjectID)|\(language)|\(provider.rawValue)"
    }
}
