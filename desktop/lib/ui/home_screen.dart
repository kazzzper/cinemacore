import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'playback_launcher.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<CatalogSection> _sections = const [];
  bool _loading = true;
  bool _slow = false;
  String? _error;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _slowTimer?.cancel();
    setState(() {
      _loading = true;
      _slow = false;
      _error = null;
    });
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _loading) setState(() => _slow = true);
    });
    try {
      final sections = await widget.services.api.home();
      if (!mounted) return;
      setState(() {
        _sections = sections;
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
        _error = 'The catalogue could not be loaded. Try again.';
        _loading = false;
      });
    } finally {
      _slowTimer?.cancel();
    }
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
        if (_loading) {
          return Stack(
            children: [
              HomeSkeleton(metricsWidth: constraints.maxWidth),
              if (_slow)
                Positioned(
                  top: 12,
                  left: 0,
                  right: 0,
                  child: Center(child: SlowNotice(onRetry: _load)),
                ),
            ],
          );
        }
        if (_error != null) {
          return StateMessage(
            icon: LucideIcons.wifiOff,
            title: 'Could not load Home',
            message: _error!,
            actionLabel: 'Retry',
            onAction: _load,
          );
        }
        final sections = _sections.where((s) => s.items.isNotEmpty).toList();
        if (sections.isEmpty) {
          return const StateMessage(
            icon: LucideIcons.clapperboard,
            title: 'Nothing on the shelf yet',
            message: 'The catalogue answered with no rails. Try again in a moment.',
          );
        }
        final hero = sections.first.items.first;
        final resumes = widget.services.settings.resumeEntries;
        return RefreshIndicator(
          onRefresh: _load,
          color: CinemaColors.brand,
          backgroundColor: CinemaColors.surface,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(metrics.gutter, 8, metrics.gutter, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Hero(
                  subject: hero,
                  metrics: metrics,
                  services: widget.services,
                  onDetails: () => _openDetail(hero),
                ),
                if (resumes.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  const SectionTitle(title: 'Continue Watching'),
                  const SizedBox(height: 12),
                  _ContinueRail(
                    entries: resumes,
                    services: widget.services,
                    posterWidth: metrics.posterWidth,
                  ),
                ],
                const SizedBox(height: 12),
                for (final section in sections) ...[
                  const SizedBox(height: 24),
                  SectionTitle(title: section.title),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: metrics.posterHeight + 54,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: section.items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final subject = section.items[index];
                        return CinemaPosterCard(
                          subject: subject,
                          width: metrics.posterWidth,
                          onTap: () => _openDetail(subject),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.subject,
    required this.metrics,
    required this.services,
    required this.onDetails,
  });

  final Subject subject;
  final LayoutMetrics metrics;
  final AppServices services;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final meta = <String>[
      if (subject.year > 0) '${subject.year}',
      if (subject.rating > 0) '★ ${subject.rating.toStringAsFixed(1)}',
      if (subject.kind.isNotEmpty) subject.kind.toUpperCase(),
      if (subject.durationMinutes > 0) formatDurationMinutes(subject.durationMinutes),
      if (subject.seasonCount > 0 && !subject.isSeries) '${subject.seasonCount} seasons',
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: metrics.heroHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PosterImage(url: subject.poster, radius: 0),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black54,
                    Colors.transparent,
                    Colors.black,
                  ],
                  stops: [0, 0.4, 1],
                ),
              ),
            ),
            Positioned(
              left: metrics.compact ? 20 : 32,
              right: metrics.compact ? 20 : 32,
              bottom: 24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('FEATURED', style: CinemaTheme.eyebrow(context)),
                  const SizedBox(height: 8),
                  Text(
                    subject.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      meta.join('  ·  '),
                      style: CinemaTheme.meta(context),
                    ),
                  ],
                  if (subject.synopsis.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Text(
                        subject.synopsis,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: CinemaColors.textSecondary,
                            ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => launchSubjectPlayback(
                          context,
                          services,
                          subject: subject,
                        ),
                        icon: const Icon(LucideIcons.play, size: 18),
                        label: const Text('Play'),
                      ),
                      ListenableBuilder(
                        listenable: services.settings,
                        builder: (context, _) {
                          final inList = services.settings.isInWatchlist(subject.id);
                          return OutlinedButton.icon(
                            onPressed: () => services.settings.toggleWatchlist(subject),
                            icon: Icon(inList ? LucideIcons.check : LucideIcons.plus, size: 18),
                            label: Text(inList ? 'In My List' : 'My List'),
                          );
                        },
                      ),
                      OutlinedButton.icon(
                        onPressed: onDetails,
                        icon: const Icon(LucideIcons.info, size: 18),
                        label: const Text('Details'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueRail extends StatelessWidget {
  const _ContinueRail({
    required this.entries,
    required this.services,
    required this.posterWidth,
  });

  final List<ResumeEntry> entries;
  final AppServices services;
  final double posterWidth;

  @override
  Widget build(BuildContext context) {
    final width = posterWidth * 1.35;
    return SizedBox(
      height: width * 9 / 16 + 74,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final subtitle = entry.season > 0 || entry.episode > 0
              ? 'S${entry.season} E${entry.episode}'
              : 'Resume';
          return SizedBox(
            width: width,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => launchSubjectPlayback(
                context,
                services,
                subject: Subject(
                  id: entry.subjectId,
                  title: entry.title,
                  poster: entry.poster,
                ),
                season: entry.season,
                episode: entry.episode,
                initialPosition: entry.position,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PosterImage(url: entry.poster),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(LucideIcons.play, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: entry.progress.clamp(0, 1),
                      minHeight: 3,
                      backgroundColor: CinemaColors.separator,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
