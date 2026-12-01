import AVKit
import SwiftUI

// MARK: - Video

struct ViewerVideo: NSViewRepresentable {
    let url: URL
    var onFullScreenChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFullScreenChange: onFullScreenChange) }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = false
        view.delegate = context.coordinator
        load(url, into: view, context: context)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        context.coordinator.onFullScreenChange = onFullScreenChange
        if context.coordinator.url != url { load(url, into: view, context: context) }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        view.player?.pause()
        view.player = nil
        if coordinator.fullScreen { coordinator.onFullScreenChange(false) }
    }

    private func load(_ url: URL, into view: AVPlayerView, context: Context) {
        view.player?.pause()
        context.coordinator.url = url
        let player = AVPlayer(url: url)
        view.player = player
        player.play()
    }

    final class Coordinator: NSObject, AVPlayerViewDelegate {
        var url: URL?
        var fullScreen = false
        var onFullScreenChange: (Bool) -> Void

        init(onFullScreenChange: @escaping (Bool) -> Void) {
            self.onFullScreenChange = onFullScreenChange
        }

        func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) {
            fullScreen = true
            onFullScreenChange(true)
        }

        func playerViewDidExitFullScreen(_ playerView: AVPlayerView) {
            fullScreen = false
            onFullScreenChange(false)
        }
    }
}
