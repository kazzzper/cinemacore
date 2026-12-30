import 'dart:io';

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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  CinemaTheme.configureImageCache();

  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      minimumSize: Size(520, 560),
      size: Size(1440, 900),
      center: true,
      title: 'Cinemacore',
      backgroundColor: CinemaColors.canvas,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  final sidecar = SidecarService();
  await sidecar.start();
  final settings = await DesktopSettings.load();
  final api = CinemacoreApiClient(
    baseUri: sidecar.baseUri ?? Uri.parse('http://127.0.0.1:8080'),
  );
  final downloads = DownloadManager(settings: settings);
  await downloads.load();
  final services = AppServices(
    sidecar: sidecar,
    api: api,
    settings: settings,
    downloads: downloads,
  );

  runApp(CinemacoreDesktopApp(services: services));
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
  }

  @override
  void onWindowClose() {
    _shutdown();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _shutdown();
    widget.services.downloads.dispose();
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
