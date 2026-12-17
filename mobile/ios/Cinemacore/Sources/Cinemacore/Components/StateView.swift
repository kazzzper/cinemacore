import SwiftUI
import CinemacoreCore

/// Renders the six states every screen must handle.
///
/// Centralised so no screen can quietly ship with only a success path, which is
/// how a loading spinner ends up being the permanent error UI.
struct StateView<Value: Sendable, Content: View>: View {
    let state: LoadState<Value>
    var loading: LoadingStyle = .spinner
    var emptyTitle: String = "Nothing here yet"
    var emptyMessage: String?
    var emptyIcon: String = "popcorn"
    var retry: (() async -> Void)?
    /// A failure the viewer cannot retry their way out of still needs an exit.
    /// Without this the only control on the screen is "Try Again", which on a
    /// permanent failure loops forever.
    var returnTitle: String = "Return"
    var returnAction: (() -> Void)?
    @ViewBuilder var content: (Value) -> Content

    enum LoadingStyle {
        case spinner
        case homeSkeleton
    }

    var body: some View {
        switch state {
        case .idle, .loading:
            ZStack(alignment: .bottom) {
                switch loading {
                case .spinner: LoadingView()
                case .homeSkeleton: HomeSkeleton()
                }
                // A dead connection is indistinguishable from a slow one until
                // something says so, and 20 s of shimmer with no words is the
                // wait the viewer cannot judge. After six seconds the screen
                // offers the same retry the failure state would.
                SlowLoadNotice(retry: retry)
                    .padding(.horizontal, Layout.spacing4)
                    .padding(.bottom, Layout.spacing6)
            }

        case .empty:
            terminal {
                EditorialEmptyPanel(
                    title: emptyTitle,
                    message: emptyMessage,
                    systemImage: emptyIcon
                ) {
                    // "The provider sent nothing" is not something a viewer can
                    // retry into working, so an empty screen needs the same exit a
                    // permanent failure does.
                    if let returnAction {
                        Button(returnTitle, action: returnAction)
                            .glassButton(prominent: true)
                    }
                }
            }

        case .failed(let error):
            terminal {
                EditorialEmptyPanel(
                    title: Self.failureTitle(for: error),
                    message: error.userMessage,
                    systemImage: Self.failureIcon(for: error)
                ) {
                    if error.isRetryable, let retry {
                        Button("Try Again") { Task { await retry() } }
                            .glassButton(prominent: true)
                    }
                    if let returnAction {
                        Button(returnTitle, action: returnAction)
                            .glassButton(prominent: !error.isRetryable || retry == nil)
                    }
                }
            }

        case .locked(let error):
            terminal {
                EditorialEmptyPanel(
                    title: "Not available",
                    message: error.userMessage,
                    systemImage: "lock"
                ) {
                    Button("Change region") {
                        NotificationCenter.default.post(name: .openRegionSettings, object: nil)
                    }
                    .glassButton(prominent: true)
                    if let returnAction {
                        Button(returnTitle, action: returnAction)
                            .glassButton()
                    }
                }
            }

        case .loaded(let value):
            content(value)

        case .partial(let value, let notice):
            VStack(spacing: 0) {
                NoticeBanner(text: notice)
                content(value)
            }
        }
    }

    /// "Something went wrong" tells the viewer nothing they can act on. The two
    /// failures with an obvious cause get their own headline and symbol.
    static func failureTitle(for error: CinemacoreError) -> String {
        switch error {
        case .offline: "No connection"
        case .timedOut: "The server is slow"
        default: "Something went wrong"
        }
    }

    static func failureIcon(for error: CinemacoreError) -> String {
        switch error {
        case .offline: "wifi.exclamationmark"
        case .timedOut: "clock.arrow.circlepath"
        default: "exclamationmark.triangle"
        }
    }

    /// The container every terminal state shares: the state owns the screen, and
    /// the exit owns the top-leading corner.
    ///
    /// `ContentUnavailableView` is centred at its intrinsic size, so with no
    /// frame of its own it is laid out inside whatever the host happens to
    /// propose — the player's 16:9 surface, a landscape canvas, or a navigation
    /// container mid-push — and that inheritance is what makes a failed title
    /// look enlarged rather than full-screen. Pinning the frame and the
    /// alignment keeps it at screen scale whatever it is handed.
    ///
    /// The pinned control is the other half of the fix: the actions above sit
    /// under the description, so they fall below the fold on a short screen or
    /// at a large text size — and the player hides the navigation bar outright,
    /// which leaves a permanent failure with no way off the screen at all.
    private func terminal<Body: View>(@ViewBuilder _ body: () -> Body) -> some View {
        ZStack(alignment: .topLeading) {
            body()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let returnAction {
                // Secondary on purpose: the in-content action keeps the
                // emphasis, and a second prominent button doing the same thing
                // would compete with it. This one stands where the navigation
                // bar's own back button stood.
                Button(action: returnAction) {
                    Label("Back", systemImage: "chevron.left")
                        .font(Typography.button)
                        .frame(minHeight: Layout.minimumTarget)
                }
                .glassButton()
                .padding(Layout.spacing4)
                // Top-leading is also the first thing read on screen, so it is
                // first in the focus order as well.
                .accessibilityHint(returnTitle)
                .accessibilitySortPriority(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A non-blocking degradation notice (stale cache, one rail failed).
struct NoticeBanner: View {
    let text: String

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Layout.spacing2) {
            Image(systemName: "wifi.exclamationmark")
                .font(.caption)
            Text(text)
                .font(Typography.metadata)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.accent.color)
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, Layout.spacing2)
        .background(theme.surfaceElevated.color(opacity: 0.7))
    }
}

/// The banner shown when the bundled catalog is standing in for the gateway.
struct DemoSourceBanner: View {
    let note: String
    let isLive: Bool

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Layout.spacing2) {
            Circle()
                .fill(isLive ? Color.green : theme.accent.color)
                .frame(width: 7, height: 7)
            Text(note)
                .font(Typography.metadata)
                .foregroundStyle(theme.textSecondary.color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, 6)
        .background(theme.surface.color(opacity: 0.6))
        .accessibilityElement()
        .accessibilityLabel(isLive ? "Live data source: \(note)" : "Offline demo data: \(note)")
    }
}


/// Appears under a load that has outlived a normal wait.
///
/// Deliberately delayed: NN/g's thresholds put the point where a viewer starts
/// to wonder at about one second, but an indicator that appears immediately
/// makes every fast screen flash. Six seconds is past "this is usually instant"
/// and before "this is broken".
struct SlowLoadNotice: View {
    var retry: (() async -> Void)?

    @Environment(\.theme) private var theme
    @State private var visible = false

    var body: some View {
        Group {
            if visible {
                HStack(spacing: Layout.spacing3) {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(theme.textSecondary.color)
                    Text("Taking longer than usual. Check your connection.")
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                    Spacer(minLength: 0)
                    if let retry {
                        Button("Retry") { Task { await retry() } }
                            .font(Typography.button)
                            .tint(theme.textPrimary.color)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, Layout.spacing3)
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .transition(.opacity)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(6))
            withAnimation(.easeInOut(duration: 0.2)) { visible = true }
        }
        .accessibilityElement(children: .combine)
    }
}


extension Notification.Name {
    /// A locked screen asks the shell to open Settings so the viewer can pick a
    /// different provider region instead of retrying a refusal that cannot pass.
    static let openRegionSettings = Notification.Name("cinemacore.openRegionSettings")
}
