package com.cinemacore.app.ui.downloads

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import com.cinemacore.app.domain.DownloadItem
import com.cinemacore.app.domain.DownloadStatus
import com.cinemacore.app.domain.ProgressivePlayback
import com.cinemacore.app.ui.CinemacoreViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Which running downloads have a committed prefix a player can open.
 *
 * The check reads the growing file, so it runs off the main thread whenever the
 * queue publishes new progress.
 */
@Composable
internal fun rememberProgressiveReady(
    app: CinemacoreViewModel,
    items: List<DownloadItem>,
): Set<String> {
    val ready by produceState(initialValue = emptySet(), items) {
        value = withContext(Dispatchers.IO) {
            items.asSequence()
                .filter { it.status == DownloadStatus.DOWNLOADING && it.container.isDirectDownload }
                .filter { item -> ProgressivePlayback.isReady(app.partFileFor(item)) }
                .map { it.id }
                .toSet()
        }
    }
    return ready
}
