import AVFoundation
import CamTraceKit
import Observation
import SwiftUI

/// A clip waiting for its strike to be marked by hand.
struct MarkRequest: Identifiable {
    let id = UUID()
    let clip: URL
    /// Where to open the clip, in seconds. Nil opens it at the sharpest sound, if there is one.
    let start: Double?
}

/// Shows one frame of the clip at a time, so the strike can be found by eye.
@MainActor
@Observable
final class StrikeMarker {
    let player: AVPlayer
    private(set) var position = 0.0
    private(set) var duration = 1.0
    private(set) var isPlaying = false
    /// Which frame of the clip is showing, counted from 1.
    var frameNumber: Int { Int((position / frame).rounded()) + 1 }
    private var frame = 1.0 / 30
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var wanted: Double?
    @ObservationIgnored private var observer: Any?

    init(request: MarkRequest) {
        let asset = AVURLAsset(url: request.clip)
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.position = min(self.duration, max(0, time.seconds))
                if self.position >= self.duration - self.frame { self.pause() }
            }
        }
        Task {
            // Same standard colour as the replay and the shared clip.
            if let composition = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) {
                composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
                composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
                composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
                item.videoComposition = composition
            }
            if let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 { duration = length }
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let rate = try? await track.load(.nominalFrameRate), rate > 1 { frame = 1 / Double(rate) }
            var start = request.start
            if start == nil { start = await strikeGuess(input: request.clip) }
            show(start ?? 0)
        }
    }

    /// Shows the frame at `time`. Seeks one at a time, so dragging the slider keeps up.
    func show(_ time: Double) {
        position = min(max(0, time), max(0, duration - frame))
        if seeking { wanted = position; return }
        seeking = true
        let shown = position
        player.seek(to: CMTime(seconds: shown, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seeking = false
                if let next = self.wanted {
                    self.wanted = nil
                    if next != shown { self.show(next) }
                }
            }
        }
    }

    func step(_ frames: Int) {
        pause()
        show(position + Double(frames) * frame)
    }

    func scrub(to time: Double) {
        pause()
        show(time)
    }

    func toggle() {
        if isPlaying { pause(); show(position) } else { isPlaying = true; player.play() }
    }

    func pause() {
        isPlaying = false
        player.pause()
    }

    func stop() {
        pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }
}

/// Lets the strike be marked by hand, for a clip where it was not found or was found in the wrong place.
struct MarkStrikeView: View {
    let request: MarkRequest
    let done: (Double) -> Void
    let cancel: () -> Void
    @State private var marker: StrikeMarker?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Mark the strike").sonnaLabel()
                Spacer()
                Button("Cancel", action: cancel)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 4)

            ZStack {
                if let marker {
                    PlayerLayerView(player: marker.player)
                    if !marker.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(.black.opacity(0.4), in: Circle())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Sonna.paperSoft)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .onTapGesture { marker?.toggle() }
            .accessibilityLabel("The clip. Tap to play or pause.")
            .accessibilityAddTraits(.isButton)

            Text("Stop on the frame where the club meets the ball.")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Sonna.ink)
                .padding(.top, 14)

            if let marker {
                Slider(value: Binding(get: { marker.position }, set: { marker.scrub(to: $0) }), in: 0...max(0.1, marker.duration))
                    .tint(Sonna.ink)
                    .accessibilityLabel("Place in the clip")
                    .padding(.top, 8)

                // The slider gets close; these two land on the exact frame.
                HStack(spacing: 8) {
                    stepButton(back: true) { marker.step(-1) }
                    VStack(spacing: 1) {
                        Text(String(format: "%.2f s", marker.position))
                            .font(.system(size: 15, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Sonna.ink)
                        Text(verbatim: "Frame \(marker.frameNumber)")
                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Sonna.inkMute)
                    }
                    .frame(maxWidth: .infinity)
                    stepButton(back: false) { marker.step(1) }
                }
                .padding(.top, 6)

                Button {
                    marker.stop()
                    done(marker.position)
                } label: {
                    Label("Trace from here", systemImage: "scope")
                }
                .buttonStyle(SonnaButtonStyle())
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .onAppear { if marker == nil { marker = StrikeMarker(request: request) } }
        .onDisappear { marker?.stop() }
    }

    private func stepButton(back: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if back { Image(systemName: "chevron.left") }
                Text("1 frame")
                if !back { Image(systemName: "chevron.right") }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Sonna.ink)
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(Sonna.paperSoft, in: Capsule())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(back ? "Back one frame" : "Forward one frame")
    }
}
