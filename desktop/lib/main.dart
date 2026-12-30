import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'core/api_client.dart';
import 'core/app_services.dart';
import 'core/download_manager.dart';
import 'core/settings.dart';
import 'core/sidecar_service.dart';
import 'theme/cinema_theme.dart';
import 'ui/desktop_shell.dart';

void _logCrash(String source, Object error, StackTrace? stack) {
  try {
    final dir = Directory(DesktopSettings.defaultStateDir());
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}desktop.log');
    final line = '[${DateTime.now().toIso8601String()}] [$source] $error\n${stack ?? ''}\n';
    file.writeAsStringSync(line, mode: FileMode.append);
  } catch (_) {
    // Logging must never throw.
  }
}

Future<void> main() async {
  await runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      _logCrash('FlutterError', details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _logCrash('PlatformDispatcher', error, stack);
      return true;
    };

    MediaKit.ensureInitialized();
    CinemaTheme.configureImageCache();

    final sidecar = SidecarService();
    final settings = await DesktopSettings.load();
    final api = CinemacoreApiClient(baseUri: Uri.parse('http://127.0.0.1:8080'));
    final downloads = DownloadManager(settings: settings);
    final services = AppServices(
      sidecar: sidecar,
      api: api,
      settings: settings,
      downloads: downloads,
    );

    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      const options = WindowOptions(
        minimumSize: Size(560, 600),
        size: Size(1280, 760),
        center: true,
        title: 'Cinemacore',
        backgroundColor: CinemaColors.canvas,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    }

    runApp(CinemacoreDesktopApp(services: services));

    // Start background services after the first frame is painting so the window
    // never stalls or appears frozen on slower machines.
    unawaited(() async {
      await downloads.load();
      await sidecar.start();
      api.updateBaseUri(sidecar.baseUri ?? Uri.parse('http://127.0.0.1:8080'));
    }());
  }, (error, stack) {
    _logCrash('Zone', error, stack);
  });
}

class CinemacoreDesktopApp extends StatefulWidget {
  const CinemacoreDesktopApp({super.key, required this.services});

  final AppServices services;

  @override
  State<CinemacoreDesktopApp> createState() => _CinemacoreDesktopAppState();
}

class _CinemacoreDesktopAppState extends State<CinemacoreDesktopApp> with WindowListener {
  bool _shuttingDown = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  Future<void> _shutdown() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    await widget.services.sidecar.stop();
    widget.services.downloads.dispose();
  }

  @override
  Future<void> onWindowClose() async {
    await _shutdown();
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      await windowManager.destroy();
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    unawaited(_shutdown());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cinemacore',
      debugShowCheckedModeBanner: false,
      theme: CinemaTheme.build(),
      home: DesktopShell(services: widget.services),
    );
  }
}
