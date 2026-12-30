/// Caption timing correction shared with iOS `SubtitleTiming.swift` and the
/// Android implementation. Vectors live in `contracts/subtitle-timing-vectors.json`.
class SubtitleTiming {
  const SubtitleTiming({this.offset = 0, this.rate = 1});

  /// Seconds; positive shows the caption later.
  final double offset;

  /// 1 is untimed; above 1 slows a track that runs ahead of the picture.
  final double rate;

  static const SubtitleTiming identity = SubtitleTiming();
  static const double offsetLimit = 30.0;
  static const double rateMin = 0.90;
  static const double rateMax = 1.10;
  static const double step = 0.1;
  static const double rateStep = 0.01;
  static const double minimumCalibrationSpan = 60.0;

  bool get isIdentity => offset.abs() < 0.05 && (rate - 1).abs() < 0.0005;

  /// The subtitle-document time that belongs at a media position.
  double subtitleTimeFor(double position) => (position - offset) / rate;

  /// How far the caption on screen is from where it belongs.
  double delayAt(double position) => position - subtitleTimeFor(position);

  SubtitleTiming clamped() => SubtitleTiming(
        offset: offset.clamp(-offsetLimit, offsetLimit).toDouble(),
        rate: rate.clamp(rateMin, rateMax).toDouble(),
      );

  SubtitleTiming nudgedOffset(double delta) =>
      SubtitleTiming(offset: offset + delta, rate: rate).clamped();

  SubtitleTiming nudgedRate(double delta) =>
      SubtitleTiming(offset: offset, rate: rate + delta).clamped();

  /// The timing that reproduces two observed delays.
  static SubtitleTiming? calibrated({
    required double positionA,
    required double delayA,
    required double positionB,
    required double delayB,
  }) {
    final span = positionB - positionA;
    if (span < minimumCalibrationSpan) return null;
    final drift = delayB - delayA;
    final scaled = span - drift;
    if (scaled <= 0) return null;
    final rate = span / scaled;
    final offset = positionA - rate * (positionA - delayA);
    final timing = SubtitleTiming(offset: offset, rate: rate).clamped();
    return timing.isIdentity ? null : timing;
  }

  /// One correction per title, language and source.
  static String key({
    required String subjectId,
    required String language,
    String source = 'provider',
  }) {
    final lang = language.trim().toLowerCase();
    return '$subjectId|$lang|$source';
  }

  Map<String, dynamic> toJson() => {'offset': offset, 'rate': rate};

  factory SubtitleTiming.fromJson(Map<String, dynamic> json) => SubtitleTiming(
        offset: (json['offset'] as num?)?.toDouble() ?? 0,
        rate: (json['rate'] as num?)?.toDouble() ?? 1,
      ).clamped();

  @override
  bool operator ==(Object other) =>
      other is SubtitleTiming && other.offset == offset && other.rate == rate;

  @override
  int get hashCode => Object.hash(offset, rate);

  @override
  String toString() => 'SubtitleTiming(offset: $offset, rate: $rate)';
}
