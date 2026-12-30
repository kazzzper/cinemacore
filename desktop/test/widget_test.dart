import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:cinemacore_desktop/core/api_client.dart';
import 'package:cinemacore_desktop/core/app_config.dart';
import 'package:cinemacore_desktop/core/app_services.dart';
import 'package:cinemacore_desktop/core/download_manager.dart';
import 'package:cinemacore_desktop/core/settings.dart';
import 'package:cinemacore_desktop/core/sidecar_service.dart';
import 'package:cinemacore_desktop/theme/cinema_theme.dart';
import 'package:cinemacore_desktop/ui/desktop_shell.dart';

MockClient _mockApi() {
  return MockClient((request) async {
    switch (request.url.path) {
      case '/v1/home':
        return http.Response(
          jsonEncode({
            'sections': [
              {
                'title': 'Trending',
                'items': [
                  {'id': '1', 'title': 'Dune', 'year': 2021, 'poster': ''},
                  {'id': '2', 'title': 'Arrival', 'year': 2016, 'poster': ''},
                ],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      case '/v1/search/trending':
        return http.Response(
          jsonEncode({'items': ['dune', 'arrival']}),
          200,
          headers: {'content-type': 'application/json'},
        );
      case '/health':
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      default:
        return http.Response(jsonEncode({'code': 'not_found', 'message': 'not found'}), 404);
    }
  });
}

Future<AppServices> _services() async {
  final temp = await Directory.systemTemp.createTemp('cinemacore_widget_test');
  final settings = await DesktopSettings.load(
    stateDir: '${temp.path}${Platform.pathSeparator}state',
    downloadFolder: '${temp.path}${Platform.pathSeparator}downloads',
  );
  final api = CinemacoreApiClient(
    baseUri: Uri.parse('http://127.0.0.1:8080'),
    client: _mockApi(),
  );
  final downloads = DownloadManager(settings: settings, client: _mockApi());
  return AppServices(
    sidecar: SidecarService(),
    api: api,
    settings: settings,
    downloads: downloads,
  );
}

void main() {
  testWidgets('DesktopShell renders wide sidebar, rails and core badge', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final services = (await tester.runAsync(_services))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: CinemaTheme.build(),
        home: DesktopShell(services: services),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Home'), findsWidgets);
    expect(find.text('Search'), findsWidgets);
    expect(find.text('Downloads'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Core: stopped'), findsOneWidget);
    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('Dune'), findsWidgets);
    expect(AppConfig.displayVersion, 'v0.0.0-dev (1) local');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async => services.downloads.dispose());
  });

  testWidgets('DesktopShell uses a bottom bar in a compact window', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final services = (await tester.runAsync(_services))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: CinemaTheme.build(),
        home: DesktopShell(services: services),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async => services.downloads.dispose());
  });
}
