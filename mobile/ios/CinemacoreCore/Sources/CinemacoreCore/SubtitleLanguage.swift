import Foundation

/// One language the caption picker can be locked to.
///
/// The providers name languages three different ways — the gateway sends
/// `English`, the community addon sends `eng`, a downloaded track keeps
/// whatever it had upstream — so a stored preference is only useful if the
/// comparison knows all of the spellings.
public struct SubtitleLanguage: Identifiable, Hashable, Sendable {
    /// ISO-639-1, the form this app stores.
    public let code: String
    /// English name, for the picker.
    public let name: String
    /// ISO-639-2 spellings the sources emit, including the legacy ones.
    public let aliases: [String]

    public var id: String { code }

    public init(code: String, name: String, aliases: [String] = []) {
        self.code = code
        self.name = name
        self.aliases = aliases
    }
}

/// The offered caption languages, and the matching rule they share.
///
/// Deliberately a short, curated list rather than every ISO code: it is a
/// preference, not a translation database, and the addon's own codes are
/// covered by the aliases.
public enum SubtitleLanguages {
    public static let all: [SubtitleLanguage] = [
        SubtitleLanguage(code: "en", name: "English", aliases: ["eng"]),
        SubtitleLanguage(code: "hi", name: "Hindi", aliases: ["hin"]),
        SubtitleLanguage(code: "bn", name: "Bengali", aliases: ["ben"]),
        SubtitleLanguage(code: "ta", name: "Tamil", aliases: ["tam"]),
        SubtitleLanguage(code: "te", name: "Telugu", aliases: ["tel"]),
        SubtitleLanguage(code: "ml", name: "Malayalam", aliases: ["mal"]),
        SubtitleLanguage(code: "kn", name: "Kannada", aliases: ["kan"]),
        SubtitleLanguage(code: "mr", name: "Marathi", aliases: ["mar"]),
        SubtitleLanguage(code: "gu", name: "Gujarati", aliases: ["guj"]),
        SubtitleLanguage(code: "pa", name: "Punjabi", aliases: ["pan"]),
        SubtitleLanguage(code: "ur", name: "Urdu", aliases: ["urd"]),
        SubtitleLanguage(code: "ar", name: "Arabic", aliases: ["ara"]),
        SubtitleLanguage(code: "es", name: "Spanish", aliases: ["spa"]),
        SubtitleLanguage(code: "fr", name: "French", aliases: ["fre", "fra"]),
        SubtitleLanguage(code: "de", name: "German", aliases: ["ger", "deu"]),
        SubtitleLanguage(code: "pt", name: "Portuguese", aliases: ["por", "pob"]),
        SubtitleLanguage(code: "ru", name: "Russian", aliases: ["rus"]),
        SubtitleLanguage(code: "id", name: "Indonesian", aliases: ["ind", "in"]),
        SubtitleLanguage(code: "ja", name: "Japanese", aliases: ["jpn"]),
        SubtitleLanguage(code: "ko", name: "Korean", aliases: ["kor"]),
        SubtitleLanguage(code: "zh", name: "Chinese", aliases: ["chi", "zho"]),
        SubtitleLanguage(code: "tr", name: "Turkish", aliases: ["tur"]),
        SubtitleLanguage(code: "vi", name: "Vietnamese", aliases: ["vie"]),
        SubtitleLanguage(code: "th", name: "Thai", aliases: ["tha"]),
        SubtitleLanguage(code: "fil", name: "Filipino", aliases: ["tgl", "tl"]),
    ]

    public static func named(_ value: String?) -> SubtitleLanguage? {
        guard let value, !value.isEmpty else { return nil }
        return all.first { $0.code == value.lowercased() || $0.name.lowercased() == value.lowercased() }
    }

    /// Whether a track's label names `wanted` (a code, a name, or an alias).
    ///
    /// Tokenised rather than substring-matched: `Bengali` must not match `en`,
    /// and `English (US)` must.
    public static func matches(_ label: String, _ wanted: String) -> Bool {
        let language = named(wanted)
        var candidates = Set<String>()
        candidates.insert(wanted.lowercased())
        if let language {
            candidates.insert(language.code)
            candidates.insert(language.name.lowercased())
            for alias in language.aliases { candidates.insert(alias) }
        }

        let tokens = label
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        for token in tokens {
            if candidates.contains(token) { return true }
            for candidate in candidates where candidate.count >= 2 && token.count >= 2 {
                // `en`/`eng` and `english`/`eng` are the spellings that actually
                // reach here; a two-letter prefix is the match they share.
                if token.hasPrefix(candidate) || candidate.hasPrefix(token) { return true }
            }
        }
        return false
    }
}
