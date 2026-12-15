import Foundation

/// One validated provider identity region (T-066).
///
/// The region header, `X-Client-Info.region` and `X-Client-Info.timezone` all
/// come from this one value so they cannot drift apart. Mirrors
/// `core/session/region.go`; the default stays IN.
public struct ProviderRegion: Sendable, Equatable, Hashable {
    public let code: String
    public let timezone: String

    public static let defaultCode = "IN"

    private static let timezones: [String: String] = [
        "IN": "Asia/Kolkata",
        "US": "America/New_York",
        "GB": "Europe/London",
        "CA": "America/Toronto",
        "AU": "Australia/Sydney",
        "AE": "Asia/Dubai",
        "SA": "Asia/Riyadh",
        "NG": "Africa/Lagos",
        "BR": "America/Sao_Paulo",
        "MX": "America/Mexico_City",
        "DE": "Europe/Berlin",
        "FR": "Europe/Paris",
        "ES": "Europe/Madrid",
        "IT": "Europe/Rome",
        "JP": "Asia/Tokyo",
        "KR": "Asia/Seoul",
        "SG": "Asia/Singapore",
        "MY": "Asia/Kuala_Lumpur",
        "PH": "Asia/Manila",
        "ID": "Asia/Jakarta",
        "PK": "Asia/Karachi",
        "BD": "Asia/Dhaka",
        "TR": "Europe/Istanbul",
        "ZA": "Africa/Johannesburg",
        "KE": "Africa/Nairobi",
        "EG": "Africa/Cairo",
    ]

    public static let all: [ProviderRegion] = timezones.keys.sorted().compactMap { resolve($0) }

    public var name: String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    /// Accepts an ISO-3166 alpha-2 code. Empty means the historical default IN;
    /// anything else invalid is rejected before it can reach the wire.
    public static func resolve(_ raw: String) -> ProviderRegion? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let code = trimmed.isEmpty ? defaultCode : trimmed
        guard code.count == 2, code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return nil
        }
        return ProviderRegion(code: code, timezone: timezones[code] ?? "UTC")
    }

    public static func code(_ raw: String) -> String {
        resolve(raw)?.code ?? defaultCode
    }
}
