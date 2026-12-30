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
import 'package:cinemacore_desktop/core/resource_gate.dart';
import 'package:cinemacore_desktop/core/settings.dart';
import 'package:cinemacore_desktop/core/sidecar_service.dart';
import 'package:cinemacore_desktop/theme/cinema_theme.dart';
import 'package:cinemacore_desktop/ui/desktop_shell.dart';
import 'package:cinemacore_desktop/ui/layout.dart';

void main() {
  testWidgets('DesktopShell renders responsive navigation across breakpoints', (tester) async {
    late Directory tmp;
    late DesktopSettings settings;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('cinemacore_test_');
      settings = await DesktopSettings.load(
        stateDir: tmp.path,
        downloadFolder: '${tmp.path}/downloads',
      );
    });
    addTearDown(() async {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final sidecar = SidecarService();
    final mockHttp = MockClient((request) async {
      if (request.url.path == '/v1/home') {
        return http.Response(jsonEncode({'sections': []}), 200);
      }
      return http.Response(jsonEncode({'items': []}), 200);
    });
    final api = CinemacoreApiClient(
      baseUri: Uri.parse('http://127.0.0.1:8080'),
      client: mockHttp,
    );
    final downloads = DownloadManager(settings: settings);
    addTearDown(() {
      downloads.dispose();
      api.dispose();
    });
    final services = AppServices(
      sidecar: sidecar,
      api: api,
      settings: settings,
      downloads: downloads,
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: CinemaTheme.build(),
        home: DesktopShell(services: services),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('CINEMACORE'), findsOneWidget);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('My List'), findsOneWidget);
    expect(find.text('Rankings'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(AppConfig.displayVersion, 'desktop v0.0.1 · core v0.0.0-dev (1) local');
  });

  test('LayoutMetrics scales gutters and columns cleanly', () {
    final compact = LayoutMetrics(600);
    final medium = LayoutMetrics(960);
    final wide = LayoutMetrics(1440);
    final ultra = LayoutMetrics(2560);

    expect(compact.compact, isTrue);
    expect(compact.gutter, 16);
    expect(medium.gutter, 24);
    expect(wide.gutter, 32);
    expect(ultra.ultra, isTrue);
    expect(ultra.gridColumns(2200), greaterThan(compact.gridColumns(560)));
  });

  test('ResourceGateResolver parses DownloadWella form and direct link', () {
    const gateHtml = '''
      <form name="F1" method="POST">
        <input type="hidden" name="op" value="download2">
        <input type="hidden" name="id" value="abc123">
        <input type="hidden" name="referer" value="https://thenkiri.com/movie">
      </form>
    ''';
    final fields = ResourceGateResolver.parseGateForm(gateHtml);
    expect(fields, isNotNull);
    expect(fields!['op'], 'download2');
    expect(fields['id'], 'abc123');

    const answerHtml = '''
      <a href="https://dl01.downloadwella.com/d/xyz999/Movie.mkv">Download</a>
    ''';
    expect(
      ResourceGateResolver.parseDirectLink(answerHtml),
      'https://dl01.downloadwella.com/d/xyz999/Movie.mkv',
    );
  });
}
