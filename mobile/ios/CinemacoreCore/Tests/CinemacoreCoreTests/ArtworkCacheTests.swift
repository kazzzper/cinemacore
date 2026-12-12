import Foundation
import Testing
@testable import CinemacoreCore

@Suite("Artwork cache policy")
struct ArtworkCacheTests {
    @Test("an entry is fresh up to the TTL and stale after it")
    func freshnessWindow() {
        let fetched = Date(timeIntervalSince1970: 1_000_000)
        #expect(ArtworkCachePolicy.isFresh(fetchedAt: fetched, now: fetched))
        #expect(
            ArtworkCachePolicy.isFresh(
                fetchedAt: fetched,
                now: fetched.addingTimeInterval(ArtworkCachePolicy.ttl - 1)
            )
        )
        #expect(
            !ArtworkCachePolicy.isFresh(
                fetchedAt: fetched,
                now: fetched.addingTimeInterval(ArtworkCachePolicy.ttl)
            )
        )
    }

    @Test("a timestamp in the future is not trusted forever")
    func futureStampIsStale() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let fetched = now.addingTimeInterval(60)
        #expect(!ArtworkCachePolicy.isFresh(fetchedAt: fetched, now: now))
    }

    @Test("the same URL always maps to the same short key")
    func keyIsStable() {
        let url = URL(string: "https://img.example/a/poster.jpg?w=300&sig=abc")!
        let key = ArtworkCachePolicy.key(for: url)
        #expect(key == ArtworkCachePolicy.key(for: url))
        #expect(!key.contains("/"))
        #expect(key.count <= 16)
    }

    @Test("different URLs do not collide in practice")
    func keysDiffer() {
        let a = URL(string: "https://img.example/a.jpg")!
        let b = URL(string: "https://img.example/b.jpg")!
        #expect(ArtworkCachePolicy.key(for: a) != ArtworkCachePolicy.key(for: b))
    }

    @Test("the ceiling is large enough for a rail but bounded")
    func limitsAreSane() {
        #expect(ArtworkCachePolicy.maxBytes >= 64 * 1024 * 1024)
        #expect(ArtworkCachePolicy.maxEntryBytes < ArtworkCachePolicy.maxBytes)
    }
}
