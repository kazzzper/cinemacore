import SwiftUI
import UIKit

/// The Cinemacore glass mark, taken from the brand artwork.
///
/// The same image the launcher icon is made from, so the boot screen, the
/// onboarding page and Settings can never drift from the installed icon.
/// The PNG sits at the app bundle root (xtool.yml / Copy Root Resources), not
/// in an asset catalog, so it must be loaded from disk; `Image("BrandLogo")`
/// only resolves catalog assets on iOS.
struct BrandLogo: View {
    var size: CGFloat = 96

    var body: some View {
        Group {
            if let image = Self.image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let image: UIImage? = {
        guard let url = Bundle.main.url(forResource: "BrandLogo", withExtension: "png") else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }()
}
