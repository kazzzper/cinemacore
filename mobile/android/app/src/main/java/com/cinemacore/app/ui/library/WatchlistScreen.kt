package com.cinemacore.app.ui.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Sort
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Label
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.cinemacore.app.R
import com.cinemacore.app.domain.LibraryEntry
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.domain.WatchlistSortKey
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.Chip
import com.cinemacore.app.ui.components.EditorialEmptyPanel
import com.cinemacore.app.ui.components.NoticeBanner
import com.cinemacore.app.ui.components.PosterGrid
import com.cinemacore.app.ui.components.RemoteImage
import com.cinemacore.app.ui.components.SectionTitle
import com.cinemacore.app.ui.components.StateView
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.launch

/**
 * Personalized Watchlist: search within saved titles, filter by type or
 * custom collections, create lists, and arrange titles in custom order.
 */
@Suppress("UNUSED_PARAMETER")
@Composable
fun WatchlistScreen(
    app: CinemacoreViewModel,
    onOpenDetail: (Subject) -> Unit,
    onPlay: (PlaybackRequest) -> Unit,
    modifier: Modifier = Modifier,
) {
    val model = remember(app) { WatchlistViewModel(app) }
    val state = model.entriesState
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var selectedCategory by rememberSaveable { mutableStateOf("All") }
    var isArranging by rememberSaveable { mutableStateOf(false) }
    var confirmsClear by rememberSaveable { mutableStateOf(false) }
    var showNewCategory by rememberSaveable { mutableStateOf(false) }
    var newCategoryDraft by rememberSaveable { mutableStateOf("") }
    var sortExpanded by remember { mutableStateOf(false) }

    Column(modifier = modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(
                    horizontal = CinemaSpacing.screenHorizontal,
                    vertical = CinemaSpacing.x3,
                ),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SectionTitle(stringResource(R.string.library_watchlist_title))
            Spacer(Modifier.weight(1f))
            TextButton(
                onClick = { isArranging = !isArranging },
                enabled = app.library.watchlist.isNotEmpty(),
            ) {
                Text(if (isArranging) "Done" else "Arrange")
            }
            Box {
                IconButton(onClick = { sortExpanded = true }) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.Sort,
                        contentDescription = stringResource(R.string.library_watchlist_sort),
                        tint = CinemaColors.TextPrimary,
                    )
                }
                DropdownMenu(
                    expanded = sortExpanded,
                    onDismissRequest = { sortExpanded = false },
                ) {
                    WatchlistSortKey.entries.forEach { key ->
                        DropdownMenuItem(
                            text = { Text(key.label) },
                            onClick = {
                                sortExpanded = false
                                scope.launch {
                                    app.updateSettings { it.copy(watchlistSortKey = key) }
                                }
                            },
                        )
                    }
                    HorizontalDivider()
                    val ascending = app.settings.watchlistSortAscending
                    DropdownMenuItem(
                        text = {
                            Text(
                                stringResource(
                                    if (ascending) {
                                        R.string.library_watchlist_sort_descending
                                    } else {
                                        R.string.library_watchlist_sort_ascending
                                    },
                                ),
                            )
                        },
                        onClick = {
                            sortExpanded = false
                            scope.launch {
                                app.updateSettings {
                                    it.copy(watchlistSortAscending = !ascending)
                                }
                            }
                        },
                    )
                }
            }
            TextButton(
                onClick = { confirmsClear = true },
                enabled = app.library.watchlist.isNotEmpty(),
            ) {
                Text(stringResource(R.string.action_clear))
            }
        }
        if (model.writeFailed) {
            NoticeBanner(text = stringResource(R.string.library_write_failed))
        }
        StateView(
            state = state,
            emptyTitle = stringResource(R.string.library_watchlist_empty_title),
            emptyMessage = stringResource(R.string.library_watchlist_empty_message),
            modifier = Modifier.fillMaxSize(),
        ) { entries ->
            val allCategories = remember(entries, app.settings.watchlistCategories) {
                val base = listOf("All", "Movies", "Series")
                val custom = app.settings.watchlistCategories
                val extra = entries.mapNotNull { it.category }.filter { it !in custom }.distinct().sorted()
                base + custom + extra
            }
            val visible = remember(entries, selectedCategory, searchQuery) {
                val q = searchQuery.trim()
                entries.filter { entry ->
                    val matchesCategory = when (selectedCategory) {
                        "All" -> true
                        "Movies" -> entry.subject.kind != "series"
                        "Series" -> entry.subject.kind == "series"
                        else -> entry.category == selectedCategory
                    }
                    val matchesQuery = q.isEmpty() || entry.subject.title.contains(q, ignoreCase = true)
                    matchesCategory && matchesQuery
                }
            }

            Column(Modifier.fillMaxSize()) {
                OutlinedTextField(
                    value = searchQuery,
                    onValueChange = { searchQuery = it },
                    placeholder = { Text("Search watchlist") },
                    singleLine = true,
                    leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) },
                    trailingIcon = {
                        if (searchQuery.isNotEmpty()) {
                            IconButton(onClick = {
                                searchQuery = ""
                                focus.clearFocus()
                            }) {
                                Icon(Icons.Filled.Close, contentDescription = "Clear")
                            }
                        }
                    },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = CinemaSpacing.screenHorizontal),
                )
                LazyRow(
                    contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(allCategories, key = { it }) { cat ->
                        Box(
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .clickable { selectedCategory = cat },
                            contentAlignment = Alignment.Center,
                        ) {
                            Chip(text = cat, prominent = selectedCategory == cat)
                        }
                    }
                    item(key = "add-category") {
                        Box(
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .clickable {
                                    newCategoryDraft = ""
                                    showNewCategory = true
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Chip(text = "+ List", prominent = false)
                        }
                    }
                }
                if (visible.isEmpty()) {
                    EditorialEmptyPanel(
                        title = "No matching titles",
                        message = "Try another search term or switch watchlist category.",
                        icon = Icons.Filled.Search,
                    ) {
                        TextButton(onClick = {
                            searchQuery = ""
                            selectedCategory = "All"
                        }) { Text("Show All") }
                    }
                } else if (isArranging) {
                    LazyColumn(
                        contentPadding = PaddingValues(
                            horizontal = CinemaSpacing.screenHorizontal,
                            vertical = CinemaSpacing.x2,
                        ),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        items(visible, key = { it.subject.id }) { entry ->
                            ArrangeWatchlistRow(
                                entry = entry,
                                categories = app.settings.watchlistCategories,
                                onMoveUp = { scope.launch { model.moveItem(entry.subject.id, -1) } },
                                onMoveDown = { scope.launch { model.moveItem(entry.subject.id, 1) } },
                                onSelectCategory = { cat ->
                                    scope.launch { model.setCategory(entry.subject.id, cat) }
                                },
                                onRemove = { scope.launch { model.remove(entry.subject.id) } },
                            )
                        }
                    }
                } else {
                    PosterGrid(
                        subjects = visible.map { it.subject },
                        onSubjectClick = onOpenDetail,
                        onRemove = { subject -> scope.launch { model.remove(subject.id) } },
                    )
                }
            }
        }
    }

    if (showNewCategory) {
        AlertDialog(
            onDismissRequest = { showNewCategory = false },
            title = { Text("New Watchlist Category") },
            text = {
                OutlinedTextField(
                    value = newCategoryDraft,
                    onValueChange = { newCategoryDraft = it },
                    placeholder = { Text("e.g. Weekend, Sci-Fi") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val trimmed = newCategoryDraft.trim()
                        if (trimmed.isNotEmpty()) {
                            scope.launch {
                                app.updateSettings { s ->
                                    if (trimmed !in s.watchlistCategories) {
                                        s.copy(watchlistCategories = s.watchlistCategories + trimmed)
                                    } else {
                                        s
                                    }
                                }
                                selectedCategory = trimmed
                            }
                        }
                        showNewCategory = false
                    },
                ) { Text("Add") }
            },
            dismissButton = {
                TextButton(onClick = { showNewCategory = false }) {
                    Text(stringResource(R.string.action_cancel))
                }
            },
        )
    }

    if (confirmsClear) {
        AlertDialog(
            onDismissRequest = { confirmsClear = false },
            title = { Text(stringResource(R.string.library_watchlist_clear_title)) },
            text = { Text(stringResource(R.string.library_watchlist_clear_message)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmsClear = false
                        scope.launch { model.clear() }
                    },
                ) {
                    Text(stringResource(R.string.action_clear))
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmsClear = false }) {
                    Text(stringResource(R.string.action_cancel))
                }
            },
        )
    }
}

@Composable
private fun ArrangeWatchlistRow(
    entry: LibraryEntry,
    categories: List<String>,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    onSelectCategory: (String?) -> Unit,
    onRemove: () -> Unit,
) {
    var tagMenu by remember { mutableStateOf(false) }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(CinemaColors.Surface)
            .padding(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RemoteImage(
            url = entry.subject.poster,
            contentDescription = entry.subject.title,
            modifier = Modifier
                .width(44.dp)
                .aspectRatio(2f / 3f)
                .clip(RoundedCornerShape(6.dp)),
        )
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = entry.subject.title,
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = entry.category ?: if (entry.subject.kind == "series") "Series" else "Movie",
                style = MaterialTheme.typography.bodySmall,
                color = CinemaColors.TextSecondary,
            )
        }
        Box {
            IconButton(onClick = { tagMenu = true }) {
                Icon(Icons.Filled.Label, contentDescription = "Category", tint = CinemaColors.Brand)
            }
            DropdownMenu(expanded = tagMenu, onDismissRequest = { tagMenu = false }) {
                DropdownMenuItem(
                    text = { Text("None") },
                    onClick = {
                        tagMenu = false
                        onSelectCategory(null)
                    },
                )
                categories.forEach { cat ->
                    DropdownMenuItem(
                        text = { Text(cat) },
                        onClick = {
                            tagMenu = false
                            onSelectCategory(cat)
                        },
                    )
                }
            }
        }
        IconButton(onClick = onMoveUp) {
            Icon(Icons.Filled.ArrowUpward, contentDescription = "Move up", tint = CinemaColors.TextPrimary)
        }
        IconButton(onClick = onMoveDown) {
            Icon(Icons.Filled.ArrowDownward, contentDescription = "Move down", tint = CinemaColors.TextPrimary)
        }
        IconButton(onClick = onRemove) {
            Icon(Icons.Filled.Delete, contentDescription = "Remove", tint = CinemaColors.TextSecondary)
        }
    }
}
