import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../core/sidecar_service.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.services,
    this.focusNode,
  });

  final AppServices services;
  final FocusNode? focusNode;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  List<Subject> _results = const [];
  List<String> _trending = const [];
  bool _loading = false;
  bool _hasSearched = false;
  String? _error;
  String _lastQuery = '';
  SidecarStatus? _lastSidecarStatus;

  @override
  void initState() {
    super.initState();
    _lastSidecarStatus = widget.services.sidecar.status;
    widget.services.sidecar.addListener(_onSidecarChanged);
    if (_lastSidecarStatus == SidecarStatus.running ||
        _lastSidecarStatus == SidecarStatus.unavailable) {
      _loadTrending();
    }
  }

  @override
  void dispose() {
    widget.services.sidecar.removeListener(_onSidecarChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onSidecarChanged() {
    final next = widget.services.sidecar.status;
    if (next == _lastSidecarStatus) return;
    _lastSidecarStatus = next;
    if (next == SidecarStatus.running && _trending.isEmpty) {
      // Let the caller apply the sidecar's base URI first.
      Timer.run(() {
        if (mounted) _loadTrending();
      });
    }
  }

  Future<void> _loadTrending() async {
    try {
      final words = await widget.services.api.trending();
      if (mounted) setState(() => _trending = words);
    } catch (_) {
      // Trending is optional; an empty list hides the block.
    }
  }

  Future<void> _search(String raw) async {
    final query = raw.trim();
    if (query.isEmpty) return;
    _controller.text = query;
    widget.services.settings.addRecentSearch(query);
    setState(() {
      _loading = true;
      _error = null;
      _hasSearched = true;
      _lastQuery = query;
    });
    try {
      final items = await widget.services.api.search(query);
      if (!mounted) return;
      setState(() {
        _results = items;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Search could not be completed. Try again.';
        _loading = false;
      });
    }
  }

  void _clear() {
    _controller.clear();
    setState(() {
      _results = const [];
      _hasSearched = false;
      _error = null;
      _loading = false;
      _lastQuery = '';
    });
  }

  void _openDetail(Subject subject) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailScreen(services: widget.services, subject: subject),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = LayoutMetrics(constraints.maxWidth);
        final recent = widget.services.settings.recentSearches;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(metrics.gutter, 8, metrics.gutter, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: TextField(
                  controller: _controller,
                  focusNode: widget.focusNode,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _search,
                  onChanged: (value) {
                    if (value.isEmpty && _hasSearched) _clear();
                  },
                  decoration: InputDecoration(
                    hintText: 'Search films, series, people…',
                    prefixIcon: const Icon(LucideIcons.search),
                    suffixIcon: _controller.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear',
                            onPressed: _clear,
                            icon: const Icon(LucideIcons.x),
                          )
                        : null,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? StateMessage(
                          icon: LucideIcons.wifiOff,
                          title: 'Search failed',
                          message: _error!,
                          actionLabel: 'Retry',
                          onAction: () => _search(_lastQuery),
                        )
                      : _hasSearched
                          ? _ResultsGrid(
                              items: _results,
                              query: _lastQuery,
                              metrics: metrics,
                              onTap: _openDetail,
                            )
                          : _BrowseHints(
                              metrics: metrics,
                              recent: recent,
                              trending: _trending,
                              onPick: _search,
                              onClearRecent: () {
                                widget.services.settings.clearRecentSearches();
                                setState(() {});
                              },
                            ),
            ),
          ],
        );
      },
    );
  }
}

class _ResultsGrid extends StatelessWidget {
  const _ResultsGrid({
    required this.items,
    required this.query,
    required this.metrics,
    required this.onTap,
  });

  final List<Subject> items;
  final String query;
  final LayoutMetrics metrics;
  final ValueChanged<Subject> onTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return StateMessage(
        icon: LucideIcons.searchX,
        title: 'No results for “$query”',
        message: 'Check the spelling or try a shorter title.',
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - metrics.gutter * 2;
        final columns = metrics.gridColumns(available);
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(metrics.gutter, 4, metrics.gutter, 40),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 20,
            crossAxisSpacing: 14,
            childAspectRatio: metrics.posterWidth / (metrics.posterHeight + 54),
          ),
          itemCount: items.length,
          itemBuilder: (context, index) => CinemaPosterCard(
            subject: items[index],
            width: metrics.posterWidth,
            onTap: () => onTap(items[index]),
          ),
        );
      },
    );
  }
}

class _BrowseHints extends StatelessWidget {
  const _BrowseHints({
    required this.metrics,
    required this.recent,
    required this.trending,
    required this.onPick,
    required this.onClearRecent,
  });

  final LayoutMetrics metrics;
  final List<String> recent;
  final List<String> trending;
  final ValueChanged<String> onPick;
  final VoidCallback onClearRecent;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(metrics.gutter, 4, metrics.gutter, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (recent.isNotEmpty) ...[
            Row(
              children: [
                Text('Recent searches', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(width: 12),
                TextButton(onPressed: onClearRecent, child: const Text('Clear')),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final query in recent)
                  ActionChip(
                    label: Text(query),
                    backgroundColor: CinemaColors.elevated,
                    side: const BorderSide(color: CinemaColors.separator),
                    onPressed: () => onPick(query),
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
          if (trending.isNotEmpty) ...[
            Text('Trending searches', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final word in trending)
                  ActionChip(
                    label: Text(word),
                    backgroundColor: CinemaColors.surface,
                    side: const BorderSide(color: CinemaColors.separator),
                    onPressed: () => onPick(word),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
