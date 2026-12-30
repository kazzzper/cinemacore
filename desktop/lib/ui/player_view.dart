import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_services.dart';
import '../core/models.dart' as models;
import '../core/subtitle_timing.dart';
import '../theme/cinema_theme.dart';
import 'widgets.dart';

/// Embedded `libmpv` player with `hwdec`, media headers, keyboard shortcuts,
/// external captions with persisted delay/drift, and an auto-hiding OSD.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.services,
    required this.title,
    required this.streamUrl,
    this.httpHeaders = const {},
    this.subtitles = const [],
    this.subjectId = '',
    this.poster = '',
    this.season = 0,
    this.episode = 0,
    this.initialPosition = 0,
    this.localFile = false,
  });

  final AppServices services;
  final String title;
  final String streamUrl;
  final Map<String, String> httpHeaders;
  final List<models.SubtitleTrack> subtitles;
  final String subjectId;
  final String poster;
  final int season;
  final int episode;
  final double initialPosition;
  final bool localFile;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player;
  late final VideoController _controller;
  final FocusNode _focusNode = FocusNode();
  final List<StreamSubscription> _subscriptions = [];
  Timer? _hideTimer;

  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(Duration.zero);
  Duration _duration = Duration.zero;
  Duration get _position => _positionNotifier.value;
  double _volume = 100;
  double _lastVolume = 100;
  bool _playing = false;
  bool _buffering = false;
  bool _showControls = true;
  bool _showSubtitlePanel = false;
  bool _fullscreen = false;
  bool _initialSeekDone = false;
  bool _completed = false;
  String? _error;
  double? _dragSeconds;
  int? _subtitleIndex;
  SubtitleTiming _timing = SubtitleTiming.identity;
  DateTime _lastResumeSave = DateTime.fromMillisecondsSinceEpoch(0);
  double _lastSavedPosition = 0;

  @override
  void initState() {
    super.initState();
    _player = Player(
      configuration: const PlayerConfiguration(osc: false),
    );
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: widget.services.settings.hwdec != 'no',
      ),
    );
    _subscriptions.addAll([
      _player.stream.playing.listen((playing) {
        if (mounted) setState(() => _playing = playing);
        if (playing) _scheduleHide();
      }),
      _player.stream.buffering.listen((buffering) {
        if (mounted) setState(() => _buffering = buffering);
      }),
      _player.stream.position.listen((position) {
        if (!mounted) return;
        _positionNotifier.value = position;
        _maybeSeekInitial();
        _persistResume();
      }),
      _player.stream.duration.listen((duration) {
        if (!mounted) return;
        setState(() => _duration = duration);
        _maybeSeekInitial();
      }),
      _player.stream.volume.listen((volume) {
        if (mounted) setState(() => _volume = volume.clamp(0, 100).toDouble());
      }),
      _player.stream.completed.listen((completed) {
        if (!mounted) return;
        setState(() => _completed = completed);
        if (completed) {
          _persistResume(force: true, completed: true);
        }
      }),
      _player.stream.error.listen((message) {
        if (!mounted || message.trim().isEmpty) return;
        setState(() => _error = _friendlyError(message));
      }),
    ]);
    if (widget.subtitles.isNotEmpty) _subtitleIndex = 0;
    _openStream();
    _scheduleHide();
  }

  String _friendlyError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('failed to open') || lower.contains('unable to open')) {
      return 'This stream could not be opened. The source may be offline. Try again or pick another source.';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'The stream server took too long to answer. Check your connection and retry.';
    }
    if (lower.contains('no video') || lower.contains('no audio')) {
      return 'The stream ended before any playable picture was found. Retry.';
    }
    return 'Playback stopped: $raw';
  }

  Future<void> _openStream() async {
    final native = _player.platform;
    if (native is NativePlayer) {
      final rawHwdec = widget.services.settings.hwdec;
      final hwdec = (Platform.isLinux && rawHwdec == 'auto-safe')
          ? 'auto-copy'
          : rawHwdec;
      await native.setProperty('hwdec', hwdec);
      await native.setProperty('framedrop', 'vo');
      await native.setProperty('vd-lavc-threads', '0');
      await native.setProperty('cache', 'yes');
      await native.setProperty('demuxer-max-bytes', '64MiB');
      await native.setProperty('demuxer-readahead-secs', '20');
      await native.setProperty('keep-open', 'yes');
    }
    final source = widget.localFile
        ? Uri.file(widget.streamUrl).toString()
        : widget.streamUrl;
    await _player.open(
      Media(source, httpHeaders: widget.httpHeaders),
    );
    if (widget.subtitles.isNotEmpty && _subtitleIndex != null) {
      await _selectSubtitle(_subtitleIndex, persist: false);
    }
  }

  void _maybeSeekInitial() {
    if (_initialSeekDone || widget.initialPosition <= 0) {
      if (widget.initialPosition <= 0) _initialSeekDone = true;
      return;
    }
    if (_duration <= Duration.zero || _position > const Duration(seconds: 2)) {
      return;
    }
    final total = _duration.inMilliseconds / 1000.0;
    final target = widget.initialPosition.clamp(0, total > 10 ? total - 2 : 0).toDouble();
    if (target > 0) {
      _initialSeekDone = true;
      final targetDuration = Duration(milliseconds: (target * 1000).round());
      _player.seek(targetDuration);
      _positionNotifier.value = targetDuration;
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_playing || _showSubtitlePanel) return;
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _playing && !_showSubtitlePanel) {
        setState(() => _showControls = false);
      }
    });
  }

  void _revealControls() {
    if (!_showControls) setState(() => _showControls = true);
    _scheduleHide();
  }

  String get _timingKey {
    final index = _subtitleIndex;
    if (index == null || index < 0 || index >= widget.subtitles.length) return '';
    return SubtitleTiming.key(
      subjectId: widget.subjectId,
      language: widget.subtitles[index].language,
      source: 'provider',
    );
  }

  Future<void> _selectSubtitle(int? index, {bool persist = true}) async {
    setState(() {
      _subtitleIndex = index;
    });
    if (index == null) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      if (mounted) setState(() => _timing = SubtitleTiming.identity);
      return;
    }
    final track = widget.subtitles[index];
    final key = SubtitleTiming.key(
      subjectId: widget.subjectId,
      language: track.language,
      source: 'provider',
    );
    _timing = widget.services.settings.timingFor(key);
    await _player.setSubtitleTrack(
      SubtitleTrack.uri(
        track.url,
        title: '${track.language} (${track.format.isEmpty ? 'captions' : track.format})',
        language: track.language,
      ),
    );
    await _applyTiming();
    if (mounted) setState(() {});
    if (persist) {
      widget.services.settings.setSubtitleTiming(key, _timing);
    }
  }

  Future<void> _applyTiming() async {
    final native = _player.platform;
    if (native is NativePlayer) {
      await native.setProperty('sub-delay', _timing.offset.toStringAsFixed(3));
      await native.setProperty('sub-speed', (1.0 / _timing.rate).toStringAsFixed(4));
    }
  }

  Future<void> _updateTiming(SubtitleTiming next) async {
    final key = _timingKey;
    if (key.isEmpty) return;
    final saved = widget.services.settings.setSubtitleTiming(key, next);
    setState(() => _timing = saved);
    await _applyTiming();
  }

  void _persistResume({bool force = false, bool completed = false}) {
    if (widget.subjectId.isEmpty) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastResumeSave).inSeconds < 3) return;
    final position = completed ? _duration.inMilliseconds / 1000.0 : _position.inMilliseconds / 1000.0;
    final duration = _duration.inMilliseconds / 1000.0;
    if (duration <= 0) return;
    if (!force && (position - _lastSavedPosition).abs() < 1) return;
    _lastResumeSave = now;
    _lastSavedPosition = position;
    widget.services.settings.recordResume(
      subjectId: widget.subjectId,
      title: widget.title,
      poster: widget.poster,
      season: widget.season,
      episode: widget.episode,
      position: position,
      duration: duration,
    );
  }

  void _close() {
    _persistResume(force: true);
    Navigator.of(context).maybePop();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    try {
      await windowManager.setFullScreen(_fullscreen);
    } catch (_) {
      // Fullscreen may not be available in embedded/test shells.
    }
  }

  void _toggleMute() {
    if (_volume > 0) {
      _lastVolume = _volume;
      _player.setVolume(0);
    } else {
      _player.setVolume(_lastVolume <= 0 ? 100 : _lastVolume);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    _revealControls();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      if (_completed) {
        _player.seek(Duration.zero);
        _player.play();
      } else {
        _player.playOrPause();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _player.seek(_position + const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final next = _position - const Duration(seconds: 10);
      _player.seek(next.isNegative ? Duration.zero : next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _player.setVolume((_volume + 5).clamp(0, 100).toDouble());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _player.setVolume((_volume - 5).clamp(0, 100).toDouble());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyC) {
      setState(() => _showSubtitlePanel = !_showSubtitlePanel);
      _scheduleHide();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_showSubtitlePanel) {
        setState(() => _showSubtitlePanel = false);
      } else {
        _close();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _persistResume(force: true);
    if (_fullscreen) {
      windowManager.setFullScreen(false).catchError((_) {});
    }
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _focusNode.dispose();
    _positionNotifier.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _duration.inMilliseconds / 1000.0;
    return Scaffold(
      backgroundColor: CinemaColors.canvas,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKey,
        child: MouseRegion(
          onHover: (_) => _revealControls(),
          cursor: _showControls ? SystemMouseCursors.basic : SystemMouseCursors.none,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: CinemaColors.canvas,
                child: RepaintBoundary(
                  child: Video(controller: _controller, controls: NoVideoControls),
                ),
              ),
              if (_buffering && _error == null)
                const Center(
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                ),
              if (_error != null)
                Container(
                  color: Colors.black.withValues(alpha: 0.82),
                  child: StateMessage(
                    icon: LucideIcons.circleAlert,
                    title: 'Playback failed',
                    message: _error!,
                    actionLabel: 'Retry',
                    onAction: () {
                      setState(() {
                        _error = null;
                        _initialSeekDone = false;
                        _completed = false;
                      });
                      _openStream();
                    },
                  ),
                ),
              if (_error != null)
                Positioned(
                  top: 12,
                  left: 12,
                  child: IconButton(
                    tooltip: 'Back (Esc)',
                    onPressed: _close,
                    icon: const Icon(LucideIcons.arrowLeft),
                  ),
                ),
              IgnorePointer(
                ignoring: !_showControls || _error != null,
                child: AnimatedOpacity(
                  opacity: _showControls && _error == null ? 1 : 0,
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.72),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.82),
                        ],
                        stops: const [0, 0.4, 1],
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 16, 0),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Back (Esc)',
                                onPressed: _close,
                                icon: const Icon(LucideIcons.arrowLeft),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder<Duration>(
                                valueListenable: _positionNotifier,
                                builder: (context, pos, _) {
                                  final current = _dragSeconds ??
                                      (pos.inMilliseconds / 1000.0)
                                          .clamp(0, total > 0 ? total : 0)
                                          .toDouble();
                                  return Row(
                                    children: [
                                      Text(
                                        formatClock(current),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      Expanded(
                                        child: Slider(
                                          value: total > 0
                                              ? current.clamp(0, total).toDouble()
                                              : 0,
                                          max: total > 0 ? total : 1,
                                          onChanged: total > 0
                                              ? (value) =>
                                                  setState(() => _dragSeconds = value)
                                              : null,
                                          onChangeEnd: total > 0
                                              ? (value) {
                                                  setState(() => _dragSeconds = null);
                                                  _player.seek(
                                                    Duration(
                                                      milliseconds:
                                                          (value * 1000).round(),
                                                    ),
                                                  );
                                                }
                                              : null,
                                        ),
                                      ),
                                      Text(
                                        formatClock(total),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  );
                                },
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: 'Back 10s (←)',
                                    onPressed: () {
                                      final next = _position - const Duration(seconds: 10);
                                      _player.seek(next.isNegative ? Duration.zero : next);
                                    },
                                    icon: const Icon(LucideIcons.rotateCcw),
                                  ),
                                  IconButton(
                                    tooltip: 'Play / Pause (Space)',
                                    onPressed: () {
                                      if (_completed) {
                                        _player.seek(Duration.zero);
                                        _player.play();
                                      } else {
                                        _player.playOrPause();
                                      }
                                    },
                                    iconSize: 30,
                                    icon: Icon(
                                      _playing ? LucideIcons.pause : LucideIcons.play,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Forward 10s (→)',
                                    onPressed: () => _player.seek(
                                      _position + const Duration(seconds: 10),
                                    ),
                                    icon: const Icon(LucideIcons.rotateCw),
                                  ),
                                  const SizedBox(width: 12),
                                  IconButton(
                                    tooltip: _volume > 0 ? 'Mute (M)' : 'Unmute (M)',
                                    onPressed: _toggleMute,
                                    icon: Icon(
                                      _volume <= 0
                                          ? LucideIcons.volumeX
                                          : _volume < 50
                                              ? LucideIcons.volume1
                                              : LucideIcons.volume2,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 110,
                                    child: Slider(
                                      value: _volume.clamp(0, 100).toDouble(),
                                      max: 100,
                                      onChanged: (value) => _player.setVolume(value),
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    tooltip: 'Subtitles (C)',
                                    onPressed: _subtitleIndex == null && !_showSubtitlePanel
                                        ? () => setState(() => _showSubtitlePanel = true)
                                        : () => setState(() => _showSubtitlePanel = !_showSubtitlePanel),
                                    icon: Icon(
                                      _subtitleIndex != null
                                          ? LucideIcons.captions
                                          : LucideIcons.captionsOff,
                                      color: _subtitleIndex != null
                                          ? CinemaColors.textPrimary
                                          : CinemaColors.textSecondary,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Fullscreen (F)',
                                    onPressed: _toggleFullscreen,
                                    icon: Icon(
                                      _fullscreen ? LucideIcons.minimize : LucideIcons.maximize,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_showSubtitlePanel)
                Positioned(
                  right: 16,
                  bottom: 96,
                  child: _SubtitlePanel(
                    subtitles: widget.subtitles,
                    selectedIndex: _subtitleIndex,
                    timing: _timing,
                    onSelect: (index) => _selectSubtitle(index),
                    onOffset: (delta) => _updateTiming(_timing.nudgedOffset(delta)),
                    onRate: (delta) => _updateTiming(_timing.nudgedRate(delta)),
                    onReset: () => _updateTiming(SubtitleTiming.identity),
                    onClose: () => setState(() => _showSubtitlePanel = false),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubtitlePanel extends StatelessWidget {
  const _SubtitlePanel({
    required this.subtitles,
    required this.selectedIndex,
    required this.timing,
    required this.onSelect,
    required this.onOffset,
    required this.onRate,
    required this.onReset,
    required this.onClose,
  });

  final List<models.SubtitleTrack> subtitles;
  final int? selectedIndex;
  final SubtitleTiming timing;
  final ValueChanged<int?> onSelect;
  final ValueChanged<double> onOffset;
  final ValueChanged<double> onRate;
  final VoidCallback onReset;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: CinemaColors.elevated,
      elevation: 12,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 330,
        constraints: const BoxConstraints(maxHeight: 430),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: CinemaColors.separator),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.captions, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Subtitles', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onClose,
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
              _TrackRow(
                label: 'Off',
                selected: selectedIndex == null,
                onTap: () => onSelect(null),
              ),
              for (var i = 0; i < subtitles.length; i++)
                _TrackRow(
                  label:
                      '${subtitles[i].language}  ·  ${subtitles[i].format.isEmpty ? 'captions' : subtitles[i].format}',
                  selected: selectedIndex == i,
                  onTap: () => onSelect(i),
                ),
              if (selectedIndex != null) ...[
                const SizedBox(height: 8),
                const Divider(),
                const SizedBox(height: 8),
                Text('Delay  ·  ±0.1s per step', style: Theme.of(context).textTheme.bodySmall),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Earlier by 0.1s',
                      onPressed: () => onOffset(-SubtitleTiming.step),
                      icon: const Icon(LucideIcons.minus, size: 16),
                    ),
                    Expanded(
                      child: Text(
                        '${timing.offset >= 0 ? '+' : ''}${timing.offset.toStringAsFixed(1)} s',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Later by 0.1s',
                      onPressed: () => onOffset(SubtitleTiming.step),
                      icon: const Icon(LucideIcons.plus, size: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Drift  ·  rate ${timing.rate.toStringAsFixed(2)} '
                    '(0.90–1.10)', style: Theme.of(context).textTheme.bodySmall),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Slower track (-0.01)',
                      onPressed: () => onRate(-SubtitleTiming.rateStep),
                      icon: const Icon(LucideIcons.minus, size: 16),
                    ),
                    Expanded(
                      child: Text(
                        timing.isIdentity ? 'In sync' : '${timing.rate.toStringAsFixed(2)}×',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Faster track (+0.01)',
                      onPressed: () => onRate(SubtitleTiming.rateStep),
                      icon: const Icon(LucideIcons.plus, size: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: timing.isIdentity ? null : onReset,
                    child: const Text('Reset timing'),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'The correction is saved for this title, language and source.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else if (subtitles.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'This source has no caption tracks.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? CinemaColors.elevated : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              selected ? LucideIcons.check : LucideIcons.circle,
              size: 14,
              color: selected ? CinemaColors.accentGreen : CinemaColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
