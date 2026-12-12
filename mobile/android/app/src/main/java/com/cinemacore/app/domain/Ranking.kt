package com.cinemacore.app.domain

/** One chip on the ranked list. */
data class RankingCategory(
    val id: String,
    val title: String,
)

/**
 * One page of a ranked list. [category] echoes the requested chip, so a late
 * answer for another chip cannot be drawn under the current one.
 */
data class Ranking(
    val category: String,
    val categories: List<RankingCategory> = emptyList(),
    val items: List<Subject> = emptyList(),
)
