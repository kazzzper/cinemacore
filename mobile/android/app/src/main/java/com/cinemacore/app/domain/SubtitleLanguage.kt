package com.cinemacore.app.domain

/**
 * One language the caption picker can be locked to.
 *
 * The providers name languages three different ways — the gateway sends
 * `English`, the community addon sends `eng`, a downloaded track keeps whatever
 * it had upstream — so a stored preference is only useful if the comparison
 * knows all of the spellings.
 */
data class SubtitleLanguage(
    /** ISO-639-1, the form this app stores. */
    val code: String,
    /** English name, for the picker. */
    val name: String,
    /** ISO-639-2 spellings the sources emit, including the legacy ones. */
    val aliases: List<String> = emptyList(),
)

/** The offered caption languages, and the matching rule they share. */
object SubtitleLanguages {
    val all: List<SubtitleLanguage> = listOf(
        SubtitleLanguage("en", "English", listOf("eng")),
        SubtitleLanguage("hi", "Hindi", listOf("hin")),
        SubtitleLanguage("bn", "Bengali", listOf("ben")),
        SubtitleLanguage("ta", "Tamil", listOf("tam")),
        SubtitleLanguage("te", "Telugu", listOf("tel")),
        SubtitleLanguage("ml", "Malayalam", listOf("mal")),
        SubtitleLanguage("kn", "Kannada", listOf("kan")),
        SubtitleLanguage("mr", "Marathi", listOf("mar")),
        SubtitleLanguage("gu", "Gujarati", listOf("guj")),
        SubtitleLanguage("pa", "Punjabi", listOf("pan")),
        SubtitleLanguage("ur", "Urdu", listOf("urd")),
        SubtitleLanguage("ar", "Arabic", listOf("ara")),
        SubtitleLanguage("es", "Spanish", listOf("spa")),
        SubtitleLanguage("fr", "French", listOf("fre", "fra")),
        SubtitleLanguage("de", "German", listOf("ger", "deu")),
        SubtitleLanguage("pt", "Portuguese", listOf("por", "pob")),
        SubtitleLanguage("ru", "Russian", listOf("rus")),
        SubtitleLanguage("id", "Indonesian", listOf("ind", "in")),
        SubtitleLanguage("ja", "Japanese", listOf("jpn")),
        SubtitleLanguage("ko", "Korean", listOf("kor")),
        SubtitleLanguage("zh", "Chinese", listOf("chi", "zho")),
        SubtitleLanguage("tr", "Turkish", listOf("tur")),
        SubtitleLanguage("vi", "Vietnamese", listOf("vie")),
        SubtitleLanguage("th", "Thai", listOf("tha")),
        SubtitleLanguage("fil", "Filipino", listOf("tgl", "tl")),
    )

    fun named(value: String?): SubtitleLanguage? {
        if (value.isNullOrBlank()) return null
        return all.firstOrNull {
            it.code == value.lowercase() || it.name.lowercase() == value.lowercase()
        }
    }

    /**
     * Whether a track's label names [wanted] (a code, a name, or an alias).
     *
     * Tokenised rather than substring-matched: `Bengali` must not match `en`,
     * and `English (US)` must.
     */
    fun matches(label: String, wanted: String): Boolean {
        if (wanted.isBlank()) return false
        val candidates = mutableSetOf(wanted.lowercase())
        named(wanted)?.let { language ->
            candidates += language.code
            candidates += language.name.lowercase()
            candidates += language.aliases
        }
        val tokens = label.lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }
        for (token in tokens) {
            if (token in candidates) return true
            for (candidate in candidates) {
                if (candidate.length < 2 || token.length < 2) continue
                if (token.startsWith(candidate) || candidate.startsWith(token)) return true
            }
        }
        return false
    }
}
