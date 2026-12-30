import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/sidecar_service.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'playback_launcher.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  List<CatalogSection> _sections = const [];
  bool _loading = true;
  bool _slow = false;
  String? _error;
  Timer? _slowTimer;
  SidecarStatus? _lastSidecarStatus;

  @override
  void initState() {
    super.initState();
    _lastSidecarStatus = widget.services.sidecar.status;
    widget.services.sidecar.addListener(_onSidecarChanged);
    if (_lastSidecarStatus == SidecarStatus.stopped ||
        _lastSidecarStatus == SidecarStatus.starting) {
      // The app paints before the sidecar finishes binding its port. Keep the
      // skeleton up and fetch once the core reports its address.
      _armSlowTimer();
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    widget.services.sidecar.removeListener(_onSidecarChanged);
    _slowTimer?.cancel();
    super.dispose();
  }

  void _onSidecarChanged() {
    final next = widget.services.sidecar.status;
    if (next == _lastSidecarStatus) return;
    _lastSidecarStatus = next;
    final shouldLoad = next == SidecarStatus.running &&
            (_sections.isEmpty || _error != null || _loading) ||
        next == SidecarStatus.unavailable && _sections.isEmpty && _loading;
    if (!shouldLoad) return;
    // Let the caller apply the new base URI before the request starts.
    Timer.run(() {
      if (mounted) _load();
    });
  }

  Future<void> reload({bool forceRefresh = false}) => _load(forceRefresh: forceRefresh);

  void _armSlowTimer() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _loading) setState(() => _slow = true);
    });
  }

  Future<void> _load({bool forceRefresh = false}) async {
    _slowTimer?.cancel();
    setState(() {
      _loading = true;
      _slow = false;
      _error = null;
    });
    _armSlowTimer();
    try {
      final sections = await widget.services.api.home(forceRefresh: forceRefresh);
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

  /// The first provider rail repeats the hero title; show only the other picks
  /// and turn provider field names such as `Banner_Africa` into plain labels.
  List<Subject> _railItems(CatalogSection section, int index, Subject hero) {
    if (index != 0) return section.items;
    return section.items.where((item) => item.id != hero.id).toList(growable: false);
  }

  String _sectionTitle(String raw, {required bool lead}) {
    final label = raw.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (label.isEmpty) return lead ? 'Featured picks' : 'More to watch';
    if (lead && label.toLowerCase().contains('banner')) return 'Featured picks';
    return label;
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
                  top: 16,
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
        final visibleRails = <({String title, List<Subject> items})>[
          for (var i = 0; i < sections.length; i++)
            if (_railItems(sections[i], i, hero).isNotEmpty)
              (
                title: _sectionTitle(sections[i].title, lead: i == 0),
                items: _railItems(sections[i], i, hero),
              ),
        ];
        return Scrollbar(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(metrics.gutter, 20, metrics.gutter, 0),
                sliver: SliverToBoxAdapter(
                  child: RepaintBoundary(
                    child: _Hero(
                      subject: hero,
                      metrics: metrics,
                      services: widget.services,
                      onDetails: () => _openDetail(hero),
                    ),
                  ),
                ),
              ),
              if (resumes.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    metrics.gutter,
                    metrics.sectionGap,
                    metrics.gutter,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: RepaintBoundary(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionTitle(title: 'Continue Watching'),
                          const SizedBox(height: 12),
                          _ContinueRail(
                            entries: resumes,
                            services: widget.services,
                            posterWidth: metrics.posterWidth,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(metrics.gutter, 0, metrics.gutter, 48),
                sliver: SliverList.builder(
                  itemCount: visibleRails.length,
                  itemBuilder: (context, index) {
                    final rail = visibleRails[index];
                    return RepaintBoundary(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(height: metrics.sectionGap),
                          SectionTitle(title: rail.title),
                          const SizedBox(height: 12),
                          HorizontalRail(
                            height: metrics.posterHeight + 56,
                            itemCount: rail.items.length,
                            gap: metrics.cardGap,
                            itemBuilder: (context, itemIndex) {
                              final subject = rail.items[itemIndex];
                              return CinemaPosterCard(
                                subject: subject,
                                width: metrics.posterWidth,
                                onTap: () => _openDetail(subject),
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Desktop split hero: keeps the 2:3 poster sharp on the left over a dimmed
/// ambient backdrop instead of stretching a portrait poster across 4K width.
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
    return Container(
      height: metrics.heroHeight,
      decoration: BoxDecoration(
        color: CinemaColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CinemaColors.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.28,
            child: PosterImage(url: subject.poster, radius: 0, cacheWidth: 720),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xF00A0A0A),
                  Color(0xD6121212),
                  Color(0x88141414),
                ],
                stops: [0, 0.55, 1],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(metrics.compact ? 20 : 28),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!metrics.compact) ...[
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: CinemaColors.separator),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: PosterImage(url: subject.poster, radius: 0, cacheWidth: 420),
                    ),
                  ),
                  const SizedBox(width: 28),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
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
                        Text(meta.join('  ·  '), style: CinemaTheme.meta(context)),
                      ],
                      if (subject.synopsis.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Text(
                            subject.synopsis,
                            maxLines: metrics.compact ? 2 : 3,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: CinemaColors.textSecondary,
                                  height: 1.45,
                                ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: () => launchSubjectPlayback(
                              context,
                              services,
                              subject: subject,
                            ),
                            icon: const Icon(LucideIcons.play, size: 17),
                            label: const Text('Play'),
                          ),
                          ListenableBuilder(
                            listenable: services.settings,
                            builder: (context, _) {
                              final inList = services.settings.isInWatchlist(subject.id);
                              return OutlinedButton.icon(
                                onPressed: () => services.settings.toggleWatchlist(subject),
                                icon: Icon(inList ? LucideIcons.check : LucideIcons.plus, size: 17),
                                label: Text(inList ? 'In My List' : 'My List'),
                              );
                            },
                          ),
                          OutlinedButton.icon(
                            onPressed: onDetails,
                            icon: const Icon(LucideIcons.info, size: 17),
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
        ],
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
    final width = posterWidth * 1.4;
    return HorizontalRail(
      height: width * 9 / 16 + 74,
      itemCount: entries.length,
      gap: 14,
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
                      PosterImage(url: entry.poster, cacheWidth: 540),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(LucideIcons.play, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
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
    );
  }
}
