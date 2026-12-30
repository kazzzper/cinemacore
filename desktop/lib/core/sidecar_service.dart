import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'app_config.dart';

enum SidecarStatus { stopped, starting, running, unavailable }

/// Manages the local Go `cinemacore` server sidecar on `127.0.0.1`.
class SidecarService extends ChangeNotifier {
  Process? _process;
  Uri? _baseUri;
  SidecarStatus _status = SidecarStatus.stopped;
  String? _lastError;
  final List<String> _logLines = [];

  SidecarStatus get status => _status;
  Uri? get baseUri => _baseUri;
  String? get lastError => _lastError;
  List<String> get logLines => List.unmodifiable(_logLines);

  /// Picks an available loopback port, spawns the Go server if present, and
  /// polls `/health` until ready.
  Future<void> start({Map<String, String> env = const {}}) async {
    if (_status == SidecarStatus.starting || _status == SidecarStatus.running) {
      return;
    }
    _status = SidecarStatus.starting;
    _lastError = null;
    _logLines.clear();
    notifyListeners();

    try {
      final binary = _resolveBinaryPath();
      if (binary == null) {
        final existing = Uri.parse('http://127.0.0.1:8080');
        _baseUri = existing;
        final healthy = await _waitForHealth(existing);
        _status = healthy ? SidecarStatus.running : SidecarStatus.unavailable;
        _lastError = healthy
            ? null
            : 'Go sidecar binary not found. Set CINEMACORE_SIDECAR_PATH or bundle cinemacore next to the app.';
        notifyListeners();
        return;
      }

      final port = await _findFreePort();
      final mergedEnv = <String, String>{
        ...Platform.environment,
        'CINEMACORE_RESOURCES': 'thenkiri',
        ...env,
        'CINEMACORE_ADDR': '127.0.0.1:$port',
      };
      final specPath = _resolveSpecPath();
      if (specPath != null) mergedEnv['CINEMACORE_SPEC'] = specPath;

      _process = await Process.start(binary, const [], environment: mergedEnv);
      _process!.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      _process!.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      unawaited(_process!.exitCode.then((code) {
        if (_status == SidecarStatus.running) {
          _process = null;
          _status = SidecarStatus.unavailable;
          _lastError = 'The local server stopped unexpectedly (exit $code).';
          notifyListeners();
        }
      }));

      _baseUri = Uri.parse('http://127.0.0.1:$port');
      final healthy = await _waitForHealth(_baseUri!);
      _status = healthy ? SidecarStatus.running : SidecarStatus.unavailable;
      if (!healthy) {
        _lastError = 'Sidecar failed to respond on /health.';
      }
      notifyListeners();
    } catch (error) {
      _status = SidecarStatus.unavailable;
      _lastError = error.toString();
      notifyListeners();
    }
  }

  void _appendLog(String line) {
    if (line.trim().isEmpty) return;
    _logLines.add(line);
    if (_logLines.length > 60) _logLines.removeAt(0);
  }

  /// Stops the sidecar cleanly on app exit or settings reload.
  Future<void> stop() async {
    final proc = _process;
    _process = null;
    _status = SidecarStatus.stopped;
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
      await proc.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          proc.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    }
    notifyListeners();
  }

  String? _resolveBinaryPath() {
    if (AppConfig.sidecarPath.isNotEmpty) {
      final configured = File(AppConfig.sidecarPath);
      if (configured.existsSync()) return configured.path;
    }
    final name = Platform.isWindows ? 'cinemacore.exe' : 'cinemacore';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir${Platform.pathSeparator}$name',
      '$exeDir${Platform.pathSeparator}..${Platform.pathSeparator}$name',
      '${Directory.current.path}${Platform.pathSeparator}$name',
      '${Directory.current.path}${Platform.pathSeparator}bin${Platform.pathSeparator}$name',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    for (final dir in (Platform.environment['PATH'] ?? '').split(Platform.isWindows ? ';' : ':')) {
      if (dir.isEmpty) continue;
      final candidate = '$dir${Platform.pathSeparator}$name';
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  String? _resolveSpecPath() {
    final name = Platform.pathSeparator == '\\'
        ? 'contracts\\openapi.yaml'
        : 'contracts/openapi.yaml';
    final candidates = <String>[
      '${Directory.current.path}${Platform.pathSeparator}$name',
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}$name',
      '${Directory.current.path}${Platform.pathSeparator}..${Platform.pathSeparator}$name',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  Future<int> _findFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  Future<bool> _waitForHealth(Uri base) async {
    final healthUri = base.resolve('/health');
    for (var i = 0; i < 30; i++) {
      try {
        final res = await http.get(healthUri).timeout(const Duration(milliseconds: 300));
        if (res.statusCode == 200) return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }
}
