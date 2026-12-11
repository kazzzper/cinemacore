import CinemacoreCore
import SwiftUI

/// The seconds between the launch screen and the first frame of content.
///
/// Static and unbranded beyond the mark, because the launch screen is not a
/// branding moment: iOS replaces it almost immediately, and Apple's guidance is
/// that it should look like the screen it hands over to. The tagline, glow and
/// keyframe choreography that used to live here made launching slower than the
/// app and added nothing the viewer asked for.
struct SplashView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            theme.background.color.ignoresSafeArea()

            CinemacoreMark(
                size: 104,
                ringColor: theme.textPrimary.color,
                playColor: theme.brand.color
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cinemacore")
    }
}
