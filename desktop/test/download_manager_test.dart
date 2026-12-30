import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinemacore_desktop/core/download_manager.dart';
import 'package:cinemacore_desktop/core/settings.dart';
import 'package:cinemacore_desktop/core/subtitle_timing.dart';

void main() {
  test('resumes a partial file with an HTTP Range request', () async {
    final temp = await Directory.systemTemp.createTemp('cinemacore_dl_test');
    addTearDown(() => temp.delete(recursive: true));
    final downloadsDir = '${temp.path}${Platform.pathSeparator}downloads';
    await Directory(downloadsDir).create(recursive: true);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    String? rangeHeader;
    server.listen((request) async {
      rangeHeader = request.headers.value('range');
      if (rangeHeader == 'bytes=5-') {
        request.response.statusCode = 206;
        request.response.headers.set('content-range', 'bytes 5-10/11');
        request.response.headers.set('content-length', '6');
        request.response.add(utf8.encode(' world'));
      } else {
        request.response.statusCode = 200;
        request.response.add(utf8.encode('hello world'));
      }
      await request.response.close();
    });

    final settings = await DesktopSettings.load(
      stateDir: '${temp.path}${Platform.pathSeparator}state',
      downloadFolder: downloadsDir,
    );
    final manager = DownloadManager(settings: settings);
    addTearDown(manager.dispose);

    final part = File('$downloadsDir${Platform.pathSeparator}movie.bin.part');
    await part.writeAsBytes(utf8.encode('hello'));

    final task = await manager.enqueueDirect(
      title: 'Movie',
      url: 'http://127.0.0.1:${server.port}/movie.bin',
      fileName: 'movie.bin',
    );

    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (task.status != DownloadStatus.completed && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(task.status, DownloadStatus.completed, reason: task.error ?? '');
    expect(rangeHeader, 'bytes=5-');
    final saved = File('$downloadsDir${Platform.pathSeparator}movie.bin');
    expect(saved.existsSync(), isTrue);
    expect(await saved.readAsString(), 'hello world');
    expect(part.existsSync(), isFalse);
    expect(task.totalBytes, 11);
    expect(task.receivedBytes, 11);
  });

  test('settings persist resume points, watchlist and subtitle timing', () async {
    final temp = await Directory.systemTemp.createTemp('cinemacore_settings_test');
    addTearDown(() => temp.delete(recursive: true));
    final stateDir = '${temp.path}${Platform.pathSeparator}state';
    final settings = await DesktopSettings.load(
      stateDir: stateDir,
      downloadFolder: '${temp.path}${Platform.pathSeparator}dl',
    );
    settings.recordResume(
      subjectId: 'title-1',
      title: 'Dune',
      poster: '',
      position: 120,
      duration: 600,
      season: 1,
      episode: 2,
    );
    expect(settings.resumeFor('title-1', 1, 2)?.position, 120);
    settings.setSubtitleTiming('title-1|en|provider', const SubtitleTiming(offset: 0.3, rate: 1.02));
    settings.setDefaultQuality('720');
    settings.setResourceDetectorsEnabled(false);
    await settings.save();

    final reloaded = await DesktopSettings.load(
      stateDir: stateDir,
      downloadFolder: '${temp.path}${Platform.pathSeparator}dl',
    );
    expect(reloaded.resumeFor('title-1', 1, 2)?.position, 120);
    expect(reloaded.timingFor('title-1|en|provider').offset, closeTo(0.3, 1e-9));
    expect(reloaded.timingFor('title-1|en|provider').rate, closeTo(1.02, 1e-9));
    expect(reloaded.defaultQuality, '720');
    expect(reloaded.resourceDetectorsEnabled, isFalse);
    // Finishing the title clears its resume point.
    reloaded.recordResume(
      subjectId: 'title-1',
      title: 'Dune',
      position: 599,
      duration: 600,
      season: 1,
      episode: 2,
    );
    expect(reloaded.resumeFor('title-1', 1, 2), isNull);
  });

  test('a cancelled download keeps its partial file for resume', () async {
    final temp = await Directory.systemTemp.createTemp('cinemacore_cancel_test');
    addTearDown(() => temp.delete(recursive: true));
    final downloadsDir = '${temp.path}${Platform.pathSeparator}downloads';
    await Directory(downloadsDir).create(recursive: true);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final gate = Completer<void>();
    server.listen((request) async {
      request.response.bufferOutput = false;
      request.response.statusCode = 200;
      request.response.add(utf8.encode('partial'));
      await request.response.flush();
      // Hold the connection open so the task is still downloading.
      await gate.future;
      try {
        await request.response.close();
      } catch (_) {
        // The client cancels the request when paused.
      }
    });

    final settings = await DesktopSettings.load(
      stateDir: '${temp.path}${Platform.pathSeparator}state',
      downloadFolder: downloadsDir,
    );
    final manager = DownloadManager(settings: settings);
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      manager.dispose();
    });
    final task = await manager.enqueueDirect(
      title: 'Slow',
      url: 'http://127.0.0.1:${server.port}/slow.bin',
      fileName: 'slow.bin',
    );
    final part = File('$downloadsDir${Platform.pathSeparator}slow.bin.part');
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (DateTime.now().isBefore(deadline)) {
      if (part.existsSync() && part.lengthSync() > 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(part.existsSync() && part.lengthSync() > 0, isTrue,
        reason: 'status=${task.status} error=${task.error} received=${task.receivedBytes}');
    await manager.pause(task);
    expect(task.status, DownloadStatus.paused);
    expect(part.existsSync(), isTrue);
    expect(part.lengthSync(), greaterThan(0));
    gate.complete();
  });
}
