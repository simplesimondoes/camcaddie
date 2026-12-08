import AVFoundation
import CamTraceKit
import Observation
import SwiftUI

/// Plays the shot on a loop: from just before the strike to just after the line ends.
@MainActor
@Observable
final class ReplayPlayer {
    let player: AVPlayer
    let range: ClosedRange<Double>
    var isPlaying = true
    @ObservationIgnored private var observer: Any?

    init(analysis: TraceAnalysis) {
        let asset = AVURLAsset(url: analysis.input)
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        range = max(0, analysis.impactSeconds - 2.5)...(analysis.lineEnd + 2)
        // iPhone clips are HDR and the shared clip is not. Showing the replay in
        // standard colour keeps it looking like what gets posted.
        Task {
            guard let composition = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) else { return }
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            item.videoComposition = composition
        }
        let end = range.upperBound
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let atEnd = self.player.currentItem.map { $0.duration.isNumeric && time >= $0.duration - CMTime(value: 1, timescale: 10) } ?? false
                if time.seconds >= end || atEnd { self.restart() }
            }
        }
        restart()
    }

    func restart() {
        player.seek(to: CMTime(seconds: range.lowerBound, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.player.play() } }
        }
    }

    func toggle() {
        isPlaying.toggle()
        if isPlaying { player.play() } else { player.pause() }
    }

    func stop() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }
}

/// The clip's own picture, with nothing drawn around it.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}
}

/// The tracer, drawn over the playing clip so the replay needs no re-encoding.
/// Same strokes as the exported clip.
struct TracerOverlay: View {
    let analysis: TraceAnalysis
    let player: AVPlayer

    var body: some View {
        TimelineView(.animation) { _ in
            Canvas { context, size in
                let points = analysis.line(at: player.currentTime().seconds)
                guard points.count > 1 else { return }
                let k = size.width / CGFloat(max(1, analysis.width))
                var path = Path()
                path.move(to: CGPoint(x: points[0].x * k, y: points[0].y * k))
                for p in points.dropFirst() { path.addLine(to: CGPoint(x: p.x * k, y: p.y * k)) }
                let unit = CGFloat(min(analysis.width, analysis.height)) / 1080 * k
                for stroke in tracerStrokes {
                    context.stroke(path, with: .color(Color(red: stroke.red, green: stroke.green, blue: stroke.blue).opacity(stroke.alpha)),
                                   style: StrokeStyle(lineWidth: stroke.width * unit, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Share sheet for the exported clip.
struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SharedClip: Identifiable {
    let id = UUID()
    let url: URL
}

struct ResultView: View {
    let analysis: TraceAnalysis
    let again: () -> Void
    @State private var replay: ReplayPlayer?
    @State private var exporting = false
    @State private var shared: SharedClip?
    @State private var exportFailed = false
    @State private var details = ShotDetails()
    @State private var editing = false
    @State private var overlayPicture: CGImage?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let replay {
                    PlayerLayerView(player: replay.player)
                    TracerOverlay(analysis: analysis, player: replay.player)
                    if let overlayPicture {
                        Image(decorative: overlayPicture, scale: 1).resizable().allowsHitTesting(false)
                    }
                    if !replay.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }
            }
            .aspectRatio(CGFloat(max(1, analysis.width)) / CGFloat(max(1, analysis.height)), contentMode: .fit)
            .background(Sonna.paperSoft)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .onTapGesture { replay?.toggle() }
            .accessibilityLabel("Replay of the traced shot")
            .accessibilityAddTraits(.isButton)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 8)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                Button { editing = true } label: {
                    SonnaRow(label: "Hole, score and shot", value: details.summary, opens: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choose what is written over the clip")
                SonnaRow(label: "Tracer", value: analysis.fullFlight ? "Whole flight" : "Up to last sighting")
                SonnaRow(label: "Ball followed", value: String(format: "%.1f s", analysis.trackedSeconds))
                // Distance is only shown when the app recorded the clip and so knows the lens and tilt.
                if analysis.cameraKnown, let carry = analysis.carryMetres {
                    SonnaRow(label: "Carry, estimated", value: String(format: "%.0f m", carry))
                }
            }
            .padding(.top, 14)

            Button(action: export) {
                if exporting {
                    HStack(spacing: 10) { ProgressView().tint(Sonna.paper); Text("Preparing the clip") }
                } else {
                    Label("Share or save", systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(SonnaButtonStyle())
            .disabled(exporting)
            .padding(.top, 14)
            Button("Trace another clip", action: again)
                .buttonStyle(SonnaButtonStyle(variant: .quiet))
                .disabled(exporting)
                .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .onAppear { if replay == nil { replay = ReplayPlayer(analysis: analysis) } }
        .onDisappear { replay?.stop() }
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
        .sheet(isPresented: $editing) { DetailsView(details: details) }
        .onChange(of: details.overlay, initial: true) { _, overlay in
            // Drawn by the same code as the exported clip, at about screen size.
            let k = max(1, analysis.width / 1080)
            overlayPicture = overlayImage(overlay, width: analysis.width / k, height: analysis.height / k)
        }
        .alert("The clip could not be prepared", isPresented: $exportFailed) { Button("OK", role: .cancel) {} }
    }

    /// Burns the tracer and the on-screen details into the looped part of the clip, then opens the share sheet.
    private func export() {
        guard let replay else { return }
        exporting = true
        let analysis = analysis, range = replay.range, overlay = details.overlay
        Task {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("traced-shot-\(Int(Date().timeIntervalSince1970)).mp4")
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportClip(analysis, to: url, range: range, overlay: overlay)
                }.value
                shared = SharedClip(url: url)
            } catch {
                exportFailed = true
            }
            exporting = false
        }
    }
}
