import AVFoundation
import SwiftUI
import UIKit

/// The traced shot that plays behind the start screen: a real export from the tracer,
/// looping without sound. With Reduce Motion on it holds one frame instead.
struct HeroClip: UIViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var still

    func makeUIView(context: Context) -> HeroClipView { HeroClipView() }

    func updateUIView(_ view: HeroClipView, context: Context) { view.still = still }

    static func dismantleUIView(_ view: HeroClipView, coordinator: ()) { view.stop() }
}

final class HeroClipView: UIView {
    /// The clip is 720 by 1280. It is pinned to the top and as wide as the screen, so
    /// the banner and the line stay in view and whatever does not fit is cut off the bottom.
    private static let shape: CGFloat = 1280.0 / 720.0
    /// A moment with the whole line drawn, for when nothing should move.
    private static let stillAt = CMTime(seconds: 9, preferredTimescale: 600)

    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let layerView = AVPlayerLayer()
    private var watching: [NSObjectProtocol] = []

    var still = false {
        didSet { if still != oldValue { settle() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .image
        accessibilityLabel = "A tee shot with the ball's flight drawn in lime, the hole and score across the top, and a card for the shot"

        layerView.player = player
        layerView.videoGravity = .resizeAspectFill
        layer.addSublayer(layerView)

        if let clip = Bundle.main.url(forResource: "hero", withExtension: "mp4") {
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: clip))
        }
        // It has no sound track, and must never stop the music someone has on.
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false

        let centre = NotificationCenter.default
        watching = [
            centre.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            },
        ]
        settle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, bounds.width * Self.shape))
        CATransaction.commit()
    }

    private func settle() {
        if still {
            player.pause()
            player.seek(to: Self.stillAt, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            player.play()
        }
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
    }
}
