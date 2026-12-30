import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../theme/cinema_theme.dart';
import 'layout.dart';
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
                        const SizedBox(height: 20),
                        Text('Cast', style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            for (final member in subject.cast)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: CinemaColors.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: CinemaColors.separator),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(member.name, style: Theme.of(context).textTheme.titleSmall),
                                    if (member.role.isNotEmpty)
                                      Text(member.role, style: Theme.of(context).textTheme.bodySmall),
                                  ],
                                ),
                              ),
                          ],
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
                        SizedBox(
                          height: metrics.posterHeight + 54,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _related.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 12),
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
    required this.metrics,
    required this.onPlay,
  });

  final Subject subject;
  final LayoutMetrics metrics;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: metrics.compact ? 240 : 340,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PosterImage(url: subject.poster, radius: 0),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black26, Colors.transparent, CinemaColors.canvas],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
          Positioned(
            left: metrics.gutter,
            right: metrics.gutter,
            bottom: 20,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    subject.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: onPlay,
                  icon: const Icon(LucideIcons.play, size: 18),
                  label: Text(subject.isSeries ? 'Play first episode' : 'Play'),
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
  });

  final Season season;
  final AppServices services;
  final String subjectId;
  final ValueChanged<Episode> onPlay;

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
