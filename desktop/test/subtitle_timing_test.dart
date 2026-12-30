import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinemacore_desktop/core/subtitle_timing.dart';

void main() {
  final vectors = jsonDecode(
    File('../contracts/subtitle-timing-vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('mapping vectors agree with the shared file', () {
    final mappings = vectors['mappings'] as List<dynamic>;
    for (final raw in mappings.whereType<Map<String, dynamic>>()) {
      final timing = SubtitleTiming(
        offset: (raw['offset'] as num).toDouble(),
        rate: (raw['rate'] as num).toDouble(),
      );
      final position = (raw['position'] as num).toDouble();
      expect(
        timing.subtitleTimeFor(position),
        closeTo((raw['subtitleTime'] as num).toDouble(), 1e-9),
        reason: raw['name'] as String,
      );
      expect(
        timing.delayAt(position),
        closeTo((raw['delay'] as num).toDouble(), 1e-9),
        reason: raw['name'] as String,
      );
    }
  });

  test('calibration vectors agree with the shared file', () {
    final calibrations = vectors['calibrations'] as List<dynamic>;
    for (final raw in calibrations.whereType<Map<String, dynamic>>()) {
      final name = raw['name'] as String;
      final timing = SubtitleTiming.calibrated(
        positionA: (raw['positionA'] as num).toDouble(),
        delayA: (raw['delayA'] as num).toDouble(),
        positionB: (raw['positionB'] as num).toDouble(),
        delayB: (raw['delayB'] as num).toDouble(),
      );
      if (raw['offset'] == null || raw['rate'] == null) {
        expect(timing, isNull, reason: name);
      } else {
        expect(timing, isNotNull, reason: name);
        expect(timing!.offset, closeTo((raw['offset'] as num).toDouble(), 1e-9), reason: name);
        expect(timing.rate, closeTo((raw['rate'] as num).toDouble(), 1e-9), reason: name);
      }
    }
  });

  test('offset and rate nudges clamp and persist by title, language and source', () {
    var timing = SubtitleTiming.identity.nudgedOffset(0.1);
    expect(timing.offset, closeTo(0.1, 1e-9));
    timing = timing.nudgedRate(0.02);
    expect(timing.rate, closeTo(1.02, 1e-9));
    final clamped = timing.nudgedRate(5).nudgedOffset(-100);
    expect(clamped.offset, -SubtitleTiming.offsetLimit);
    expect(clamped.rate, SubtitleTiming.rateMax);
    expect(SubtitleTiming.key(subjectId: 'A', language: 'EN'), 'A|en|provider');
    expect(
      jsonDecode(jsonEncode(timing.toJson())),
      {'offset': closeTo(0.1, 1e-9), 'rate': closeTo(1.02, 1e-9)},
    );
  });
}
