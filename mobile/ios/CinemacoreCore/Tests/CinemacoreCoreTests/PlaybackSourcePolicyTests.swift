import Testing
import Foundation
@testable import CinemacoreCore

@Suite("PlaybackSourcePolicy")
struct PlaybackSourcePolicyTests {
    private func rendition(_ quality: String, _ url: String) -> StreamRendition {
        StreamRendition(quality: quality, url: url)
    }

    @Test("only a catalogue file's empty track list proves there is no video")
    func emptyTrackListEvidence() {
        let hls = URL(string: "https://cdn.test/live/channel.m3u8")!
        let mp4 = URL(string: "https://cdn.test/movie.mp4")!
        // An HLS manifest comes back trackless from AVURLAsset while it draws.
        #expect(!PlaybackSourcePolicy.emptyTrackListProvesNoVideo(url: hls, isDirectStream: false))
        // A direct add-on stream skips the catalogue and is settled by the picture.
        #expect(!PlaybackSourcePolicy.emptyTrackListProvesNoVideo(url: mp4, isDirectStream: true))
        #expect(PlaybackSourcePolicy.emptyTrackListProvesNoVideo(url: mp4, isDirectStream: false))
    }

    @Test("audio-only URL extensions are never video candidates")
    func audioExtensions() {
        let streams = [
            rendition("1080p", "https://cdn.test/movie.mp4"),
            rendition("128kbps", "https://cdn.test/movie.mp3"),
            rendition("Stereo", "https://cdn.test/movie.m4a"),
            rendition("Lossless", "https://cdn.test/movie.flac"),
        ]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).map(\.quality) == ["1080p"])
        #expect(PlaybackSourcePolicy.videoOptions(streams).map(\.quality) == ["1080p"])
    }

    @Test("a soundtrack label is skipped even on a video extension")
    func audioLabels() {
        let streams = [
            rendition("Audio", "https://cdn.test/movie.mp4"),
            rendition("Soundtrack", "https://cdn.test/movie.mp4"),
            rendition("720p", "https://cdn.test/movie.m3u8"),
        ]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).map(\.quality) == ["720p"])
    }

    @Test("an Audio Description rendition is video, not a soundtrack")
    func audioDescriptionIsVideo() {
        // The label starts with "Audio"; only the full-string match keeps a
        // described-video rendition from being dropped.
        let streams = [rendition("Audio Description", "https://cdn.test/described.m3u8")]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).count == 1)
    }

    @Test("a query string does not hide an audio extension")
    func audioExtensionWithQuery() {
        let streams = [rendition("128kbps", "https://cdn.test/movie.mp3?token=1")]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).isEmpty)
    }

    @Test("an unparseable URL is not a candidate")
    func invalidURL() {
        let streams = [rendition("1080p", "")]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).isEmpty)
        #expect(PlaybackSourcePolicy.preferred(streams) == nil)
    }

    @Test("Auto leads, then resolution descends, ties keep provider order")
    func ranking() {
        let streams = [
            rendition("720p", "https://cdn.test/720.m3u8"),
            rendition("Auto", "https://cdn.test/auto.m3u8"),
            rendition("4K", "https://cdn.test/4k.m3u8"),
            rendition("1080p", "https://cdn.test/1080.m3u8"),
            rendition("Trailer", "https://cdn.test/trailer.m3u8"),
            rendition("Extra", "https://cdn.test/extra.m3u8"),
        ]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).map(\.quality)
            == ["Auto", "4K", "1080p", "720p", "Trailer", "Extra"])
        #expect(PlaybackSourcePolicy.preferred(streams)?.quality == "Auto")
    }

    @Test("quality options keep several labels that share one URL")
    func optionsKeepLabels() {
        // The provider's adaptive ladder names every rung against one URL; each
        // name is a different bit-rate hint, so the sheet must still show them.
        let streams = [
            rendition("Auto", "https://cdn.test/master.m3u8"),
            rendition("1080p", "https://cdn.test/master.m3u8"),
            rendition("720p", "https://cdn.test/master.m3u8"),
        ]
        #expect(PlaybackSourcePolicy.videoOptions(streams).map(\.quality)
            == ["Auto", "1080p", "720p"])
        #expect(PlaybackSourcePolicy.videoCandidates(streams).map(\.quality) == ["Auto"])
    }

    @Test("distinct files survive a shared label, duplicate URLs do not")
    func duplicateLabels() {
        let streams = [
            rendition("1080p", "https://cdn.test/a.m3u8"),
            rendition("1080p", "https://cdn.test/b.m3u8"),
            rendition("1080p", "https://cdn.test/a.m3u8"),
            rendition("720p", "https://cdn.test/c.m3u8"),
        ]
        // Two uploads can both be called "1080p"; the viewer must see both.
        #expect(PlaybackSourcePolicy.videoOptions(streams).map(\.url)
            == ["https://cdn.test/a.m3u8", "https://cdn.test/b.m3u8", "https://cdn.test/c.m3u8"])
        // Playback fallback still keys bytes, so the same URL is not retried.
        #expect(PlaybackSourcePolicy.videoCandidates(streams).map(\.url)
            == ["https://cdn.test/a.m3u8", "https://cdn.test/b.m3u8", "https://cdn.test/c.m3u8"])
    }

    @Test("fallback skips the failing URL and anything already tried")
    func fallback() {
        let streams = [
            rendition("1080p", "https://cdn.test/a.m3u8"),
            rendition("720p", "https://cdn.test/b.m3u8"),
            rendition("480p", "https://cdn.test/c.m3u8"),
        ]
        let failing = streams[0]
        #expect(PlaybackSourcePolicy.fallback(from: failing, in: streams)?.url
            == "https://cdn.test/b.m3u8")
        #expect(PlaybackSourcePolicy.fallback(
            from: failing,
            in: streams,
            excluding: ["https://cdn.test/b.m3u8"]
        )?.url == "https://cdn.test/c.m3u8")
        #expect(PlaybackSourcePolicy.fallback(
            from: failing,
            in: streams,
            excluding: ["https://cdn.test/b.m3u8", "https://cdn.test/c.m3u8"]
        ) == nil)
    }

    @Test("a ladder behind one URL has no fallback to offer")
    func noDuplicateFallback() {
        let streams = [
            rendition("Auto", "https://cdn.test/master.m3u8"),
            rendition("1080p", "https://cdn.test/master.m3u8"),
        ]
        #expect(PlaybackSourcePolicy.fallback(from: streams[0], in: streams) == nil)
    }

    @Test("an all-audio payload has no preferred source")
    func allAudio() {
        let streams = [
            rendition("Audio", "https://cdn.test/movie.mp3"),
            rendition("128kbps", "https://cdn.test/movie.m4a"),
        ]
        #expect(PlaybackSourcePolicy.videoCandidates(streams).isEmpty)
        #expect(PlaybackSourcePolicy.preferred(streams) == nil)
    }

    @Test("auto opens at or below 1080 even when the ladder leads with 2160p")
    func openingPrefersTrustedRung() {
        let streams = [
            rendition("2160p", "https://cdn.test/2160.mp4"),
            rendition("1080p", "https://cdn.test/1080.mp4"),
            rendition("720p", "https://cdn.test/720.mp4"),
        ]
        #expect(PlaybackSourcePolicy.opening(streams).map(\.quality) == ["1080p", "720p", "2160p"])
        // The ranked list itself is unchanged, so fallback still walks up.
        #expect(PlaybackSourcePolicy.candidates(streams).map(\.quality) == ["2160p", "1080p", "720p"])
    }

    @Test("a single 2160p source is still opened")
    func openingKeepsLoneHeavyRung() {
        let streams = [rendition("2160p", "https://cdn.test/only-2160.mp4")]
        #expect(PlaybackSourcePolicy.opening(streams).map(\.quality) == ["2160p"])
    }

    @Test("an explicit resolution keeps the viewer's order")
    func openingHonoursExplicitPreference() {
        let streams = [
            rendition("2160p", "https://cdn.test/2160.mp4"),
            rendition("720p", "https://cdn.test/720.mp4"),
        ]
        #expect(
            PlaybackSourcePolicy.opening(streams, quality: .p720).map(\.quality) == ["720p", "2160p"]
        )
    }

    @Test("a 2160p preference opens the 4K rung first")
    func opens2160Preference() {
        let streams = [
            rendition("1080p", "https://cdn.test/1080.mp4"),
            rendition("2160p", "https://cdn.test/2160.mp4"),
            rendition("720p", "https://cdn.test/720.mp4"),
        ]
        #expect(VideoQualityPreference.p2160.resolution == 2160)
        #expect(
            PlaybackSourcePolicy.opening(streams, quality: .p2160).map(\.quality)
                == ["2160p", "1080p", "720p"]
        )
    }

    @Test("H.264 first outranks a higher-resolution HEVC copy")
    func h264Preference() {
        // Both decode, so Auto's resolution-led order takes the 4K copy.
        let vp9 = StreamRendition(
            quality: "4K",
            url: "https://cdn.test/4k.mp4",
            codec: "vp9"
        )
        let avc = StreamRendition(
            quality: "720p",
            url: "https://cdn.test/720.mp4",
            codec: "h264"
        )
        #expect(PlaybackSourcePolicy.preferred([vp9, avc], quality: .h264First)?.quality == "720p")
        #expect(PlaybackSourcePolicy.preferred([vp9, avc])?.quality == "4K")
    }

    @Test("a resolution preference never overshoots the wanted rung")
    func resolutionPreference() {
        let streams = [
            rendition("1080p", "https://cdn.test/1080.mp4"),
            rendition("720p", "https://cdn.test/720.mp4"),
            rendition("480p", "https://cdn.test/480.mp4"),
        ]
        #expect(PlaybackSourcePolicy.preferred(streams, quality: .p720)?.quality == "720p")
        #expect(PlaybackSourcePolicy.preferred(streams, quality: .p480)?.quality == "480p")
        #expect(PlaybackSourcePolicy.candidates(streams, quality: .p1080).map(\.quality)
            == ["1080p", "720p", "480p"])
        // A ladder with no labelled rung still has a first source; it just keeps
        // the provider order rather than inventing one.
        let unlabelled = [
            rendition("Auto", "https://cdn.test/master.m3u8"),
            rendition("Trailer", "https://cdn.test/trailer.m3u8"),
        ]
        #expect(PlaybackSourcePolicy.preferred(unlabelled, quality: .p720)?.quality == "Auto")
    }

    @Test("downloads offer direct files and skip manifests")
    func downloadOptionsKeepsDirectFiles() {
        let streams = [
            rendition("1080p", "https://cdn.test/master.m3u8"),
            rendition("720p", "https://cdn.test/episode.mp4"),
        ]
        let options = PlaybackSourcePolicy.downloadOptions(streams)
        #expect(options.choices.map(\.quality) == ["720p"])
        #expect(options.rejection == nil)
        // A direct file is queued as-is; a manifest is refused with its own name.
        #expect(PlaybackSourcePolicy.downloadRejection(streams[0])
            == "The HLS downloader is not enabled in this build.")
        #expect(PlaybackSourcePolicy.downloadRejection(streams[1]) == nil)
    }

    @Test("a manifest-only episode names the missing downloader")
    func downloadOptionsManifestOnly() {
        let options = PlaybackSourcePolicy.downloadOptions([
            rendition("Auto", "https://cdn.test/dash/index.mpd"),
        ])
        #expect(options.choices.isEmpty)
        #expect(options.rejection == "The DASH downloader is not enabled in this build.")
    }

    @Test("a web embed is a web-player limitation, not a provider failure")
    func downloadOptionsWebEmbed() {
        let web = StreamRendition(
            quality: "Auto",
            url: "https://cdn.test/embed/page",
            kind: StreamRendition.webKind
        )
        let options = PlaybackSourcePolicy.downloadOptions([web])
        #expect(options.choices.isEmpty)
        #expect(options.rejection == "StreamHype titles play in the web player and cannot be downloaded.")
    }

    @Test("an audio-only payload says there is no video")
    func downloadOptionsAudioOnly() {
        let options = PlaybackSourcePolicy.downloadOptions([
            rendition("Audio", "https://cdn.test/movie.mp4"),
        ])
        #expect(options.choices.isEmpty)
        #expect(options.rejection == "The provider offered no video for that episode.")
    }

    @Test("an empty payload says the provider returned nothing")
    func downloadOptionsEmpty() {
        let options = PlaybackSourcePolicy.downloadOptions([])
        #expect(options.choices.isEmpty)
        #expect(options.rejection == "The provider returned no playable stream for that episode.")
    }
}
