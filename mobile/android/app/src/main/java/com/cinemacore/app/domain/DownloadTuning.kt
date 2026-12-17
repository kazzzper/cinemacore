package com.cinemacore.app.domain

/**
 * Download queue limits, shared by Settings, the engine and tests.
 *
 * A low cap parks queued work instead of failing it, so every value clamps
 * instead of throwing when an old or edited settings file carries a bad number.
 */
data class DownloadTuning(
    val maxConcurrent: Int = DEFAULT_CONCURRENT,
    val connectionsPerFile: Int = DEFAULT_CONNECTIONS,
) {
    fun clamped(): DownloadTuning = DownloadTuning(
        maxConcurrent = clampConcurrent(maxConcurrent),
        connectionsPerFile = clampConnections(connectionsPerFile),
    )

    companion object {
        const val MIN_CONCURRENT = 1
        const val MAX_CONCURRENT = 10
        const val DEFAULT_CONCURRENT = 3
        const val MIN_CONNECTIONS = 1
        const val MAX_CONNECTIONS = 32
        const val DEFAULT_CONNECTIONS = 10

        fun clampConcurrent(value: Int): Int =
            value.coerceIn(MIN_CONCURRENT, MAX_CONCURRENT)

        fun clampConnections(value: Int): Int =
            value.coerceIn(MIN_CONNECTIONS, MAX_CONNECTIONS)
    }
}
