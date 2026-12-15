import CinemacoreCore
import SwiftUI

/// The first-run walkthrough: the brand, what the app does, and the one choice
/// that changes how it behaves — which catalogue it reads.
///
/// Three pages, never more. The clip is the only motion, and it is skippable
/// from the first frame; the source choice is the same switch the Source &
/// Server Hub exposes, so a viewer who leaves it alone lands on MovieBox Normal
/// and can change it later without hunting.
struct OnboardingView: View {
    let app: AppModel

    @Environment(\.theme) private var theme
    @State private var page = 0
    @State private var source: CatalogResolver.SourceMode
    @State private var finishing = false

    init(app: AppModel) {
        self.app = app
        // A launch that has already resolved StreamHype keeps it preselected;
        // everyone else starts on the default, MovieBox Normal.
        _source = State(
            initialValue: app.settings.sourceMode == .streamHype ? .streamHype : .builtIn
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                intro.tag(Self.introPage)
                howItWorks.tag(Self.howPage)
                chooseSource.tag(Self.sourcePage)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            footer
        }
        .background(CinemaAtmosphere())
        .preferredColorScheme(.dark)
        .overlay(alignment: .topTrailing) {
            if page < Self.sourcePage {
                Button("Skip") { finish() }
                    .font(Typography.button)
                    .foregroundStyle(theme.textSecondary.color)
                    .frame(minWidth: Layout.minimumTarget, minHeight: Layout.minimumTarget)
                    .padding(.trailing, Layout.spacing3)
            }
        }
    }

    // MARK: - Pages

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing5) {
                SplashVideoView()
                    .aspectRatio(848.0 / 464.0, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radiusLarge, style: .continuous))
                    .padding(.top, Layout.spacing8)

                HStack(spacing: Layout.spacing3) {
                    CinemacoreMark(
                        size: 44,
                        ringColor: theme.textPrimary.color,
                        playColor: theme.brand.color
                    )
                    Wordmark(size: 26)
                }

                Text("Your cinema, in one place.")
                    .font(Typography.screenTitle)
                    .foregroundStyle(theme.textPrimary.color)
                    .fixedSize(horizontal: false, vertical: true)

                Text("A catalogue, a player and an offline library that live on this device. No account, no rooms, no noise.")
                    .font(Typography.body)
                    .foregroundStyle(theme.textSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Layout.spacing6)
            .padding(.bottom, Layout.spacing6)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome to Cinemacore")
    }

    private var howItWorks: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing6) {
                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    Text("Built to be watched.")
                        .font(Typography.screenTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    Text("Everything is one tap from the player.")
                        .font(Typography.body)
                        .foregroundStyle(theme.textSecondary.color)
                }

                feature(
                    icon: "play.rectangle.fill",
                    title: "Pick up where you stopped",
                    detail: "Every title remembers its position, and the next episode is one tap away."
                )
                feature(
                    icon: "arrow.down.circle.fill",
                    title: "Keep it offline",
                    detail: "Download an episode and it plays on a plane, with its captions."
                )
                feature(
                    icon: "captions.bubble.fill",
                    title: "Subtitles that fit",
                    detail: "Provider and community tracks, with timing you can nudge."
                )
                feature(
                    icon: "rectangle.stack.fill",
                    title: "A shelf you own",
                    detail: "Your watchlist and history stay on this device."
                )
            }
            .padding(.horizontal, Layout.spacing6)
            .padding(.top, Layout.spacing8)
            .padding(.bottom, Layout.spacing6)
        }
        .scrollIndicators(.hidden)
    }

    private var chooseSource: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing5) {
                VStack(alignment: .leading, spacing: Layout.spacing2) {
                    Text("Choose your catalogue")
                        .font(Typography.screenTitle)
                        .foregroundStyle(theme.textPrimary.color)
                    Text("Two ways in. You can switch any time in Settings → Source & Server Hub.")
                        .font(Typography.body)
                        .foregroundStyle(theme.textSecondary.color)
                        .fixedSize(horizontal: false, vertical: true)
                }

                sourceOption(
                    .builtIn,
                    title: "MovieBox Normal",
                    detail: "Signed on the device, straight to MovieBox. Titles play in the player and can be downloaded.",
                    icon: "bolt.horizontal.circle.fill",
                    recommended: true
                )
                sourceOption(
                    .streamHype,
                    title: "Stream Hype Web",
                    detail: "A catalogue from TMDB. Titles open in the in-app web player and cannot be downloaded.",
                    icon: "globe",
                    recommended: false
                )
            }
            .padding(.horizontal, Layout.spacing6)
            .padding(.top, Layout.spacing8)
            .padding(.bottom, Layout.spacing6)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: Layout.spacing4) {
            HStack(spacing: Layout.spacing2) {
                ForEach(0...Self.sourcePage, id: \.self) { index in
                    Capsule(style: .continuous)
                        .fill(index == page ? theme.brand.color : theme.separator.color)
                        .frame(width: index == page ? 22 : 7, height: 7)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: page)
            .accessibilityHidden(true)

            Button(action: advance) {
                Text(page == Self.sourcePage ? "Start watching" : "Continue")
                    .font(Typography.button)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(theme.brand.color, in: Capsule(style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(finishing)
            .opacity(finishing ? 0.6 : 1)
        }
        .padding(.horizontal, Layout.spacing6)
        .padding(.top, Layout.spacing3)
        .padding(.bottom, Layout.spacing4)
    }

    // MARK: - Pieces

    private func feature(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Layout.spacing4) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(theme.brand.color)
                .frame(width: 44, height: 44)
                .background(theme.surfaceElevated.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(theme.textPrimary.color)
                Text(detail)
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func sourceOption(
        _ mode: CatalogResolver.SourceMode,
        title: String,
        detail: String,
        icon: String,
        recommended: Bool
    ) -> some View {
        let selected = source == mode
        return Button {
            source = mode
        } label: {
            HStack(alignment: .top, spacing: Layout.spacing4) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(selected ? theme.brand.color : theme.textSecondary.color)
                    .frame(width: 40, height: 40)
                    .background(
                        (selected ? theme.brand.color.opacity(0.16) : theme.surfaceElevated.color),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: Layout.spacing2) {
                        Text(title)
                            .font(Typography.rowTitle)
                            .foregroundStyle(theme.textPrimary.color)
                        if recommended {
                            Text("RECOMMENDED")
                                .font(Typography.badge)
                                .foregroundStyle(theme.brand.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.brand.color.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(detail)
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? theme.brand.color : theme.separator.color)
            }
            .padding(Layout.spacing4)
            .background(
                (selected ? theme.surfaceElevated.color : theme.surface.color),
                in: RoundedRectangle(cornerRadius: Layout.radiusMedium, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.radiusMedium, style: .continuous)
                    .strokeBorder(
                        selected ? theme.brand.color.opacity(0.85) : Color.white.opacity(0.08),
                        lineWidth: selected ? 1.5 : 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Flow

    private func advance() {
        guard page == Self.sourcePage else {
            withAnimation(.easeInOut(duration: 0.25)) { page += 1 }
            return
        }
        finish()
    }

    /// The flag is written before the catalogue resolves, so a source that is
    /// slow or unreachable cannot bring the walkthrough back on the next launch
    /// — it surfaces in the Source & Server Hub instead.
    private func finish() {
        guard !finishing else { return }
        finishing = true
        Task { await app.completeOnboarding(sourceMode: source) }
    }

    private static let introPage = 0
    private static let howPage = 1
    private static let sourcePage = 2
}
