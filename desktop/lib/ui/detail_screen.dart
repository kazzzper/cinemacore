import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../theme/cinema_theme.dart';
import 'layout.dart';
import 'person_screen.dart';
import 'playback_launcher.dart';
import 'resource_downloads.dart';
import 'widgets.dart';

class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.services, required this.subject});

  final AppServices services;
  final Subject subject;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  late Subject _subject;
  List<Season> _seasons = const [];
  List<Subject> _related = const [];
  bool _loading = true;
  bool _loadingSeasons = false;
  String? _error;
  int _selectedSeasonIndex = 0;

  @override
  void initState() {
    super.initState();
    _subject = widget.subject;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.services.api.detail(widget.subject.id);
      if (!mounted) return;
      setState(() {
        _subject = detail;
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
        _error = 'This title could not be loaded. Try again.';
        _loading = false;
      });
    }
    if (!mounted) return;
    if (_subject.isSeries) {
      setState(() => _loadingSeasons = true);
      try {
        final seasons = await widget.services.api.seasons(widget.subject.id);
        if (!mounted) return;
        setState(() {
          _seasons = seasons;
          _loadingSeasons = false;
          _selectedSeasonIndex = 0;
        });
      } catch (_) {
        if (mounted) setState(() => _loadingSeasons = false);
      }
    }
    try {
      final related = await widget.services.api.related(widget.subject.id);
      if (mounted) setState(() => _related = related);
    } catch (_) {
      // Related titles are optional.
    }
  }

  Season? get _selectedSeason {
    if (_seasons.isEmpty) return null;
    final index = _selectedSeasonIndex.clamp(0, _seasons.length - 1);
    return _seasons[index];
  }

  Future<void> _playEpisode(Episode episode, Season season) async {
    await launchSubjectPlayback(
      context,
      widget.services,
      subject: _subject,
      playSubjectId: episode.subjectId.isNotEmpty ? episode.subjectId : _subject.id,
      season: season.number,
      episode: episode.number,
      displayTitle: '${_subject.title} · S${season.number}E${episode.number}',
    );
    if (mounted) setState(() {});
  }

  Future<void> _downloadEpisode(Episode episode, Season season) async {
    await launchSubjectDownload(
      context,
      widget.services,
      subject: _subject,
      playSubjectId: episode.subjectId.isNotEmpty ? episode.subjectId : _subject.id,
      season: season.number,
      episode: episode.number,
      displayTitle: '${_subject.title} · S${season.number}E${episode.number}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final subject = _subject;
    return SplitScaffold(
      title: subject.title,
      actions: [
        ListenableBuilder(
          listenable: widget.services.settings,
          builder: (context, _) {
            final inList = widget.services.settings.isInWatchlist(subject.id);
            return TextButton.icon(
              onPressed: () => widget.services.settings.toggleWatchlist(subject),
              icon: Icon(inList ? LucideIcons.check : LucideIcons.plus, size: 16),
              label: Text(inList ? 'In My List' : 'My List'),
            );
          },
        ),
        const SizedBox(width: 8),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final metrics = LayoutMetrics(constraints.maxWidth);
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null && subject.synopsis.isEmpty) {
            return StateMessage(
              icon: LucideIcons.wifiOff,
              title: 'Could not load this title',
              message: _error!,
              actionLabel: 'Retry',
              onAction: _load,
            );
          }
          return SingleChildScrollView(
            padding: EdgeInsets.only(bottom: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DetailHero(
                  subject: subject,
                  services: widget.services,
                  metrics: metrics,
                  onPlay: () {
                    if (subject.isSeries) {
                      final season = _selectedSeason;
                      if (season != null && season.episodes.isNotEmpty) {
                        _playEpisode(season.episodes.first, season);
                      }
                    } else {
                      launchSubjectPlayback(context, widget.services, subject: subject);
                    }
                  },
                  onDownload: () {
                    if (subject.isSeries) {
                      final season = _selectedSeason;
                      if (season != null && season.episodes.isNotEmpty) {
                        _downloadEpisode(season.episodes.first, season);
                      }
                    } else {
                      launchSubjectDownload(context, widget.services, subject: subject);
                    }
                  },
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: metrics.gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (subject.year > 0 || subject.rating > 0 || subject.durationMinutes > 0)
                            Text(
                              [
                                if (subject.year > 0) '${subject.year}',
                                if (subject.rating > 0) '★ ${subject.rating.toStringAsFixed(1)}',
                                if (subject.durationMinutes > 0)
                                  formatDurationMinutes(subject.durationMinutes),
                                if (subject.seasonCount > 0)
                                  '${subject.seasonCount} ${subject.seasonCount == 1 ? 'season' : 'seasons'}',
                              ].join('  ·  '),
                              style: CinemaTheme.meta(context),
                            ),
                        ],
                      ),
                      if (subject.genres.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final genre in subject.genres)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: CinemaColors.separator),
                                ),
                                child: Text(genre, style: const TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      ],
                      if (subject.synopsis.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: Text(
                            subject.synopsis,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                  color: CinemaColors.textSecondary,
                                ),
                          ),
                        ),
                      ],
                      if (subject.cast.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        const SectionTitle(title: 'Cast'),
                        const SizedBox(height: 12),
                        HorizontalRail(
                          height: 138,
                          itemCount: subject.cast.length,
                          gap: 8,
                          itemBuilder: (context, index) {
                            final member = subject.cast[index];
                            return CastAvatarCard(
                              member: member,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PersonScreen(
                                    services: widget.services,
                                    name: member.name,
                                    initialRole: member.role,
                                    initialAvatar: member.avatar,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      if (subject.isSeries) ...[
                        const SizedBox(height: 28),
                        Text('Episodes', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 12),
                        if (_loadingSeasons)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_seasons.isEmpty)
                          Text(
                            'No episode list is available for this title.',
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        else ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var i = 0; i < _seasons.length; i++)
                                ChoiceChip(
                                  label: Text('Season ${_seasons[i].number}'),
                                  selected: i == _selectedSeasonIndex,
                                  selectedColor: CinemaColors.elevated,
                                  backgroundColor: CinemaColors.surface,
                                  side: const BorderSide(color: CinemaColors.separator),
                                  onSelected: (_) => setState(() => _selectedSeasonIndex = i),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _EpisodeList(
                            season: _selectedSeason!,
                            services: widget.services,
                            subjectId: subject.id,
                            onPlay: (episode) => _playEpisode(episode, _selectedSeason!),
                            onDownload: (episode) => _downloadEpisode(episode, _selectedSeason!),
                          ),
                        ],
                      ],
                      const SizedBox(height: 28),
                      ResourceDownloadsPanel(
                        services: widget.services,
                        title: subject.title,
                        year: subject.year,
                        kind: subject.isSeries ? 'series' : 'movie',
                        season: _selectedSeason?.number ?? 0,
                      ),
                      if (_related.isNotEmpty) ...[
                        const SizedBox(height: 30),
                        const SectionTitle(title: 'More like this'),
                        const SizedBox(height: 12),
                        HorizontalRail(
                          height: metrics.posterHeight + 56,
                          itemCount: _related.length,
                          gap: metrics.cardGap,
                          itemBuilder: (context, index) {
                            final item = _related[index];
                            return CinemaPosterCard(
                              subject: item,
                              width: metrics.posterWidth,
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => DetailScreen(
                                      services: widget.services,
                                      subject: item,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DetailHero extends StatelessWidget {
  const _DetailHero({
    required this.subject,
    required this.services,
    required this.metrics,
    required this.onPlay,
    required this.onDownload,
  });

  final Subject subject;
  final AppServices services;
  final LayoutMetrics metrics;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: metrics.compact ? 250 : 320,
      decoration: const BoxDecoration(color: CinemaColors.surface),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.25,
            child: PosterImage(url: subject.poster, radius: 0, cacheWidth: 720),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black45, Colors.black54, CinemaColors.canvas],
                stops: [0, 0.55, 1],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(metrics.gutter, 20, metrics.gutter, 20),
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
                  const SizedBox(width: 24),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        subject.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: onPlay,
                            icon: const Icon(LucideIcons.play, size: 17),
                            label: Text(subject.isSeries ? 'Play first episode' : 'Play'),
                          ),
                          OutlinedButton.icon(
                            onPressed: onDownload,
                            icon: const Icon(LucideIcons.download, size: 17),
                            label: Text(subject.isSeries ? 'Download E1' : 'Download'),
                          ),
                          ListenableBuilder(
                            listenable: services.settings,
                            builder: (context, _) {
                              final inList = services.settings.isInWatchlist(subject.id);
                              return OutlinedButton.icon(
                                onPressed: () => services.settings.toggleWatchlist(subject),
                                icon: Icon(
                                  inList ? LucideIcons.check : LucideIcons.plus,
                                  size: 17,
                                ),
                                label: Text(inList ? 'In My List' : 'My List'),
                              );
                            },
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

class _EpisodeList extends StatelessWidget {
  const _EpisodeList({
    required this.season,
    required this.services,
    required this.subjectId,
    required this.onPlay,
    required this.onDownload,
  });

  final Season season;
  final AppServices services;
  final String subjectId;
  final ValueChanged<Episode> onPlay;
  final ValueChanged<Episode> onDownload;

  @override
  Widget build(BuildContext context) {
    if (season.episodes.isEmpty) {
      return Text(
        'This season has no listed episodes.',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) {
        return Column(
          children: [
            for (final episode in season.episodes)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: CinemaColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: CinemaColors.separator),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onPlay(episode),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            'E${episode.number}',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: CinemaColors.textSecondary,
                                ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                episode.title.isNotEmpty
                                    ? episode.title
                                    : 'Episode ${episode.number}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (episode.durationSeconds > 0)
                                Text(
                                  formatClock(episode.durationSeconds.toDouble()),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              _ResumeLine(
                                services: services,
                                subjectId: subjectId,
                                season: season.number,
                                episode: episode.number,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Download episode',
                          onPressed: () => onDownload(episode),
                          icon: const Icon(LucideIcons.download, size: 18),
                        ),
                        const SizedBox(width: 4),
                        const Icon(LucideIcons.play, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ResumeLine extends StatelessWidget {
  const _ResumeLine({
    required this.services,
    required this.subjectId,
    required this.season,
    required this.episode,
  });

  final AppServices services;
  final String subjectId;
  final int season;
  final int episode;

  @override
  Widget build(BuildContext context) {
    final resume = services.settings.resumeFor(subjectId, season, episode);
    if (resume == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          const Icon(LucideIcons.history, size: 12, color: CinemaColors.accentGreen),
          const SizedBox(width: 5),
          Text(
            'Resume at ${formatClock(resume.position)}',
            style: const TextStyle(fontSize: 12, color: CinemaColors.accentGreen),
          ),
        ],
      ),
    );
  }
}
