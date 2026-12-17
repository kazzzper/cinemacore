package com.cinemacore.app.ui.library

import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.cinemacore.app.domain.LibraryData
import com.cinemacore.app.domain.LibraryEntry
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.ResumePoint
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.domain.WatchlistSortKey
import com.cinemacore.app.ui.CinemacoreViewModel
import java.util.Locale
import kotlinx.coroutines.CancellationException

/**
 * Screen state holders for the two local-library surfaces.
 *
 * The store is read from disk synchronously when the container is built, so
 * there is no request to await: state maps straight to Empty/Loaded. A `Failed`
 * state would therefore only ever be invented; the only real failure is a
 * write, which is reported without hiding the rows already on screen.
 *
 * Writes delegate to [CinemacoreViewModel], which owns the single persistence
 * path, so these holders never duplicate store logic.
 */
class WatchlistViewModel(private val app: CinemacoreViewModel) {
    var writeFailed by mutableStateOf(false)
        private set

    val state: LoadState<List<Subject>> by derivedStateOf {
        watchlistState(
            app.library,
            app.settings.watchlistSortKey,
            app.settings.watchlistSortAscending,
        )
    }

    val entriesState: LoadState<List<LibraryEntry>> by derivedStateOf {
        val entries = app.library.watchlist
        if (entries.isEmpty()) {
            LoadState.Empty
        } else {
            LoadState.Loaded(
                sortWatchlist(
                    entries,
                    app.settings.watchlistSortKey,
                    app.settings.watchlistSortAscending,
                ),
            )
        }
    }

    suspend fun remove(subjectId: String) = write { app.removeFromWatchlist(subjectId) }

    suspend fun setCategory(subjectId: String, category: String?) =
        write { app.setWatchlistCategory(subjectId, category) }

    suspend fun moveItem(subjectId: String, delta: Int) =
        write { app.moveWatchlistItem(subjectId, delta) }

    suspend fun clear() = write { app.clearWatchlist() }

    private suspend fun write(block: suspend () -> Unit) {
        try {
            block()
            writeFailed = false
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            writeFailed = true
        }
    }
}

class HistoryViewModel(private val app: CinemacoreViewModel) {
    var writeFailed by mutableStateOf(false)
        private set

    val state: LoadState<List<ResumePoint>> by derivedStateOf { historyState(app.library) }

    suspend fun remove(key: String) = write { app.removeHistory(key) }

    suspend fun clear() = write { app.clearHistory() }

    private suspend fun write(block: suspend () -> Unit) {
        try {
            block()
            writeFailed = false
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            writeFailed = true
        }
    }
}

internal fun watchlistState(
    library: LibraryData,
    sortKey: WatchlistSortKey = WatchlistSortKey.DATE_ADDED,
    ascending: Boolean = false,
): LoadState<List<Subject>> {
    val entries = library.watchlist
    val subjects = sortWatchlist(entries, sortKey, ascending).map { it.subject }
    return if (subjects.isEmpty()) LoadState.Empty else LoadState.Loaded(subjects)
}

/**
 * Total ordering for the watchlist. Missing year or rating always sort last,
 * and equal keys fall back to title then id so the order stays stable.
 */
internal fun sortWatchlist(
    entries: List<LibraryEntry>,
    key: WatchlistSortKey,
    ascending: Boolean,
): List<LibraryEntry> = entries.sortedWith { lhs, rhs ->
    when (key) {
        WatchlistSortKey.CUSTOM -> {
            val left = lhs.orderIndex ?: Int.MAX_VALUE
            val right = rhs.orderIndex ?: Int.MAX_VALUE
            if (left != right) return@sortedWith left.compareTo(right)
            val added = rhs.addedAt.compareTo(lhs.addedAt)
            if (added != 0) return@sortedWith added
        }

        WatchlistSortKey.DATE_ADDED -> {
            val order = lhs.addedAt.compareTo(rhs.addedAt)
            if (order != 0) return@sortedWith if (ascending) order else -order
        }

        WatchlistSortKey.TITLE -> {
            val order = lhs.subject.title.compareTo(rhs.subject.title, ignoreCase = true)
            if (order != 0) return@sortedWith if (ascending) order else -order
        }

        WatchlistSortKey.YEAR -> {
            val left = lhs.subject.year
            val right = rhs.subject.year
            if (left == null && right != null) return@sortedWith 1
            if (left != null && right == null) return@sortedWith -1
            if (left != null && right != null && left != right) {
                return@sortedWith if (ascending) left.compareTo(right) else right.compareTo(left)
            }
        }

        WatchlistSortKey.RATING -> {
            val left = lhs.subject.rating
            val right = rhs.subject.rating
            if (left == null && right != null) return@sortedWith 1
            if (left != null && right == null) return@sortedWith -1
            if (left != null && right != null && left != right) {
                return@sortedWith if (ascending) left.compareTo(right) else right.compareTo(left)
            }
        }
    }
    val title = lhs.subject.title.compareTo(rhs.subject.title, ignoreCase = true)
    if (title != 0) title else lhs.subject.id.compareTo(rhs.subject.id)
}

internal fun historyState(library: LibraryData): LoadState<List<ResumePoint>> =
    if (library.history.isEmpty()) LoadState.Empty else LoadState.Loaded(library.history)

/** Compact playback position for the resume line: `12:34` or `1:02:03`. */
internal fun formatTimecode(milliseconds: Long): String {
    val totalSeconds = milliseconds.coerceAtLeast(0) / 1_000
    val hours = totalSeconds / 3_600
    val minutes = (totalSeconds % 3_600) / 60
    val seconds = totalSeconds % 60
    return if (hours > 0) {
        String.format(Locale.US, "%d:%02d:%02d", hours, minutes, seconds)
    } else {
        String.format(Locale.US, "%d:%02d", minutes, seconds)
    }
}

/**
 * Whole minutes left, rounded up so a resume with a few seconds remaining reads
 * "1 min left" rather than "0 min left".
 */
internal fun remainingMinutes(point: ResumePoint): Int {
    val left = (point.durationMs - point.positionMs).coerceAtLeast(0)
    return ((left + 59_999) / 60_000).toInt()
}
