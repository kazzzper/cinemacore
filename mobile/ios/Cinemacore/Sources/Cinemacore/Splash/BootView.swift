import CinemacoreCore
import SwiftUI

/// What the app shows between the intro and the first real screen.
///
/// The launch used to hold a bare background until the catalogue resolved, which
/// on a slow connection was the app for twenty seconds with nothing to read. The
/// skeleton is the same Home the viewer is about to get, and the pill says what
/// is happening once it is worth saying: nothing for the first second, then the
/// connection, then — when it is clear this is not a normal wait — the offer to
/// retry instead of shimmering forever.
struct BootView: View {
    let onRetry: () -> Void

    @Environment(\.theme) private var theme
    @State private var seconds = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            HomeSkeleton()
            status
                .padding(.horizontal, Layout.spacing4)
                .padding(.bottom, Layout.spacing8)
        }
        .task {
            while !Task.isCancelled, seconds < 60 {
                try? await Task.sleep(for: .seconds(1))
                withAnimation(.easeInOut(duration: 0.2)) { seconds += 1 }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if seconds >= 8 {
            HStack(spacing: Layout.spacing3) {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(theme.textSecondary.color)
                Text("Still connecting. Check your connection.")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
                Spacer(minLength: 0)
                Button("Retry", action: onRetry)
                    .font(Typography.button)
                    .tint(theme.textPrimary.color)
            }
            .padding(.horizontal, Layout.spacing4)
            .padding(.vertical, Layout.spacing3)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .transition(.opacity)
        } else if seconds >= 1 {
            HStack(spacing: Layout.spacing3) {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.textSecondary.color)
                Text("Connecting…")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
            }
            .padding(.horizontal, Layout.spacing4)
            .padding(.vertical, Layout.spacing3)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .transition(.opacity)
        }
    }
}
