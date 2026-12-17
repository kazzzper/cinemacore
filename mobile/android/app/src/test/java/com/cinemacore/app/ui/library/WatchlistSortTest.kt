package com.cinemacore.app.ui.library

import com.cinemacore.app.domain.LibraryEntry
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.domain.WatchlistSortKey
import org.junit.Assert.assertEquals
import org.junit.Test

class WatchlistSortTest {
    private fun entry(
        id: String,
        title: String,
        year: Int? = null,
        rating: Double? = null,
        addedAt: Long = 0L,
    ) = LibraryEntry(Subject(id = id, title = title, year = year, rating = rating), addedAt)

    @Test
    fun `sorts by title case-insensitively in both directions`() {
        val entries = listOf(
            entry("1", "Bravo"),
            entry("2", "alpha"),
            entry("3", "Charlie"),
        )

        assertEquals(
            listOf("2", "1", "3"),
            sortWatchlist(entries, WatchlistSortKey.TITLE, ascending = true).map { it.subject.id },
        )
        assertEquals(
            listOf("3", "1", "2"),
            sortWatchlist(entries, WatchlistSortKey.TITLE, ascending = false).map { it.subject.id },
        )
    }

    @Test
    fun `missing year and rating sort last in both directions`() {
        val entries = listOf(
            entry("1", "Bravo", year = 2020, rating = 7.0),
            entry("2", "alpha", year = null, rating = 9.0),
            entry("3", "Charlie", year = 2010, rating = null),
        )

        assertEquals(
            listOf("3", "1", "2"),
            sortWatchlist(entries, WatchlistSortKey.YEAR, ascending = true).map { it.subject.id },
        )
        assertEquals(
            listOf("1", "3", "2"),
            sortWatchlist(entries, WatchlistSortKey.YEAR, ascending = false).map { it.subject.id },
        )
        assertEquals(
            listOf("2", "1", "3"),
            sortWatchlist(entries, WatchlistSortKey.RATING, ascending = false).map { it.subject.id },
        )
    }

    @Test
    fun `added date is the newest first default`() {
        val entries = listOf(
            entry("1", "First", addedAt = 10),
            entry("2", "Second", addedAt = 30),
            entry("3", "Third", addedAt = 20),
        )

        assertEquals(
            listOf("2", "3", "1"),
            sortWatchlist(entries, WatchlistSortKey.DATE_ADDED, ascending = false)
                .map { it.subject.id },
        )
    }
}
