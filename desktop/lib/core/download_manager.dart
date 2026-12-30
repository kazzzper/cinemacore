import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'resource_gate.dart';
import 'settings.dart';

enum DownloadStatus { resolving, downloading, paused, completed, failed, cancelled }

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.title,
    required this.gateUrl,
    required this.createdAt,
    this.url = '',
    this.referer = '',
    this.fileName = '',
    this.savePath = '',
    this.partPath = '',
    this.totalBytes = 0,
    this.receivedBytes = 0,
    this.status = DownloadStatus.resolving,
    this.error,
    this.speedBps = 0,
  });

  final String id;
  String title;
  final String gateUrl;
  String url;
  String referer;
  String fileName;
  String savePath;
  String partPath;
  int totalBytes;
  int receivedBytes;
  DownloadStatus status;
  String? error;
  double speedBps;
  final DateTime createdAt;

  double get progress {
    if (totalBytes <= 0) return 0;
    return (receivedBytes / totalBytes).clamp(0, 1).toDouble();
  }

  bool get isActive =>
      status == DownloadStatus.resolving || status == DownloadStatus.downloading;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'gateUrl': gateUrl,
        'url': url,
        'referer': referer,
        'fileName': fileName,
        'savePath': savePath,
        'partPath': partPath,
        'totalBytes': totalBytes,
        'receivedBytes': receivedBytes,
        'status': status.name,
        'error': error,
        'speedBps': speedBps,
        'createdAt': createdAt.toIso8601String(),
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final statusName = (json['status'] ?? 'paused').toString();
    var status = DownloadStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => DownloadStatus.paused,
    );
    // Anything mid-flight at shutdown is resumable, not failed.
    if (status == DownloadStatus.downloading || status == DownloadStatus.resolving) {
      status = DownloadStatus.paused;
    }
    return DownloadTask(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      gateUrl: (json['gateUrl'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      referer: (json['referer'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      savePath: (json['savePath'] ?? '').toString(),
      partPath: (json['partPath'] ?? '').toString(),
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      receivedBytes: (json['receivedBytes'] as num?)?.toInt() ?? 0,
      status: status,
      error: json['error']?.toString(),
      speedBps: (json['speedBps'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class _Active {
  _Active(this.subscription);
  final StreamSubscription<List<int>> subscription;
  final Completer<void> done = Completer<void>();
  String? stopReason;

  Future<void> stop(String reason) async {
    stopReason = reason;
    await subscription.cancel();
    if (!done.isCompleted) done.complete();
  }
}

/// Queues resource-detector downloads, resolves their gates on the device and
/// writes the file with a resumable HTTP Range request.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this.settings,
    http.Client? client,
    ResourceGateResolver? resolver,
  })  : _client = client ?? http.Client(),
        _resolver = resolver ?? ResourceGateResolver(client: client);

  final DesktopSettings settings;
  final http.Client _client;
  final ResourceGateResolver _resolver;

  final List<DownloadTask> _tasks = [];
  final Map<String, _Active> _active = {};
  int _sequence = 0;
  bool _disposed = false;
  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  File get _manifestFile => File('${settings.stateDir}/downloads.json');

  Future<void> load() async {
    final file = _manifestFile;
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _tasks.clear();
          for (final raw in decoded.whereType<Map<String, dynamic>>()) {
            final task = DownloadTask.fromJson(raw);
            if (task.id.isEmpty) continue;
            if (task.status == DownloadStatus.completed &&
                task.savePath.isNotEmpty &&
                !File(task.savePath).existsSync()) {
              task.status = DownloadStatus.failed;
              task.error = 'The saved file is no longer on disk.';
            }
            _tasks.add(task);
          }
        }
      } catch (_) {
        // Corrupt manifest: keep going with an empty list.
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final active in _active.values) {
      active.stop('paused');
    }
    _active.clear();
    _persist();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> enqueueResource(ResourceDetector resource, {String? title}) async {
    if (resource.url.isEmpty) return;
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    final task = DownloadTask(
      id: id,
      title: title?.isNotEmpty == true ? title! : resource.name,
      gateUrl: resource.url,
      createdAt: DateTime.now(),
      totalBytes: ResourceGateResolver.parseHumanBytes(resource.size) ?? 0,
    );
    _tasks.insert(0, task);
    notifyListeners();
    await _persist();
    unawaited(_resolveAndStart(task));
  }

  /// Queues a direct URL without a gate. Used by tests and saved links.
  Future<DownloadTask> enqueueDirect({
    required String title,
    required String url,
    String? fileName,
    String referer = '',
    String gateUrl = '',
  }) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    final name = fileName ?? _fileNameFromUrl(url, title);
    final task = DownloadTask(
      id: id,
      title: title,
      gateUrl: gateUrl,
      createdAt: DateTime.now(),
      url: url,
      referer: referer,
      fileName: _sanitizeFileName(name),
    );
    _preparePaths(task);
    _tasks.insert(0, task);
    notifyListeners();
    await _persist();
    unawaited(_run(task));
    return task;
  }

  Future<void> _resolveAndStart(DownloadTask task) async {
    try {
      final resolved = await _resolver.resolve(task.gateUrl);
      if (!_tasks.contains(task)) return;
      task.url = resolved.url;
      task.referer = resolved.referer;
      if (resolved.totalBytes > 0) task.totalBytes = resolved.totalBytes;
      task.fileName = _sanitizeFileName(_fileNameFromUrl(resolved.url, task.title));
      _preparePaths(task);
      await _run(task);
    } on ResourceGateException catch (error) {
      if (!_tasks.contains(task)) return;
      task.status = DownloadStatus.failed;
      task.error = error.message;
      notifyListeners();
      await _persist();
    } catch (_) {
      if (!_tasks.contains(task)) return;
      task.status = DownloadStatus.failed;
      task.error = 'The download could not be started. Try again.';
      notifyListeners();
      await _persist();
    }
  }

  void _preparePaths(DownloadTask task) {
    final dir = Directory(settings.downloadFolder);
    var name = task.fileName.isEmpty ? 'cinemacore-download' : task.fileName;
    var target = '${dir.path}${Platform.pathSeparator}$name';
    const partSuffix = '.part';
    // A different task must not overwrite an existing finished file.
    var counter = 1;
    while (File(target).existsSync() &&
        !File('$target$partSuffix').existsSync() &&
        task.status == DownloadStatus.resolving) {
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      counter++;
      name = '$base ($counter)$ext';
      target = '${dir.path}${Platform.pathSeparator}$name';
    }
    task.fileName = name;
    task.savePath = target;
    task.partPath = '$target$partSuffix';
  }

  Future<void> _run(DownloadTask task) async {
    if (!_tasks.contains(task)) return;
    task.status = DownloadStatus.downloading;
    task.error = null;
    task.speedBps = 0;
    notifyListeners();
    await _persist();

    IOSink? sink;
    try {
      final part = File(task.partPath);
      await part.parent.create(recursive: true);
      var offset = await part.exists() ? await part.length() : 0;
      task.receivedBytes = offset;
      if (task.totalBytes > 0 && offset >= task.totalBytes) {
        await _complete(task);
        return;
      }

      final request = http.Request('GET', Uri.parse(task.url))
        ..headers['User-Agent'] = 'Mozilla/5.0';
      if (task.referer.isNotEmpty) request.headers['Referer'] = task.referer;
      if (offset > 0) request.headers['Range'] = 'bytes=$offset-';

      final response = await _client.send(request);
      if (response.statusCode == 416) {
        await _complete(task);
        return;
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw Exception('The server refused the download (${response.statusCode}).');
      }
      if (response.statusCode == 200 && offset > 0) {
        // The server ignored Range; restart rather than glue a prefix to a full copy.
        offset = 0;
        task.receivedBytes = 0;
        await part.writeAsBytes(const []);
      }
      if (response.statusCode == 206) {
        final range = response.headers['content-range'] ?? '';
        final totalMatch = RegExp(r'/(\d+)$').firstMatch(range);
                final total = int.tryParse(totalMatch?.group(1) ?? '');
        if (total != null && total > 0) task.totalBytes = total;
        final contentLength = response.contentLength;
        if (contentLength != null && contentLength > 0) {
          task.totalBytes = offset + contentLength;
        }
      } else {
        final contentLength = response.contentLength;
        if (contentLength != null && contentLength > 0) {
          task.totalBytes = contentLength;
        }
      }
      task.receivedBytes = offset;

      sink = part.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
      final flushTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        unawaited(sink?.flush());
      });
      final completer = Completer<void>();
      late final _Active active;
      final lastTick = Stopwatch()..start();
      var tickBytes = 0;

      final subscription = response.stream.listen(
        (chunk) {
          sink?.add(chunk);
          task.receivedBytes += chunk.length;
          tickBytes += chunk.length;
          if (lastTick.elapsedMilliseconds >= 500) {
            task.speedBps =
                tickBytes / (lastTick.elapsedMilliseconds / 1000.0);
            tickBytes = 0;
            lastTick.reset();
          }
          _throttledPersist();
          notifyListeners();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) completer.completeError(error, stackTrace);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      active = _Active(subscription);
      _active[task.id] = active;
      try {
        await completer.future;
      } finally {
        flushTimer.cancel();
      }
      _active.remove(task.id);
      await sink.close();
      sink = null;

      if (active.stopReason != null) {
        task.speedBps = 0;
        // Pause/cancel already set the status; keep the committed prefix.
        task.receivedBytes = await part.exists() ? await part.length() : task.receivedBytes;
        notifyListeners();
        await _persist();
        return;
      }
      await _complete(task);
    } catch (error) {
      _active.remove(task.id);
      try {
        await sink?.close();
      } catch (_) {}
      if (!_tasks.contains(task)) return;
      if (task.status == DownloadStatus.downloading) {
        task.status = DownloadStatus.failed;
        task.error = _friendlyError(error);
        task.speedBps = 0;
      }
      notifyListeners();
      await _persist();
    }
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('Connection')) {
      return 'No connection while downloading. Resume when online.';
    }
    if (text.contains('TimeoutException')) {
      return 'The download server stopped answering. Tap Resume.';
    }
    if (text.startsWith('Exception: ')) return text.substring(11);
    return 'The download stopped. Tap Resume to continue.';
  }

  Future<void> _complete(DownloadTask task) async {
    final part = File(task.partPath);
    try {
      if (await part.exists()) {
        var target = task.savePath;
        if (await File(target).exists()) {
          final dot = task.fileName.lastIndexOf('.');
          final base = dot > 0 ? task.fileName.substring(0, dot) : task.fileName;
          final ext = dot > 0 ? task.fileName.substring(dot) : '';
          var counter = 2;
          while (await File(target).exists()) {
            target = '${Directory(settings.downloadFolder).path}${Platform.pathSeparator}$base ($counter)$ext';
            counter++;
          }
          task.savePath = target;
          task.fileName = '$base (${counter - 1})$ext';
        }
        await part.rename(task.savePath);
        task.receivedBytes = await File(task.savePath).length();
        if (task.totalBytes <= 0) task.totalBytes = task.receivedBytes;
      }
      task.status = DownloadStatus.completed;
      task.error = null;
      task.speedBps = 0;
    } catch (_) {
      task.status = DownloadStatus.failed;
      task.error = 'The file was downloaded but could not be saved.';
    }
    notifyListeners();
    await _persist();
  }

  Future<void> pause(DownloadTask task) async {
    if (task.status != DownloadStatus.downloading) return;
    task.status = DownloadStatus.paused;
    task.speedBps = 0;
    notifyListeners();
    final active = _active.remove(task.id);
    if (active != null) {
      await active.stop('paused');
    }
    await _persist();
  }

  Future<void> resume(DownloadTask task) async {
    if (task.isActive || task.status == DownloadStatus.completed) return;
    if (task.url.isEmpty) {
      if (task.gateUrl.isEmpty) return;
      task.status = DownloadStatus.resolving;
      task.error = null;
      notifyListeners();
      unawaited(_resolveAndStart(task));
      return;
    }
    if (task.savePath.isEmpty || task.partPath.isEmpty) _preparePaths(task);
    unawaited(_run(task));
  }

  Future<void> cancel(DownloadTask task) async {
    if (task.status == DownloadStatus.completed) return;
    task.status = DownloadStatus.cancelled;
    task.speedBps = 0;
    notifyListeners();
    final active = _active.remove(task.id);
    if (active != null) {
      await active.stop('cancelled');
    }
    await _persist();
  }

  Future<void> remove(DownloadTask task) async {
    final active = _active.remove(task.id);
    if (active != null) {
      task.status = DownloadStatus.cancelled;
      await active.stop('cancelled');
    }
    _tasks.remove(task);
    if (task.status != DownloadStatus.completed && task.partPath.isNotEmpty) {
      try {
        final part = File(task.partPath);
        if (await part.exists()) await part.delete();
      } catch (_) {}
    }
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final now = DateTime.now();
    if (now.difference(_lastPersist).inMilliseconds < 500) return;
    _lastPersist = now;
    try {
      await Directory(settings.stateDir).create(recursive: true);
      final tmp = File('${_manifestFile.path}.tmp');
      await tmp.writeAsString(
        jsonEncode(_tasks.map((t) => t.toJson()).toList(growable: false)),
      );
      await tmp.rename(_manifestFile.path);
    } catch (_) {
      // Best-effort manifest.
    }
  }

  Future<void> _throttledPersist() => _persist();

  static String _fileNameFromUrl(String url, String fallbackTitle) {
    try {
      final uri = Uri.parse(url);
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isNotEmpty) {
        final name = Uri.decodeComponent(segments.last);
        if (name.isNotEmpty) return name;
      }
    } catch (_) {}
    final base = fallbackTitle.trim().isEmpty ? 'cinemacore-download' : fallbackTitle.trim();
    return '$base.mkv';
  }

  static String _sanitizeFileName(String name) {
    var cleaned = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      cleaned = 'cinemacore-download.mkv';
    }
    if (cleaned.length > 180) cleaned = cleaned.substring(cleaned.length - 180);
    return cleaned;
  }
}
