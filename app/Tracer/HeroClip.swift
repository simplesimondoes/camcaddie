import AVFoundation
import SwiftUI
import UIKit

/// The traced shot that plays behind the start screen: a real export from the tracer,
/// looping without sound. When the phone's Auto-Play Video Previews setting is off
/// (turning on Reduce Motion usually switches it off too) it holds one frame with a
/// play button, and a tap plays the clip through once.
struct HeroClip: UIViewRepresentable {
    func makeUIView(context: Context) -> HeroClipView { HeroClipView() }

    func updateUIView(_ view: HeroClipView, context: Context) {}

    static func dismantleUIView(_ view: HeroClipView, coordinator: ()) { view.stop() }
}

final class HeroClipView: UIView {
    /// The clip is 720 by 1280. It is pinned to the top and as wide as the screen, so
    /// the banner and the line stay in view and whatever does not fit is cut off the bottom.
    private static let shape: CGFloat = 1280.0 / 720.0
    /// A moment with the whole line drawn, for when nothing should move.
    private static let stillAt = CMTime(seconds: 9, preferredTimescale: 600)

    private let player = AVPlayer()
    private let layerView = AVPlayerLayer()
    /// The clip's still, always under the video: shown while it loads, while it is held
    /// still, and if it cannot play at all, so the screen is never an empty colour.
    private let poster = UIImageView()
    private var watching: [NSObjectProtocol] = []
    private let playBadge = UIImageView(image: UIImage(systemName: "play.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 64, weight: .regular)))
    /// True while a tap is playing the clip through with autoplay off.
    private var asked = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .image
        playBadge.tintColor = UIColor.white.withAlphaComponent(0.92)
        playBadge.layer.shadowColor = UIColor.black.cgColor
        playBadge.layer.shadowOpacity = 0.35
        playBadge.layer.shadowRadius = 12
        playBadge.layer.shadowOffset = .zero
        playBadge.isHidden = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        accessibilityLabel = "A tee shot with the ball's flight drawn in lime, the hole and score across the top, and a card for the shot"

        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        addSubview(poster)
        layerView.player = player
        layerView.videoGravity = .resizeAspectFill
        layer.addSublayer(layerView)
        addSubview(playBadge)

        if let clip = Bundle.main.url(forResource: "hero", withExtension: "mp4") {
            player.replaceCurrentItem(with: AVPlayerItem(url: clip))
            Task { [weak self] in
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: clip))
                generator.appliesPreferredTrackTransform = true
                guard let still = try? await generator.image(at: Self.stillAt).image else { return }
                self?.poster.image = UIImage(cgImage: still)
            }
        }
        player.actionAtItemEnd = .none
        // A file in the app has nothing to buffer, and waiting for it can leave the clip stuck.
        player.automaticallyWaitsToMinimizeStalling = false
        // It has no sound track, and must never stop the music someone has on.
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false

        let centre = NotificationCenter.default
        watching = [
            centre.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            },
            centre.addObserver(forName: UIAccessibility.videoAutoplayStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            },
            // Round again from the top, for as long as the screen is up.
            centre.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.asked = false
                    guard UIAccessibility.isVideoAutoplayEnabled else { self.settle(); return }
                    self.player.seek(to: .zero)
                    self.player.play()
                }
            },
        ]
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { settle() } else { player.pause() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, bounds.width * Self.shape))
        CATransaction.commit()
        poster.frame = layerView.frame
        playBadge.sizeToFit()
        playBadge.center = CGPoint(x: bounds.midX, y: bounds.height * 0.42)
    }

    private func settle() {
        if asked { return }
        let still = !UIAccessibility.isVideoAutoplayEnabled
        // No badge over the still: the picture already shows a finished trace, and a
        // big play button made the start screen look like a paused video.
        playBadge.isHidden = true
        accessibilityTraits = still ? [.image, .button] : .image
        accessibilityHint = still ? "Plays the clip" : nil
        // Held still, the poster is the picture: the player is hidden, so a seek that lands
        // before the clip has loaded can no longer leave the screen blank.
        layerView.isHidden = still
        if still {
            player.pause()
        } else {
            player.playImmediately(atRate: 1)
        }
    }

    @objc private func tapped() {
        guard !UIAccessibility.isVideoAutoplayEnabled, !asked else { return }
        asked = true
        playBadge.isHidden = true
        layerView.isHidden = false
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.playImmediately(atRate: 1)
    }

    override func accessibilityActivate() -> Bool {
        tapped()
        return true
    }

    func stop() {
        player.pause()
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
    }
}
