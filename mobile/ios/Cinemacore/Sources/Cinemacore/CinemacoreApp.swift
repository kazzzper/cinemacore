import SwiftUI
import CinemacoreCore

@main
struct CinemacoreApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppModel(
        library: FileLibraryStore(directory: Self.libraryDirectory)
    )
    @State private var showsLaunchMark = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                // Screens capture the repository when they are constructed, so
                // the root is not built until the catalog source is resolved.
                //
                // Deliberately *not* keyed on `repositoryGeneration`: an `.id`
                // here tore down the whole `TabView`, so a provider switch reset
                // every tab's navigation stack and dropped the viewer back to
                // Home — and because the switch also cleared `bootstrapped`, the
                // app went blank for the whole resolve. Each screen observes the
                // generation itself and rebuilds only its own view model.
                if !app.settingsLoaded {
                    // Preferences are a local read; this is the canvas behind
                    // the launch mark for the instant it takes.
                    Theme.app.background.color.ignoresSafeArea()
                } else if !app.hasCompletedOnboarding {
                    OnboardingView(app: app)
                        .transition(.opacity)
                } else if app.bootstrapped {
                    RootView(app: app)
                } else {
                    BootView(onRetry: { Task { await app.bootstrap() } })
                }

                if showsLaunchMark {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .environment(\.theme, .app)
            // The brand is dark-only: the source app's "light" palette is
            // byte-identical to its dark one, so a light mode would be invented.
            .preferredColorScheme(.dark)
            // The loopback server reads sandbox files and is only useful while
            // the app is foreground, so its lifetime follows the scene.
            .onChange(of: scenePhase) { _, phase in
                Task { await app.handleScenePhase(phase) }
            }
            .task {
                // The catalogue resolves beside whatever is on screen; the
                // launch mark and the walkthrough never wait on the network.
                await app.bootstrap()
            }
            .task {
                // A floor, not a gate: the static mark hands over on its own
                // timing, never on the catalogue's.
                try? await Task.sleep(for: .milliseconds(420))
                hideLaunchMark()
            }
        }
    }

    /// Reduce Motion gets no crossfade, only the hand-over.
    private func hideLaunchMark() {
        guard !reduceMotion else {
            showsLaunchMark = false
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { showsLaunchMark = false }
    }

    /// Library state lives in Application Support so iOS backs it up but does
    /// not expose it to the Files app.
    nonisolated static var libraryDirectory: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Cinemacore", isDirectory: true)
    }

    /// Downloads sit beside the library rather than in Caches: a finished
    /// download is user data, and the OS may purge Caches at any time.
    nonisolated static var downloadsDirectory: URL {
        libraryDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }
}
