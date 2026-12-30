import Foundation
import Testing
@testable import CinemacoreCore

private let page = #"""
<html><body>
  <a href="https://downloadwella.com/c1/Some.Show.S01E01.720p.mkv.html?token=abc#top">1</a>
  <a href="https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html">2</a>
  <a href="https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html">duplicate</a>
  <a href="https://downloadwella.com/other/page">not a gate</a>
  <a href="https://example.com/c1/file.html">other host</a>
</body></html>
"""#

@Test func thenkiriGateLinksKeepOnlyDownloadWellaPages() {
    let links = ThenkiriDetector.gateLinks(in: page)
    #expect(links == [
        "https://downloadwella.com/c1/Some.Show.S01E01.720p.mkv.html",
        "https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html",
    ])
}

@Test func thenkiriTitleMatchesIgnoresReleaseNoise() {
    #expect(ThenkiriDetector.titleMatches(postName: "Some Show Season 1", reqTitle: "Some Show"))
    #expect(ThenkiriDetector.titleMatches(postName: "Some Show", reqTitle: "some show"))
    #expect(ThenkiriDetector.titleMatches(postName: "VisionQuest S01 (Complete)", reqTitle: "Vision Quest"))
    #expect(!ThenkiriDetector.titleMatches(postName: "Other Show", reqTitle: "Some Show"))
}

@Test func thenkiriQualityFallsBackToSourceOrContainer() {
    #expect(ThenkiriDetector.quality(for: "Some.Show.S01E01.1080p.WEB-DL.mkv") == "1080p")
    #expect(ThenkiriDetector.quality(for: "Movie.2026.WEBRip.mkv") == "WEBRip")
    #expect(ThenkiriDetector.quality(for: "VisionQuest.S01E01.(NKIRI.COM).mkv") == "MKV")
    #expect(ThenkiriDetector.quality(for: "clip") == nil)
}

@Test func thenkiriSearchQueriesStripDubTagsAndPreferYear() {
    #expect(ThenkiriDetector.titleMatches(postName: "VisionQuest", reqTitle: "VisionQuest [Hindi]"))
    #expect(
        ThenkiriDetector.searchQueries(title: "VisionQuest [Hindi]", year: 2026, season: 0, episode: 0)
            == ["VisionQuest 2026", "VisionQuest"]
    )
    #expect(
        ThenkiriDetector.searchQueries(title: "Some Show [English]", year: 0, season: 2, episode: 0)
            == ["Some Show Season 2", "Some Show"]
    )
}

@Test func thenkiriApostrophesAndPostSeason() {
    #expect(ThenkiriDetector.searchQueries(title: "You Can’t Leave", year: 2026, season: 0, episode: 0)
        == ["You Cant Leave 2026", "You Cant Leave"])
    #expect(ThenkiriDetector.titleMatches(
        postName: "True to the Game: Quadir’s Redemption",
        reqTitle: "True to the Game: Quadirs Redemption"
    ))
    #expect(ThenkiriDetector.postSeason("On Your Ground S02 (Episode 1 & 2 Added) | Korean Drama") == 2)
    #expect(ThenkiriDetector.postSeason("Some Show Season 1 (2026) | Download") == 1)
    let wetafiles = ThenkiriDetector.gateLinks(in: #"<a href="https://wetafiles.com/code/Show.S01E01.mkv.html">x</a>"#)
    #expect(wetafiles == ["https://wetafiles.com/code/Show.S01E01.mkv.html"])
}

@Test func thenkiriSplitPostTitleAndEpisodeMarker() {
    let (name, year) = ThenkiriDetector.splitPostTitle("Some Show (2026) | Download Complete")
    #expect(name == "Some Show")
    #expect(year == 2026)

    let (season, episode, hasEp) = ThenkiriDetector.parseEpisode("Some.Show.S01E02.1080p.mkv")
    #expect(season == 1)
    #expect(episode == 2)
    #expect(hasEp)

    let (noSeason, noEpisode, missing) = ThenkiriDetector.parseEpisode("Some.Show.1080p.mkv")
    #expect(noSeason == 0 && noEpisode == 0 && !missing)
}
