package com.cinemacore.app.ui.ranking

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.cinemacore.app.domain.CatalogRepository
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.Ranking
import com.cinemacore.app.domain.RankingCategory
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * Ranked list state.
 *
 * A chip tap replaces the in-flight request, and the answer that request would
 * have produced is discarded: chips are answered out of order on a slow
 * network, and a page for a chip the viewer already left must not appear under
 * the new one.
 */
class RankingViewModel(private val repository: CatalogRepository) : ViewModel() {
    var state: LoadState<Ranking> by mutableStateOf(LoadState.Idle)
        private set

    var categories: List<RankingCategory> by mutableStateOf(emptyList())
        private set

    var selected: String by mutableStateOf("")
        private set

    private var job: Job? = null

    fun load() = reload(selected)

    fun select(category: String) {
        if (category == selected) return
        selected = category
        reload(category)
    }

    private fun reload(category: String) {
        job?.cancel()
        job = viewModelScope.launch {
            state = LoadState.Loading
            try {
                val page = repository.rankings(category = category, page = 1)
                if (page.categories.isNotEmpty()) categories = page.categories
                // The first answer names the source's default chip.
                if (selected.isEmpty()) selected = page.category
                state = if (page.items.isEmpty()) LoadState.Empty else LoadState.Loaded(page)
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: CinemacoreError) {
                state = LoadState.Failed(error)
            }
        }
    }

    companion object {
        fun factory(repository: CatalogRepository): ViewModelProvider.Factory =
            object : ViewModelProvider.Factory {
                @Suppress("UNCHECKED_CAST")
                override fun <T : ViewModel> create(modelClass: Class<T>): T =
                    RankingViewModel(repository) as T
            }
    }
}
