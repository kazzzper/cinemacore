import 'dart:math' as math;

/// Responsive layout metrics for windowed (`560px`) through 4K (`3840px`) desktop screens.
/// Built on an 8px spacing scale so paddings stay proportional across every pane.
class LayoutMetrics {
  LayoutMetrics(this.width);

  final double width;

  bool get compact => width < 700;
  bool get medium => width >= 700 && width < 1160;
  bool get wide => width >= 1160;
  bool get ultra => width >= 2000;

  /// Horizontal page padding inside the content pane.
  double get gutter => compact ? 16 : wide ? 32 : 24;

  /// Vertical gap between major sections.
  double get sectionGap => compact ? 20 : 28;

  double get posterWidth => ultra ? 196 : wide ? 164 : compact ? 128 : 148;

  double get posterHeight => posterWidth * 1.5;

  double get contentMaxWidth => ultra ? 2160 : 1480;

  double get heroHeight => compact ? 300 : ultra ? 440 : wide ? 380 : 340;

  double get cardGap => compact ? 12 : 16;

  int gridColumns(double availableWidth, {double minTile = 156}) {
    final tile = compact ? posterWidth : math.max(posterWidth, minTile);
    final gap = cardGap;
    return math.max(2, ((availableWidth + gap) / (tile + gap)).floor());
  }
}
