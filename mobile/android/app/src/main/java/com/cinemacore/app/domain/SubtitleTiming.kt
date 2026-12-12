package com.cinemacore.app.domain

import kotlinx.serialization.Serializable

/**
 * A viewer's correction for a caption track that is out of step with the picture.
 *
 * [offset] moves the whole track, which fixes a file cut for a different
 * introduction. [rate] stretches it, which is the only thing that fixes the
 * progressive drift of a track matched to a different release.
 *
 * The mapping answers "which moment of the subtitle document belongs at this
 * moment of the film", so the parser stays untimed and every source — provider,
 * community, downloaded — is corrected by the same arithmetic.
 */
@Serializable
data class SubtitleTiming(
    /** Seconds; positive shows the caption later. */
    val offset: Double = 0.0,
    /** 1 is untimed; above 1 slows a track that runs ahead of the picture. */
    val rate: Double = 1.0,
) {
    val isIdentity: Boolean
        get() = kotlin.math.abs(offset) < 0.05 && kotlin.math.abs(rate - 1) < 0.0005

    /** The subtitle-document time that belongs at a media position. */
    fun subtitleTime(position: Double): Double = (position - offset) / rate

    /** How far the caption on screen is from where it belongs. */
    fun delay(position: Double): Double = position - subtitleTime(position)

    fun clamped(): SubtitleTiming = copy(
        offset = offset.coerceIn(-OFFSET_LIMIT, OFFSET_LIMIT),
        rate = rate.coerceIn(RATE_MIN, RATE_MAX),
    )

    companion object {
        val IDENTITY = SubtitleTiming()

        /** The nudge a single tap makes. */
        const val STEP = 0.1

        /** Bounds a corrupt document or an over-eager tap cannot escape. */
        const val OFFSET_LIMIT = 30.0
        const val RATE_MIN = 0.90
        const val RATE_MAX = 1.10

        /** Two samples closer than this cannot separate drift from rounding. */
        const val MINIMUM_CALIBRATION_SPAN = 60.0

        /**
         * The timing that reproduces two observed delays.
         *
         * Solving `s = (m - offset) / rate` for two `(position, delay)` pairs
         * gives `rate = span / (span - drift)`; a constant delay reduces to
         * `rate = 1` with `offset = delay`, so one nudge cannot produce a drift
         * correction by accident.
         */
        fun calibrated(
            positionA: Double,
            delayA: Double,
            positionB: Double,
            delayB: Double,
        ): SubtitleTiming? {
            val span = positionB - positionA
            if (span < MINIMUM_CALIBRATION_SPAN) return null
            val drift = delayB - delayA
            val scaled = span - drift
            if (scaled <= 0) return null
            val rate = span / scaled
            val offset = positionA - rate * (positionA - delayA)
            val timing = SubtitleTiming(offset = offset, rate = rate).clamped()
            return timing.takeUnless { it.isIdentity }
        }

        /** One correction per title, language and source. */
        fun key(subjectId: String, language: String, provider: SubtitleProvider): String =
            "$subjectId|${language.trim().lowercase()}|${provider.name.lowercase()}"
    }
}
