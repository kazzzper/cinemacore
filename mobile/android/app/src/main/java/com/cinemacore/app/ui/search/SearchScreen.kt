package com.cinemacore.app.ui.search

import android.content.Context
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Leaderboard
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.cinemacore.app.R
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.PosterGrid
import com.cinemacore.app.ui.components.StateView
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaShape
import com.cinemacore.app.ui.theme.CinemaSpacing

@Composable
fun SearchScreen(
    app: CinemacoreViewModel,
    onOpenDetail: (Subject) -> Unit,
    onOpenRankings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val viewModel: SearchViewModel = viewModel(
        key = "search-${app.repositoryGeneration}",
        factory = SearchViewModel.factory(app.repository),
    )
    var query by rememberSaveable { mutableStateOf("") }
    val context = LocalContext.current
    var recent by remember { mutableStateOf(SearchHistory.read(context)) }
    LaunchedEffect(viewModel) { viewModel.loadTrending() }
    val keyboard = LocalSoftwareKeyboardController.current
    val focus = LocalFocusManager.current

    fun submitQuery(value: String) {
        query = value
        recent = SearchHistory.remember(context, value)
        keyboard?.hide()
        focus.clearFocus()
        viewModel.submit(value)
    }

    // A restored query belongs to the new holder after a source change, so it
    // is submitted again. A blank query clears results left by a previous tab
    // visit, which keeps the field and the grid in agreement.
    LaunchedEffect(viewModel) {
        if (query.isBlank()) viewModel.clear() else viewModel.submit(query)
    }

    Column(
        modifier = modifier
            .fillMaxSize()
    ) {
        Text(
            text = stringResource(R.string.search_title),
            style = MaterialTheme.typography.headlineMedium,
            color = CinemaColors.TextPrimary,
            modifier = Modifier.padding(
                start = CinemaSpacing.screenHorizontal,
                end = CinemaSpacing.screenHorizontal,
                top = CinemaSpacing.x4,
                bottom = CinemaSpacing.x2,
            ),
        )
        SearchField(
            query = query,
            onQueryChange = { value ->
                query = value
                if (value.isBlank()) viewModel.clear() else viewModel.queryChanged(value)
            },
            onClear = {
                query = ""
                keyboard?.hide()
                focus.clearFocus()
                viewModel.clear()
            },
            onSubmit = { submitQuery(query) },
            modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
        )
        Spacer(Modifier.height(CinemaSpacing.x3))
        Box(
            Modifier
                .weight(1f)
                .fillMaxWidth(),
        ) {
            val state = viewModel.state
            if (state == LoadState.Idle) {
                SearchIdle(
                    recents = recent,
                    trending = viewModel.hotWords,
                    onPick = ::submitQuery,
                    onOpenRankings = onOpenRankings,
                    onClear = {
                        SearchHistory.clear(context)
                        recent = emptyList()
                    },
                    modifier = Modifier.fillMaxSize(),
                )
            } else {
                StateView(
                    state = state,
                    emptyTitle = stringResource(R.string.search_empty_title),
                    emptyMessage = stringResource(R.string.search_empty_message),
                    loadingMessage = stringResource(R.string.search_loading),
                    onRetry = { viewModel.submit(query) },
                    modifier = Modifier.fillMaxSize(),
                ) { subjects ->
                    SearchResults(
                        subjects = subjects,
                        suggestions = viewModel.suggestions,
                        onSuggestion = { submitQuery(it) },
                        onOpenDetail = onOpenDetail,
                        app = app,
                    )
                }
            }
        }
    }
}

@Composable
private fun SearchField(
    query: String,
    onQueryChange: (String) -> Unit,
    onClear: () -> Unit,
    onSubmit: () -> Unit,
    modifier: Modifier = Modifier,
) {
    OutlinedTextField(
        value = query,
        onValueChange = onQueryChange,
        modifier = modifier.fillMaxWidth(),
        singleLine = true,
        placeholder = { Text(stringResource(R.string.search_field_placeholder)) },
        leadingIcon = {
            Icon(
                imageVector = Icons.Filled.Search,
                contentDescription = null,
            )
        },
        trailingIcon = {
            if (query.isNotEmpty()) {
                IconButton(onClick = onClear) {
                    Icon(
                        imageVector = Icons.Filled.Close,
                        contentDescription = stringResource(R.string.search_clear),
                    )
                }
            }
        },
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        keyboardActions = KeyboardActions(onSearch = { onSubmit() }),
        shape = RoundedCornerShape(CinemaShape.medium),
        colors = OutlinedTextFieldDefaults.colors(
            focusedTextColor = CinemaColors.TextPrimary,
            unfocusedTextColor = CinemaColors.TextPrimary,
            cursorColor = CinemaColors.Brand,
            focusedContainerColor = CinemaColors.Surface,
            unfocusedContainerColor = CinemaColors.Surface,
            focusedBorderColor = CinemaColors.Brand,
            unfocusedBorderColor = CinemaColors.Separator,
            focusedPlaceholderColor = CinemaColors.TextSecondary,
            unfocusedPlaceholderColor = CinemaColors.TextSecondary,
        ),
    )
}

/**
 * The first screen in Search is the place a viewer's last queries come back
 * to, not a blank page with a magnifying glass.
 */
@Composable
private fun SearchIdle(
    recents: List<String>,
    trending: List<String>,
    onPick: (String) -> Unit,
    onOpenRankings: () -> Unit,
    onClear: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier
            .verticalScroll(rememberScrollState())
            .padding(CinemaSpacing.x4),
    ) {
        Text(
            text = stringResource(R.string.search_idle_title),
            style = MaterialTheme.typography.headlineLarge,
            color = CinemaColors.TextPrimary,
        )
        Spacer(Modifier.height(CinemaSpacing.x2))
        Text(
            text = stringResource(R.string.search_idle_message),
            style = MaterialTheme.typography.bodyMedium,
            color = CinemaColors.TextSecondary,
        )

        // The words the source is trending are a better first tap than an empty
        // field: they are what most viewers would have typed.
        if (trending.isNotEmpty()) {
            Spacer(Modifier.height(CinemaSpacing.x6))
            Text(
                text = stringResource(R.string.search_trending),
                style = MaterialTheme.typography.titleLarge,
                color = CinemaColors.TextPrimary,
            )
            Spacer(Modifier.height(CinemaSpacing.x2))
            LazyRow(horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2)) {
                items(trending) { term -> TermChip(text = term, onClick = { onPick(term) }) }
            }
        }

        Spacer(Modifier.height(CinemaSpacing.x6))
        Surface(
            onClick = onOpenRankings,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 64.dp),
            shape = RoundedCornerShape(CinemaShape.medium),
            color = CinemaColors.SurfaceElevated,
        ) {
            Row(
                modifier = Modifier.padding(CinemaSpacing.x4),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
            ) {
                Icon(
                    imageVector = Icons.Filled.Leaderboard,
                    contentDescription = null,
                    tint = CinemaColors.Brand,
                )
                Column(Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.ranking_entry_title),
                        style = MaterialTheme.typography.titleSmall,
                        color = CinemaColors.TextPrimary,
                    )
                    Text(
                        text = stringResource(R.string.ranking_entry_message),
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
                Icon(
                    imageVector = Icons.Filled.ChevronRight,
                    contentDescription = null,
                    tint = CinemaColors.TextSecondary,
                )
            }
        }

        if (recents.isNotEmpty()) {
            Spacer(Modifier.height(CinemaSpacing.x6))
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = stringResource(R.string.search_recent),
                    style = MaterialTheme.typography.titleLarge,
                    color = CinemaColors.TextPrimary,
                )
                TextButton(onClick = onClear) {
                    Text(
                        text = stringResource(R.string.search_clear_all),
                        color = CinemaColors.TextSecondary,
                    )
                }
            }
            Spacer(Modifier.height(CinemaSpacing.x2))
            LazyRow(horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2)) {
                items(recents) { term -> TermChip(text = term, onClick = { onPick(term) }) }
            }
        }
    }
}

/** Recent searches are device-local: the catalogue never needs to see them. */
/** One tappable search term; recents and trending share the shape. */
@Composable
private fun TermChip(text: String, onClick: () -> Unit) {
    Surface(
        onClick = onClick,
        modifier = Modifier
            .heightIn(min = 48.dp)
            .widthIn(max = 280.dp),
        shape = CircleShape,
        color = androidx.compose.ui.graphics.Color.Transparent,
        contentColor = CinemaColors.TextSecondary,
        border = BorderStroke(1.dp, CinemaColors.Separator),
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.labelMedium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(
                horizontal = CinemaSpacing.x3,
                vertical = CinemaSpacing.x2,
            ),
        )
    }
}

internal object SearchHistory {
    private const val PREFS = "cinemacore.search"
    private const val KEY = "recent"
    private const val LIMIT = 8

    fun read(context: Context): List<String> =
        prefs(context).getString(KEY, null)
            ?.split('\n')
            ?.map(String::trim)
            ?.filter { it.isNotEmpty() }
            ?: emptyList()

    fun remember(context: Context, term: String): List<String> {
        val value = term.trim()
        if (value.isEmpty()) return read(context)
        val list = (listOf(value) + read(context).filterNot { it.equals(value, ignoreCase = true) })
            .take(LIMIT)
        prefs(context).edit().putString(KEY, list.joinToString("\n")).apply()
        return list
    }

    /** Drops the stored queries; Settings is the only other caller. */
    fun clear(context: Context) {
        prefs(context).edit().remove(KEY).apply()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

@Composable
private fun SearchResults(
    subjects: List<Subject>,
    suggestions: List<String>,
    onSuggestion: (String) -> Unit,
    onOpenDetail: (Subject) -> Unit,
    app: CinemacoreViewModel,
) {
    Column(Modifier.fillMaxSize()) {
        if (suggestions.isNotEmpty()) {
            LazyRow(
                contentPadding = PaddingValues(
                    horizontal = CinemaSpacing.screenHorizontal,
                    vertical = CinemaSpacing.x2,
                ),
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                itemsIndexed(
                    items = suggestions,
                    key = { index, suggestion -> "suggestion-$index-$suggestion" },
                ) { _, suggestion ->
                    Surface(
                        onClick = { onSuggestion(suggestion) },
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .widthIn(max = 280.dp),
                        shape = CircleShape,
                        color = CinemaColors.SurfaceElevated,
                        contentColor = CinemaColors.TextSecondary,
                    ) {
                        Text(
                            text = suggestion,
                            style = MaterialTheme.typography.labelMedium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(
                                horizontal = CinemaSpacing.x3,
                                vertical = CinemaSpacing.x2,
                            ),
                        )
                    }
                }
            }
        }
        if (app.settings.resourceDetectorsEnabled) {
            com.cinemacore.app.ui.downloads.SearchDownloadsBlock(
                app = app,
                subjects = subjects,
            )
        }
        PosterGrid(
            subjects = subjects,
            onSubjectClick = onOpenDetail,
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
        )
    }
}
