import Foundation

/// When cached artwork may be served without asking the CDN again.
///
/// One policy for both apps, so "stale" means the same thing on either surface
/// and a rail behaves the same way on a phone and a tablet.
public enum ArtworkCachePolicy {
    /// A poster is cosmetic. A week stops a rail from re-downloading itself on
    /// every launch and still lets re-cut art appear; a shorter window mostly
    /// buys traffic.
    public static let ttl: TimeInterval = 7 * 24 * 60 * 60

    /// Bytes the cache may hold before the oldest entries are evicted.
    public static let maxBytes: Int = 256 * 1024 * 1024

    /// A single poster larger than this is treated as an error, not cached: the
    /// app would rather re-fetch a mistake than keep it for a week.
    public static let maxEntryBytes: Int = 8 * 1024 * 1024

    /// Whether an entry fetched at `fetchedAt` may still be served at `now`.
    ///
    /// A stamp in the future (a clock change) is not trusted, so the entry is
    /// re-fetched rather than served forever.
    public static func isFresh(fetchedAt: Date, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(fetchedAt)
        return age >= 0 && age < ttl
    }

    /// A stable, short filename for a URL.
    ///
    /// FNV-1a rather than `Hasher`: the key must survive a relaunch, and the
    /// URL must not leak into a path (it can contain slashes and a query).
    public static func key(for url: URL) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}
