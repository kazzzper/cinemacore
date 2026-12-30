import 'dart:math' as math;

/// Responsive thresholds for windowed through 4K windows.
class LayoutMetrics {
  LayoutMetrics(this.width);

  final double width;

  bool get compact => width < 720;
  bool get wide => width >= 1200;
  bool get ultra => width >= 2200;

  double get gutter => compact ? 16 : wide ? 32 : 24;

  double get posterWidth => ultra ? 216 : wide ? 176 : compact ? 124 : 148;

  double get posterHeight => posterWidth * 1.5;

  double get contentMaxWidth => ultra ? 2400 : 1600;

  double get heroHeight => compact ? 320 : ultra ? 480 : wide ? 420 : 360;

  double get scale => ultra ? 1.12 : wide ? 1.0 : compact ? 0.92 : 0.96;

  int gridColumns(double availableWidth, {double minTile = 160}) {
    final tile = compact ? posterWidth : math.max(posterWidth, minTile);
    final gap = 16.0;
    return math.max(2, ((availableWidth + gap) / (tile + gap)).floor());
  }
}
