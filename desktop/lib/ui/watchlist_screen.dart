import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_services.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'widgets.dart';

/// Saved titles ("My List") persisted locally in [DesktopSettings].
class WatchlistScreen extends StatelessWidget {
  const WatchlistScreen({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = LayoutMetrics(constraints.maxWidth);
        return ListenableBuilder(
          listenable: services.settings,
          builder: (context, _) {
            final items = services.settings.watchlist;
            if (items.isEmpty) {
              return const StateMessage(
                icon: LucideIcons.bookmark,
                title: 'Your list is empty',
                message: 'Add movies or series from Home or any title page to keep them here.',
              );
            }
            final available = constraints.maxWidth - metrics.gutter * 2;
            final columns = metrics.gridColumns(available);
            return Scrollbar(
              child: GridView.builder(
                padding: EdgeInsets.fromLTRB(metrics.gutter, 20, metrics.gutter, 48),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 20,
                  crossAxisSpacing: metrics.cardGap,
                  childAspectRatio: metrics.posterWidth / (metrics.posterHeight + 56),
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
                              services: services,
                              subject: subject,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Tooltip(
                          message: 'Remove from My List',
                          child: InkWell(
                            onTap: () => services.settings.toggleWatchlist(subject),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xD90A0A0A),
                                shape: BoxShape.circle,
                                border: Border.all(color: CinemaColors.separator),
                              ),
                              child: const Icon(
                                LucideIcons.check,
                                size: 12,
                                color: CinemaColors.accentGreen,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}
