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
    #expect(!ThenkiriDetector.titleMatches(postName: "Other Show", reqTitle: "Some Show"))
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
