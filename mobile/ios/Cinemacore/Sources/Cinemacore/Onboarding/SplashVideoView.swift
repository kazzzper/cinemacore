import AVFoundation
import CinemacoreCore
import SwiftUI

/// The branded clip, drawn without SwiftUI's player chrome.
///
/// `AVPlayerLayer`, not `VideoPlayer`: the latter ships transport controls,
/// AirPlay and PiP, none of which belong on a welcome page. The clip is bundled
/// muted and has no audio track, so it cannot take the audio session from
/// whatever was already playing, and a launch that never reached the network
/// still plays it.
///
/// The clip is an onboarding moment, not a gate: nothing waits on it, it holds
/// its last frame when it ends, and Reduce Motion gets the assembled poster
/// instead.
struct SplashVideoView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            // The clip opens on black; matching the canvas hides the seam
            // between the page and a video that has not decoded a frame yet.
            Color.black
            if reduceMotion {
                poster
            } else if let player {
                PlayerLayer(player: player)
            }
        }
        .onAppear(perform: start)
        .onDisappear { player?.pause() }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var poster: some View {
        if let url = Bundle.main.url(forResource: "SplashPoster", withExtension: "png"),
           let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        }
    }

    private func start() {
        guard !reduceMotion, player == nil else { return }
        guard let url = Bundle.main.url(forResource: "Splash", withExtension: "mp4") else {
            return
        }
        let created = AVPlayer(playerItem: AVPlayerItem(url: url))
        created.isMuted = true
        created.actionAtItemEnd = .pause
        created.preventsDisplaySleepDuringVideoPlayback = false
        player = created
        created.play()
    }
}

/// Hosts an `AVPlayerLayer` without SwiftUI's player chrome.
private struct PlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerHost {
        let view = PlayerHost()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerHost, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerHost: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            // `layerClass` above guarantees this cast.
            layer as! AVPlayerLayer
        }
    }
}
