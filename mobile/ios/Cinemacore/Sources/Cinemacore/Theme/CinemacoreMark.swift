import SwiftUI

/// The Cinemacore mark: an aperture ring closed around a play core.
///
/// Drawn rather than shipped as a bitmap so the same geometry is crisp on the
/// splash, in empty states, and at any Dynamic Type size. The numbers are the
/// 100-unit space used by `scripts/brand-assets`; change one, change both.
struct CinemacoreMark: View {
    /// The square the mark is drawn in, in points.
    var size: CGFloat = 96
    var ringColor: Color = .white
    var playColor: Color = .red

    private static let outerRadius: CGFloat = 34
    private static let ringStroke: CGFloat = 9.6
    private static let opening: CGFloat = 40
    private static let triangle: [(CGFloat, CGFloat)] = [
        (39.5, 34), (39.5, 66), (65, 50),
    ]

    var body: some View {
        Canvas { context, canvas in
            let unit = min(canvas.width, canvas.height) / 100
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)

            var ring = Path()
            ring.addArc(
                center: center,
                radius: (Self.outerRadius - Self.ringStroke / 2) * unit,
                startAngle: .degrees(Double(Self.opening)),
                endAngle: .degrees(Double(360 - Self.opening)),
                clockwise: false
            )
            context.stroke(
                ring,
                with: .color(ringColor),
                style: StrokeStyle(lineWidth: Self.ringStroke * unit, lineCap: .butt)
            )

            var play = Path()
            for (index, point) in Self.triangle.enumerated() {
                let scaled = CGPoint(
                    x: center.x + (point.0 - 50) * unit,
                    y: center.y + (point.1 - 50) * unit
                )
                if index == 0 { play.move(to: scaled) } else { play.addLine(to: scaled) }
            }
            play.closeSubpath()
            context.fill(play, with: .color(playColor))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
