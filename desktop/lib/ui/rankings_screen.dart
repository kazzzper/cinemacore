import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'widgets.dart';

/// Top charts / ranked titles backed by `GET /v1/rankings`.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  Ranking? _ranking;
  String _selectedCategory = 'all';
  bool _loading = true;
  String? _error;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _load(_selectedCategory);
  }

  Future<void> _load(String category) async {
    final token = ++_requestToken;
    setState(() {
      _selectedCategory = category;
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.services.api.rankings(category: category);
      if (!mounted || token != _requestToken) return;
      setState(() {
        _ranking = result;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = 'Rankings could not be loaded. Try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = LayoutMetrics(constraints.maxWidth);
        if (_loading && _ranking == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_error != null && _ranking == null) {
          return StateMessage(
            icon: LucideIcons.wifiOff,
            title: 'Could not load Rankings',
            message: _error!,
            actionLabel: 'Retry',
            onAction: () => _load(_selectedCategory),
          );
        }
        final categories = _ranking?.categories ?? const <RankingCategory>[];
        final items = _ranking?.items ?? const <Subject>[];
        final available = constraints.maxWidth - metrics.gutter * 2;
        final columns = metrics.gridColumns(available);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (categories.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(metrics.gutter, 16, metrics.gutter, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final cat in categories)
                      ChoiceChip(
                        label: Text(cat.title),
                        selected: cat.id == _selectedCategory,
                        selectedColor: CinemaColors.elevated,
                        backgroundColor: CinemaColors.surface,
                        side: const BorderSide(color: CinemaColors.separator),
                        onSelected: (_) => _load(cat.id),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? const StateMessage(
                          icon: LucideIcons.trophy,
                          title: 'No ranked titles',
                          message: 'Try another category.',
                        )
                      : Scrollbar(
                          child: GridView.builder(
                            padding: EdgeInsets.fromLTRB(
                              metrics.gutter,
                              12,
                              metrics.gutter,
                              48,
                            ),
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: columns,
                              mainAxisSpacing: 20,
                              crossAxisSpacing: metrics.cardGap,
                              childAspectRatio:
                                  metrics.posterWidth / (metrics.posterHeight + 56),
                            ),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final subject = items[index];
                              return Stack(
                                children: [
                                  CinemaPosterCard(
                                    subject: subject,
                                    width: metrics.posterWidth,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => DetailScreen(
                                          services: widget.services,
                                          subject: subject,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 8,
                                    left: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: CinemaColors.brand,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '#${index + 1}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
            ),
          ],
        );
      },
    );
  }
}
