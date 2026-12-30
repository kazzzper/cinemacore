// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'subtitle_timing.dart';

/// One resumable playback position shown in Continue Watching.
class ResumeEntry {
  const ResumeEntry({
    required this.subjectId,
    required this.title,
    required this.position,
    required this.duration,
    this.season = 0,
    this.episode = 0,
    this.poster = '',
  });

  final String subjectId;
  final String title;
  final String poster;
  final int season;
  final int episode;
  final double position;
  final double duration;

  String get key => '$subjectId|$season|$episode';

  double get progress {
    if (duration <= 0) return 0;
    return (position / duration).clamp(0, 1).toDouble();
  }

  Map<String, dynamic> toJson() => {
        'subjectId': subjectId,
        'title': title,
        'poster': poster,
        'season': season,
        'episode': episode,
        'position': position,
        'duration': duration,
      };

  factory ResumeEntry.fromJson(Map<String, dynamic> json) => ResumeEntry(
        subjectId: (json['subjectId'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        poster: (json['poster'] ?? '').toString(),
        season: (json['season'] as num?)?.toInt() ?? 0,
        episode: (json['episode'] as num?)?.toInt() ?? 0,
        position: (json['position'] as num?)?.toDouble() ?? 0,
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
      );
}

/// Locally persisted desktop preferences, watchlist, resume points and
/// subtitle corrections. Stored as one JSON file in the user config folder.
class DesktopSettings extends ChangeNotifier {
  DesktopSettings._({
    required this.stateDir,
    required this.downloadFolder,
    required this.connections,
    required this.defaultQuality,
    required this.resourceDetectorsEnabled,
    required this.hwdec,
    required this.region,
    required Map<String, SubtitleTiming> subtitleTimings,
    required Map<String, ResumeEntry> resumeEntries,
    required List<Subject> watchlist,
    required List<String> recentSearches,
  })  : _subtitleTimings = subtitleTimings,
        _resumeEntries = resumeEntries,
        _watchlist = watchlist,
        _recentSearches = recentSearches;

  final String stateDir;
  String downloadFolder;
  int connections;
  String defaultQuality;
  bool resourceDetectorsEnabled;
  String hwdec;
  String region;
  final Map<String, SubtitleTiming> _subtitleTimings;
  final Map<String, ResumeEntry> _resumeEntries;
  final List<Subject> _watchlist;
  final List<String> _recentSearches;

  static String defaultStateDir() {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'] ?? env['USERPROFILE'] ?? '.';
      return '$appData\\cinemacore-desktop';
    }
    if (Platform.isMacOS) {
      final home = env['HOME'] ?? '.';
      return '$home/Library/Application Support/cinemacore-desktop';
    }
    final xdg = env['XDG_CONFIG_HOME'];
    if (xdg != null && xdg.isNotEmpty) return '$xdg/cinemacore-desktop';
    final home = env['HOME'] ?? '.';
    return '$home/.config/cinemacore-desktop';
  }

  static String defaultDownloadFolder() {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final profile = env['USERPROFILE'] ?? '.';
      return '$profile\\Downloads\\Cinemacore';
    }
    final home = env['HOME'] ?? '.';
    return '$home/Downloads/Cinemacore';
  }

  File get settingsFile => File('$stateDir/settings.json');

  List<Subject> get watchlist => List.unmodifiable(_watchlist);
  List<ResumeEntry> get resumeEntries {
    final list = _resumeEntries.values.toList();
    list.sort((a, b) => b.key.compareTo(a.key));
    return list;
  }

  List<String> get recentSearches => List.unmodifiable(_recentSearches);

  Map<String, SubtitleTiming> get subtitleTimings =>
      Map.unmodifiable(_subtitleTimings);

  SubtitleTiming timingFor(String key) =>
      _subtitleTimings[key] ?? SubtitleTiming.identity;

  ResumeEntry? resumeFor(String subjectId, int season, int episode) =>
      _resumeEntries['$subjectId|$season|$episode'];

  static Future<DesktopSettings> load({String? stateDir, String? downloadFolder}) async {
    final dir = stateDir ?? defaultStateDir();
    final settings = DesktopSettings._(
      stateDir: dir,
      downloadFolder: downloadFolder ?? defaultDownloadFolder(),
      connections: 10,
      defaultQuality: 'auto',
      resourceDetectorsEnabled: true,
      hwdec: 'auto-safe',
      region: 'IN',
      subtitleTimings: {},
      resumeEntries: {},
      watchlist: [],
      recentSearches: [],
    );
    final file = settings.settingsFile;
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) settings._applyJson(decoded);
      } catch (_) {
        // A corrupt file must not block launch; defaults are valid.
      }
    }
    return settings;
  }

  void _applyJson(Map<String, dynamic> json) {
    final folder = (json['downloadFolder'] ?? '').toString();
    if (folder.isNotEmpty) downloadFolder = folder;
    final conn = (json['connections'] as num?)?.toInt();
    if (conn != null) connections = conn.clamp(1, 32).toInt();
    final quality = (json['defaultQuality'] ?? '').toString();
    if (const {'auto', '1080', '720', '2160', '480'}.contains(quality)) {
      defaultQuality = quality;
    }
    if (json['resourceDetectorsEnabled'] is bool) {
      resourceDetectorsEnabled = json['resourceDetectorsEnabled'] as bool;
    }
    final hw = (json['hwdec'] ?? '').toString();
    if (hw.isNotEmpty) hwdec = hw;
    final regionRaw = (json['region'] ?? '').toString();
    if (regionRaw.isNotEmpty) region = regionRaw;

    final timings = json['subtitleTimings'];
    if (timings is Map<String, dynamic>) {
      for (final entry in timings.entries) {
        final raw = entry.value;
        if (raw is Map<String, dynamic>) {
          _subtitleTimings[entry.key] = SubtitleTiming.fromJson(raw);
        }
      }
    }
    final resumes = json['resumeEntries'];
    if (resumes is Map<String, dynamic>) {
      for (final entry in resumes.entries) {
        final raw = entry.value;
        if (raw is Map<String, dynamic>) {
          _resumeEntries[entry.key] = ResumeEntry.fromJson(raw);
        }
      }
    }
    final watch = json['watchlist'];
    if (watch is List) {
      _watchlist
        ..clear()
        ..addAll(watch
            .whereType<Map<String, dynamic>>()
            .map(Subject.fromJson)
            .where((s) => s.id.isNotEmpty));
    }
    final searches = json['recentSearches'];
    if (searches is List) {
      _recentSearches
        ..clear()
        ..addAll(searches.map((e) => e.toString()).where((e) => e.isNotEmpty));
    }
  }

  Future<void> save() async {
    try {
      await Directory(stateDir).create(recursive: true);
      final payload = jsonEncode({
        'downloadFolder': downloadFolder,
        'connections': connections,
        'defaultQuality': defaultQuality,
        'resourceDetectorsEnabled': resourceDetectorsEnabled,
        'hwdec': hwdec,
        'region': region,
        'subtitleTimings': _subtitleTimings.map((k, v) => MapEntry(k, v.toJson())),
        'resumeEntries': _resumeEntries.map((k, v) => MapEntry(k, v.toJson())),
        'watchlist': _watchlist.map((s) => s.toJson()).toList(growable: false),
        'recentSearches': _recentSearches,
      });
      final tmp = File('${settingsFile.path}.tmp');
      await tmp.writeAsString(payload);
      await tmp.rename(settingsFile.path);
    } catch (_) {
      // Persistence is best-effort; the session keeps working in memory.
    }
  }

  void setDownloadFolder(String folder) {
    if (folder.isEmpty) return;
    downloadFolder = folder;
    notifyListeners();
    save();
  }

  void setConnections(int value) {
    connections = value.clamp(1, 32).toInt();
    notifyListeners();
    save();
  }

  void setDefaultQuality(String quality) {
    defaultQuality = quality;
    notifyListeners();
    save();
  }

  void setResourceDetectorsEnabled(bool enabled) {
    resourceDetectorsEnabled = enabled;
    notifyListeners();
    save();
  }

  void setHwdec(String value) {
    hwdec = value;
    notifyListeners();
    save();
  }

  bool isInWatchlist(String subjectId) =>
      _watchlist.any((subject) => subject.id == subjectId);

  void toggleWatchlist(Subject subject) {
    final index = _watchlist.indexWhere((s) => s.id == subject.id);
    if (index >= 0) {
      _watchlist.removeAt(index);
    } else {
      _watchlist.insert(0, subject);
    }
    notifyListeners();
    save();
  }

  void clearWatchlist() {
    _watchlist.clear();
    notifyListeners();
    save();
  }

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    _recentSearches.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    _recentSearches.insert(0, q);
    if (_recentSearches.length > 8) {
      _recentSearches.removeRange(8, _recentSearches.length);
    }
    notifyListeners();
    save();
  }

  void clearRecentSearches() {
    _recentSearches.clear();
    notifyListeners();
    save();
  }

  void recordResume({
    required String subjectId,
    required String title,
    required double position,
    required double duration,
    int season = 0,
    int episode = 0,
    String poster = '',
  }) {
    if (subjectId.isEmpty) return;
    final key = '$subjectId|$season|$episode';
    if (position < 10 || (duration > 0 && position >= duration - 10)) {
      _resumeEntries.remove(key);
    } else {
      _resumeEntries[key] = ResumeEntry(
        subjectId: subjectId,
        title: title,
        poster: poster,
        season: season,
        episode: episode,
        position: position,
        duration: duration,
      );
      if (_resumeEntries.length > 24) {
        final sorted = _resumeEntries.values.toList()
          ..sort((a, b) {
            final aKey = _resumeEntries.keys.firstWhere((k) => identical(_resumeEntries[k], a));
            final bKey = _resumeEntries.keys.firstWhere((k) => identical(_resumeEntries[k], b));
            return aKey.compareTo(bKey);
          });
        for (final old in sorted.take(_resumeEntries.length - 24)) {
          _resumeEntries.remove(old.key);
        }
      }
    }
    notifyListeners();
    save();
  }

  void clearResume() {
    _resumeEntries.clear();
    notifyListeners();
    save();
  }

  SubtitleTiming setSubtitleTiming(String key, SubtitleTiming timing) {
    final clamped = timing.clamped();
    if (clamped.isIdentity) {
      _subtitleTimings.remove(key);
    } else {
      _subtitleTimings[key] = clamped;
    }
    notifyListeners();
    save();
    return clamped;
  }

  void resetSubtitleTiming(String key) {
    _subtitleTimings.remove(key);
    notifyListeners();
    save();
  }
}
