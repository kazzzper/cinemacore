import Foundation

/// What the viewer asked the first rendition to be.
///
/// `auto` keeps the provider's own ordering, which leads with its adaptive
/// manifest. Every other case deliberately overrides that bias: a viewer who
/// chose H.264 has a reason (a TV stick that stutters on HEVC), and the
/// manifest can be HEVC-only even when a plain H.264 file is on the ladder.
public enum VideoQualityPreference: String, Codable, Sendable, CaseIterable, Identifiable {
    case auto
    case h264First
    case p2160
    case p1080
    case p720
    case p480

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: "Auto"
        case .h264First: "H.264 first"
        case .p2160: "2160p"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }

    /// The rung the viewer named, when they named one.
    public var resolution: Int? {
        switch self {
        case .auto, .h264First: nil
        case .p2160: 2160
        case .p1080: 1080
        case .p720: 720
        case .p480: 480
        }
    }
}

/// What the download picker may offer for one episode, and why when it cannot.
///
/// `choices` are ready to queue; `rejection` is user-facing and only set when
/// `choices` is empty, so a caller can show it verbatim instead of inventing a
/// message that hides the real blocker.
public struct DownloadQualityOptions: Sendable, Equatable {
    public let choices: [StreamRendition]
    public let rejection: String?

    public init(choices: [StreamRendition], rejection: String? = nil) {
        self.choices = choices
        self.rejection = rejection
    }
}

/// Which provider renditions may be handed to `AVPlayer` as video.
///
/// The provider lists audio-only tracks beside real video renditions, and it
/// repeats one URL under several labels. `AVPlayer` plays an audio-only asset
/// without complaint while the surface stays black, so the decision of what is
/// a usable video source has to happen before an item is built — not after the
/// viewer reports a silent movie.
public enum PlaybackSourcePolicy {
    /// Extensions that carry sound but never a picture.
    private static let audioOnlyExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "ac3", "eac3", "flac", "opus", "ogg", "oga",
        "wav", "aif", "aiff", "wma", "amr", "dts",
    ]

    /// Labels the provider uses on soundtrack entries. Matched in full rather
    /// than by substring so "Audio Description" (a video rendition) survives.
    private static let audioOnlyLabels: Set<String> = [
        "audio", "audioonly", "soundtrack", "music", "mp3", "m4a", "aac",
    ]

    /// Containers the gateway names on sound-only stream entries. It lists a
    /// title's audio tracks beside its video and hands both out as ordinary
    /// streams, so `format` is the only field that separates them before the
    /// bytes are fetched.
    private static let audioOnlyFormats: Set<String> = [
        "mp3", "m2a", "m4a", "m4b", "aac", "flac", "opus", "ogg", "oga",
        "wav", "aif", "aiff", "wma", "amr", "ac3", "eac3", "ec3", "dts", "mka",
        "audio",
    ]

    /// Sound codecs as the gateway spells them in `codecName`. Real video codecs
    /// (`hevc`, `h264`, …) are absent on purpose: an unfamiliar *video* codec
    /// must still be offered to the player rather than silently dropped.
    private static let audioOnlyCodecs: Set<String> = [
        "mp2", "mp3", "mp4a", "aac", "heaac", "heaacv1", "heaacv2", "opus",
        "vorbis", "flac", "alac", "ac3", "eac3", "ec3", "dts", "dtshd", "dtsx",
        "mlp", "truehd", "pcm", "lpcm", "amr", "wmav2",
    ]

    /// Manifest containers `AVPlayer` cannot open.
    ///
    /// The gateway answers the same title from an HLS tree, a DASH tree, or a
    /// plain file — its signed prefix decides which. The Go core keeps DASH
    /// because the terminal client renders it through mpv, but iOS has no DASH
    /// support at all: an `.mpd` item fails after it has already been handed to
    /// the player, which reads to the viewer as a quality that "goes blank" and
    /// then silently drops to whatever else the payload holds.
    private static let unplayableExtensions: Set<String> = ["mpd"]

    /// Whether the URL itself points at an audio container.
    public static func isAudioOnly(url: URL) -> Bool {
        audioOnlyExtensions.contains(url.pathExtension.lowercased())
    }

    /// Whether the URL names a container this platform cannot play, whatever it
    /// claims to carry.
    public static func isUnplayableContainer(url: URL) -> Bool {
        unplayableExtensions.contains(url.pathExtension.lowercased())
    }

    /// Whether an empty video-track probe proves the source has no picture.
    ///
    /// `AVURLAsset` does not expose an HLS manifest's variant tracks reliably:
    /// `loadTracks` can come back empty while `AVPlayer` is already drawing the
    /// picture. Direct add-on streams likewise bypass the catalogue. Only a
    /// self-describing catalogue file gives an empty list evidential weight;
    /// the picture watchdog settles everything else.
    public static func emptyTrackListProvesNoVideo(url: URL, isDirectStream: Bool) -> Bool {
        !isDirectStream && MediaContainer.classify(url: url) != .hls
    }

    /// Whether a provider label names a soundtrack rather than a video track.
    public static func isAudioOnly(label raw: String) -> Bool {
        let compact = compact(raw)
        guard !compact.isEmpty else { return false }
        return audioOnlyLabels.contains(compact)
            || compact.hasPrefix("audioonly")
            || compact.hasPrefix("soundtrack")
    }

    /// Whether the provider's declared container is sound alone.
    public static func isAudioOnly(format raw: String?) -> Bool {
        guard let raw else { return false }
        let value = compact(raw)
        return !value.isEmpty && audioOnlyFormats.contains(value)
    }

    /// Whether the provider's declared codec is a sound codec.
    public static func isAudioOnly(codec raw: String?) -> Bool {
        guard let raw else { return false }
        let value = compact(raw)
        return !value.isEmpty && audioOnlyCodecs.contains(value)
    }

    /// Video codecs AVFoundation renders reliably on iOS.
    ///
    /// A short allowlist on purpose: unlike the audio denylist, a codec missing
    /// here is not rejected — it is only tried after the ones that are known to
    /// work, so a new codec costs a fallback rather than a dead end.
    private static let decodableVideoCodecs: Set<String> = [
        "h264", "avc", "avc1", "avc3", "h263", "mpeg4", "mp4v", "vp8", "vp9",
        "av1", "av01",
    ]

    /// Whether the provider's codec label is a codec this device decodes
    /// without doubt.
    public static func isKnownDecodableVideo(codec raw: String?) -> Bool {
        guard let raw else { return false }
        let value = compact(raw)
        return !value.isEmpty && decodableVideoCodecs.contains(value)
    }

    /// Whether the provider's codec label names HEVC.
    ///
    /// HEVC is not a rejection: the device may decode it, and the gateway serves
    /// it in both sample-entry layouts (`hvc1` renders, `hev1` often does not).
    /// It is a hint that another source is a safer default when one exists.
    public static func isHEVC(codec raw: String?) -> Bool {
        guard let raw else { return false }
        let value = compact(raw)
        return value == "hevc" || value == "h265" || value == "hvc1" || value == "hev1"
    }

    /// Whether a stream entry advertises a picture at all.
    ///
    /// Checked at the provider boundary, before a rendition exists: an
    /// audio-only entry that reaches `AVPlayer` plays sound over a black
    /// surface, which reads to the viewer as a broken player rather than as a
    /// title without video.
    public static func isVideoStream(format: String?, codec: String?, url: String?) -> Bool {
        if isAudioOnly(format: format) || isAudioOnly(codec: codec) { return false }
        guard let url, let parsed = URL(string: url) else { return true }
        return !isAudioOnly(url: parsed) && !isUnplayableContainer(url: parsed)
    }

    /// A rendition is a candidate only when both the bytes and the label say
    /// "video"; either one being audio-only is enough to keep the player out.
    public static func isVideoCapable(_ rendition: StreamRendition) -> Bool {
        guard let url = rendition.urlValue else { return false }
        return !isAudioOnly(url: url)
            && !isAudioOnly(label: rendition.quality)
            && !isUnplayableContainer(url: url)
    }

    /// Lowercases and strips the separators the gateway sprinkles through
    /// container and codec names (`"E-AC-3"`, `"m4a "`), so one table matches.
    private static func compact(_ raw: String) -> String {
        raw.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The identity of the bytes. Two labels on one URL are one source, so this
    /// is the key both duplicate filtering and fallback exclusion use.
    public static func sourceKey(_ rendition: StreamRendition) -> String {
        guard let url = rendition.urlValue else { return rendition.url.trimmingCharacters(in: .whitespacesAndNewlines) }
        return sourceKey(url)
    }

    public static func sourceKey(_ url: URL) -> String {
        url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Renditions the quality sheet may offer: video-capable, best-first with
    /// the provider's `Auto` entry leading.
    ///
    /// The dedupe key is label **and** URL. Two labels on one adaptive manifest
    /// are separate bit-rate hints, while two uploads that both call themselves
    /// "1080" are separate files the viewer must be able to choose.
    public static func videoOptions(_ streams: [StreamRendition]) -> [StreamRendition] {
        ranked(streams, dedupeKey: {
            let label = $0.quality.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return label + "\u{0}" + sourceKey($0)
        })
    }

    /// Renditions worth *playing*: video-capable, one per URL, best-first.
    /// Several labels commonly share a URL, and playing that URL again through
    /// another label is not a fallback — it is the same failure. Duplicate
    /// labels collapse for the same reason: the viewer cannot tell them apart.
    public static func videoCandidates(_ streams: [StreamRendition]) -> [StreamRendition] {
        var seen = Set<String>()
        return videoOptions(streams).filter { seen.insert(sourceKey($0)).inserted }
    }

    /// The rendition a fresh session should start on.
    public static func preferred(
        _ streams: [StreamRendition],
        quality: VideoQualityPreference = .auto
    ) -> StreamRendition? {
        candidates(streams, quality: quality).first
    }

    /// Playback candidates ordered for the *first* attempt.
    ///
    /// `.auto` keeps the provider order except that a rung above 1080 moves
    /// behind every rung at or below it. Opening a 2160p HEVC copy is what cost
    /// a blank screen and then a downgrade: the device starts decoding a stream
    /// it cannot keep up with, and the fallback is the visible failure. The
    /// larger rung is still tried when nothing smaller exists, and a viewer who
    /// named a resolution keeps their order.
    public static func opening(
        _ streams: [StreamRendition],
        quality: VideoQualityPreference = .auto
    ) -> [StreamRendition] {
        let ordered = candidates(streams, quality: quality)
        guard quality == .auto else { return ordered }
        // Rank 0 is an unlabelled or adaptive entry, which is not a heavy rung.
        let trusted = ordered.filter { $0.resolutionRank <= 1080 }
        let heavy = ordered.filter { $0.resolutionRank > 1080 }
        return trusted + heavy
    }

    /// Playback candidates re-ordered for the viewer's preference.
    ///
    /// `.auto` is the untouched provider order; the other cases sort a stable
    /// copy, so two equally good renditions keep the order the provider gave.
    public static func candidates(
        _ streams: [StreamRendition],
        quality: VideoQualityPreference = .auto
    ) -> [StreamRendition] {
        let candidates = videoCandidates(streams)
        guard quality != .auto else { return candidates }
        return candidates.enumerated()
            .sorted { lhs, rhs in
                let left = preferenceScore(lhs.element, quality)
                let right = preferenceScore(rhs.element, quality)
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Lower is better.
    ///
    /// A resolution preference scores its distance from the wanted rung, with
    /// every rung *above* the target ranked after every rung below it: asking
    /// for 720p must not be answered with a 4K stream the device may not draw.
    /// An entry with no readable resolution scores worst, so it is only used
    /// when nothing labelled fits.
    private static func preferenceScore(
        _ rendition: StreamRendition,
        _ quality: VideoQualityPreference
    ) -> Int {
        switch quality {
        case .auto:
            return 0
        case .h264First:
            if isH264(codec: rendition.codec) { return 0 }
            if isHEVC(codec: rendition.codec) { return 3 }
            return isKnownDecodableVideo(codec: rendition.codec) ? 1 : 2
        case .p2160, .p1080, .p720, .p480:
            let target = quality.resolution ?? 0
            let rank = rendition.resolutionRank
            guard rank > 0 else { return 10_000 }
            return rank <= target ? target - rank : 10_000 + (rank - target)
        }
    }

    /// The AVC family, as the provider spells it.
    public static func isH264(codec raw: String?) -> Bool {
        guard let raw else { return false }
        let value = compact(raw)
        return value == "h264" || value == "avc" || value == "avc1" || value == "avc3"
    }

    /// The next source to try after one proved unplayable.    ///
    /// `tried` carries URLs already known bad for this session. The rendition's
    /// own URL is always excluded, so a caller cannot loop on the same bytes.
    public static func fallback(
        from rendition: StreamRendition,
        in streams: [StreamRendition],
        excluding tried: Set<String> = []
    ) -> StreamRendition? {
        let current = sourceKey(rendition)
        return videoCandidates(streams).first {
            let key = sourceKey($0)
            return key != current && !tried.contains(key)
        }
    }

    // MARK: - Downloads

    /// Why a rendition cannot enter this build's download queue, or `nil` when
    /// it can.
    ///
    /// The same rules the engine enforces later (a manifest is a recipe, not a
    /// file; an embed page is not media), but decided before the picker opens so
    /// the viewer learns the reason instead of choosing a quality that fails.
    /// The wording matches Android's `PlaybackPolicy.downloadRejection`.
    public static func downloadRejection(_ rendition: StreamRendition) -> String? {
        if rendition.isWebEmbed {
            return "StreamHype titles play in the web player and cannot be downloaded."
        }
        guard rendition.urlValue != nil else {
            return "That stream's URL is not usable."
        }
        if rendition.container.isManifest {
            return "The \(rendition.container.displayName) downloader is not enabled in this build."
        }
        return nil
    }

    /// What the download picker may offer for one episode, best-first, plus the
    /// reason when nothing can be kept.
    ///
    /// A signed-cookie source resolves to an HLS/DASH manifest, which this
    /// build cannot save; reporting "no downloadable quality" for that hid a
    /// limitation behind a message that reads like a provider failure. The
    /// rejection names the actual blocker.
    public static func downloadOptions(_ streams: [StreamRendition]) -> DownloadQualityOptions {
        let candidates = videoCandidates(streams)
        let choices = candidates.filter { downloadRejection($0) == nil }
        if !choices.isEmpty { return DownloadQualityOptions(choices: choices) }
        if let rejection = candidates.lazy.compactMap(downloadRejection).first {
            return DownloadQualityOptions(choices: [], rejection: rejection)
        }
        // DASH is dropped from playable candidates on this platform (no native
        // support), so it never reaches the check above; a download attempt
        // still deserves the honest downloader answer rather than "no video".
        if let manifest = streams.first(where: { $0.urlValue != nil && $0.container.isManifest }) {
            return DownloadQualityOptions(
                choices: [],
                rejection: "The \(manifest.container.displayName) downloader is not enabled in this build."
            )
        }
        return DownloadQualityOptions(
            choices: [],
            rejection: streams.isEmpty
                ? "The provider returned no playable stream for that episode."
                : "The provider offered no video for that episode."
        )
    }

    /// Stable sort: `Auto` first, then decodable codecs, then resolution
    /// descending, ties in provider order. The tie-break is what keeps the sheet
    /// from reshuffling when the caller rebuilds an equal-ranked list.
    ///
    /// Codec outranks resolution because a 720p H.264 copy renders and a 4K
    /// HEVC one may not: resolution is worthless on a source the device cannot
    /// draw. Only *known* codecs are promoted, so an unlabelled or unfamiliar
    /// entry keeps its natural place rather than being demoted on a guess.
    private static func ranked(
        _ streams: [StreamRendition],
        dedupeKey: (StreamRendition) -> String
    ) -> [StreamRendition] {
        var seen = Set<String>()
        var kept: [(offset: Int, element: StreamRendition)] = []
        for (offset, stream) in streams.enumerated() where isVideoCapable(stream) {
            guard seen.insert(dedupeKey(stream)).inserted else { continue }
            kept.append((offset, stream))
        }
        return kept
            .sorted { lhs, rhs in
                let lhsAuto = isAuto(lhs.element)
                let rhsAuto = isAuto(rhs.element)
                if lhsAuto != rhsAuto { return lhsAuto }
                let lhsDecodable = isKnownDecodableVideo(codec: lhs.element.codec)
                let rhsDecodable = isKnownDecodableVideo(codec: rhs.element.codec)
                if lhsDecodable != rhsDecodable { return lhsDecodable }
                if lhs.element.resolutionRank != rhs.element.resolutionRank {
                    return lhs.element.resolutionRank > rhs.element.resolutionRank
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func isAuto(_ rendition: StreamRendition) -> Bool {
        rendition.quality.trimmingCharacters(in: .whitespaces)
            .caseInsensitiveCompare("Auto") == .orderedSame
    }
}
