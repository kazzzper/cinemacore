package com.cinemacore.app.domain

import java.util.Locale

/**
 * One validated provider identity region (T-066).
 *
 * Region header, `X-Client-Info.region` and `X-Client-Info.timezone` all come
 * from this one value so they cannot drift apart. Mirrors
 * `core/session/region.go`; the default stays IN.
 */
data class ProviderRegion(val code: String, val timezone: String) {
    val name: String
        get() = Locale.Builder().setRegion(code).build().getDisplayCountry(Locale.ENGLISH)
            .takeIf { it.isNotBlank() && it != code } ?: code

    companion object {
        const val DEFAULT_CODE = "IN"

        private val timezones = mapOf(
            "IN" to "Asia/Kolkata",
            "US" to "America/New_York",
            "GB" to "Europe/London",
            "CA" to "America/Toronto",
            "AU" to "Australia/Sydney",
            "AE" to "Asia/Dubai",
            "SA" to "Asia/Riyadh",
            "NG" to "Africa/Lagos",
            "BR" to "America/Sao_Paulo",
            "MX" to "America/Mexico_City",
            "DE" to "Europe/Berlin",
            "FR" to "Europe/Paris",
            "ES" to "Europe/Madrid",
            "IT" to "Europe/Rome",
            "JP" to "Asia/Tokyo",
            "KR" to "Asia/Seoul",
            "SG" to "Asia/Singapore",
            "MY" to "Asia/Kuala_Lumpur",
            "PH" to "Asia/Manila",
            "ID" to "Asia/Jakarta",
            "PK" to "Asia/Karachi",
            "BD" to "Asia/Dhaka",
            "TR" to "Europe/Istanbul",
            "ZA" to "Africa/Johannesburg",
            "KE" to "Africa/Nairobi",
            "EG" to "Africa/Cairo",
        )

        val all: List<ProviderRegion> = timezones.keys.sorted().mapNotNull { resolve(it) }

        /** Accepts ISO-3166 alpha-2; empty falls back to IN, anything else is rejected. */
        fun resolve(raw: String): ProviderRegion? {
            val trimmed = raw.trim().uppercase(Locale.ROOT)
            val code = if (trimmed.isEmpty()) DEFAULT_CODE else trimmed
            if (code.length != 2 || code.any { it !in 'A'..'Z' }) return null
            return ProviderRegion(code, timezones[code] ?: "UTC")
        }

        fun code(raw: String): String = resolve(raw)?.code ?: DEFAULT_CODE
    }
}
