import SwiftUI
import CinemacoreCore

/// Frosted micro-badge for quality, HDR, audio, or editorial tags (4K, HDR, SUB, NEW).
struct MetadataPill: View {
    let text: String
    var accent: Color? = nil

    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(accent ?? theme.textPrimary.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.surfaceElevated.color.opacity(0.82))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
            )
    }
}

/// Netflix-style Top 10 poster card with oversized stroke-outlined rank numeral.
struct Top10PosterView: View {
    let subject: Subject
    let rank: Int
    var posterWidth: CGFloat = 126

    @Environment(\.theme) private var theme

    private var posterHeight: CGFloat { posterWidth / Layout.posterAspectRatio }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterView(subject: subject, width: posterWidth, showsTitle: false)
                .padding(.leading, 26)

            RankNumeral(rank: rank)
                .offset(x: 0, y: 8)
        }
        .frame(width: posterWidth + 26, height: posterHeight, alignment: .bottomLeading)
    }
}

private struct RankNumeral: View {
    let rank: Int

    @Environment(\.theme) private var theme

    var body: some View {
        let label = "\(rank)"
        ZStack {
            Text(label)
                .font(.system(size: 84, weight: .black, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.85))
                .offset(x: -1.5, y: -1.5)
            Text(label)
                .font(.system(size: 84, weight: .black, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.85))
                .offset(x: 1.5, y: 1.5)
            Text(label)
                .font(.system(size: 84, weight: .black, design: .rounded))
                .foregroundStyle(theme.background.color)
        }
        .drawingGroup()
        .accessibilityHidden(true)
    }
}

/// Netflix x Apple TV+ 16:9 landscape Continue Watching card with centered Play & progress track.
struct ContinueWatchingCard: View {
    let subject: Subject
    let progress: Double
    var subtitle: String? = nil
    var width: CGFloat = 236
    var onMore: (() -> Void)? = nil

    @Environment(\.theme) private var theme

    private var height: CGFloat { width * 9.0 / 16.0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RemoteImage(url: subject.posterURL)
                    .frame(width: width, height: height)

                LinearGradient(
                    colors: [.clear, theme.background.color.opacity(0.75)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                // Centered Play emblem (44pt minimum hit area, no expensive backdrop blur in lazy scroll).
                Circle()
                    .fill(Color.black.opacity(0.62))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                    )
                    .overlay(
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: 1)
                    )

                VStack {
                    Spacer()
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(theme.separator.color.opacity(0.85))
                        Rectangle()
                            .fill(theme.brand.color)
                            .scaleEffect(x: min(max(progress, 0), 1), y: 1, anchor: .leading)
                    }
                    .frame(height: 3)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
            )

            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(subject.title)
                        .font(Typography.cardTitle)
                        .foregroundStyle(theme.textPrimary.color)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(Typography.metadata)
                            .foregroundStyle(theme.textSecondary.color)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let onMore {
                    Button(action: onMore) {
                        Image(systemName: "ellipsis")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.textSecondary.color)
                            .frame(width: 44, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More options for \(subject.title)")
                }
            }
            .frame(width: width)
        }
    }
}

/// Apple TV+ wide 16:9 editorial spotlight card with hairline glass border & tracked eyebrow.
struct EditorialSpotlightCard: View {
    let subject: Subject
    var eyebrow: String = "FEATURED"
    var hook: String? = nil
    var width: CGFloat = 300

    @Environment(\.theme) private var theme

    private var height: CGFloat { width * 9.0 / 16.0 }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: subject.posterURL)
                .frame(width: width, height: height)

            LinearGradient(
                colors: [.clear, theme.background.color.opacity(0.4), theme.background.color.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(1.3)
                    .foregroundStyle(theme.accent.color)

                Text(subject.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.textPrimary.color)
                    .lineLimit(2)

                if let hook, !hook.isEmpty {
                    Text(hook)
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary.color)
                        .lineLimit(1)
                }
            }
            .padding(14)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }
}

/// Cinematic editorial empty/error panel replacing generic system placeholders.
struct EditorialEmptyPanel<Actions: View>: View {
    let title: String
    let message: String?
    let systemImage: String
    @ViewBuilder var actions: () -> Actions

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.brand.color.opacity(0.18), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: 56
                        )
                    )
                    .frame(width: 112, height: 112)

                Circle()
                    .fill(theme.surfaceElevated.color.opacity(0.9))
                    .frame(width: 64, height: 64)
                    .overlay(
                        Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )

                Image(systemName: systemImage)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.textPrimary.color)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.textPrimary.color)
                    .multilineTextAlignment(.center)

                if let message, !message.isEmpty {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(theme.textSecondary.color)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            }

            HStack(spacing: 12) {
                actions()
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 32)
    }
}
