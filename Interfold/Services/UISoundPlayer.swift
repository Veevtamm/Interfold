import AVFoundation
import Foundation

/// Short UI feedback for chrome controls.
/// Playback runs on a dedicated queue — `AVAudioPlayer.play()` on the main
/// thread can stall forever waiting on AudioQueue XPC (gallery hover storms).
enum UISoundPlayer {
    /// Synced from `AppSession.soundsEnabled`.
    static var isEnabled = true

    private static let queue = DispatchQueue(
        label: "app.interfold.ui-sounds",
        qos: .userInteractive
    )
    private static var hoverPlayer: AVAudioPlayer?
    private static var pressPlayer: AVAudioPlayer?
    /// Coalesce rapid gallery-cell hover enters into one click.
    private static var lastHoverTime: CFAbsoluteTime = 0
    private static let hoverMinInterval: CFAbsoluteTime = 0.04

    /// Fixed ceiling so chrome feedback stays soft against system volume.
    private static let volumeCeiling: Float = 0.3

    static func playHover() {
        guard isEnabled else { return }
        queue.async {
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastHoverTime >= hoverMinInterval else { return }
            lastHoverTime = now

            let player = resolvedHoverPlayer()
            guard let player else { return }
            player.currentTime = 0
            player.play()
        }
    }

    static func playPress() {
        guard isEnabled else { return }
        queue.async {
            hoverPlayer?.stop()
            let player = resolvedPressPlayer()
            guard let player else { return }
            player.currentTime = 0
            player.play()
        }
    }

    /// Warm AudioQueue off the main thread (call once at launch).
    static func prepare() {
        queue.async {
            _ = resolvedHoverPlayer()
            _ = resolvedPressPlayer()
        }
    }

    private static func resolvedHoverPlayer() -> AVAudioPlayer? {
        if let hoverPlayer { return hoverPlayer }
        let player = makePlayer(named: "chrome-hover")
        hoverPlayer = player
        return player
    }

    private static func resolvedPressPlayer() -> AVAudioPlayer? {
        if let pressPlayer { return pressPlayer }
        let player = makePlayer(named: "chrome-press")
        pressPlayer = player
        return player
    }

    private static func makePlayer(named name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else {
            return nil
        }
        let player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = volumeCeiling
        player?.prepareToPlay()
        return player
    }
}
