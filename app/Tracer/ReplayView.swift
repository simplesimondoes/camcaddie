import AVFoundation
import CamTraceKit
import Observation
import SwiftUI

/// Plays the shot on a loop: from just before the strike to just after the line ends.
@MainActor
@Observable
final class ReplayPlayer {
    let player: AVPlayer
    /// The part of the clip that loops, and that is shared or kept.
    var range: ClosedRange<Double>
    /// How long the whole clip is, once known.
    private(set) var duration: Double?
    var isPlaying = true
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var failure: Any?
    /// Set once the colour conversion has failed for this clip, so it is not tried again.
    @ObservationIgnored private var plain = false
    @ObservationIgnored private var previewing = false
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var wanted: Double?

    init(analysis: TraceAnalysis, range: ClosedRange<Double>? = nil) {
        let asset = AVURLAsset(url: analysis.input)
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        self.range = range ?? shotRange(analysis)
        Task {
            guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return }
            duration = length
            if self.range.upperBound > length { self.range = min(self.range.lowerBound, length)...length }
        }
        // iPhone clips are HDR and the shared clip is not. Showing the replay in
        // standard colour keeps it looking like what gets posted.
        Task {
            guard let composition = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) else { return }
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            if !plain { item.videoComposition = composition }
        }
        // If that conversion cannot be done for a clip, the player stops with no
        // picture. Playing the clip as it is beats showing nothing.
        failure = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let item = self.player.currentItem, item.videoComposition != nil else { return }
                item.videoComposition = nil
                self.plain = true
                self.restart()
            }
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.previewing else { return }
                let atEnd = self.player.currentItem.map { $0.duration.isNumeric && time >= $0.duration - CMTime(value: 1, timescale: 10) } ?? false
                if time.seconds >= self.range.upperBound || atEnd { self.restart() }
            }
        }
        restart()
    }

    func restart() {
        player.seek(to: CMTime(seconds: range.lowerBound, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.player.play() } }
        }
    }

    /// Holds the replay on the frame at `time`, while an end of the trim is being dragged.
    func preview(at time: Double) {
        previewing = true
        player.pause()
        if seeking { wanted = time; return }
        seeking = true
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seeking = false
                if let next = self.wanted {
                    self.wanted = nil
                    if self.previewing, next != time { self.preview(at: next) }
                }
            }
        }
    }

    /// Goes back to looping, from the start of the trimmed part.
    func endPreview() {
        previewing = false
        wanted = nil
        restart()
    }

    /// The stretch of the clip a trim bar covers: the shot, with room either side to widen it.
    /// How far the trim handles can go: the whole clip once its length is known, so a cut
    /// that landed in the wrong place can always be dragged back to the real shot.
    func trimWindow(_ analysis: TraceAnalysis) -> ClosedRange<Double> {
        if let duration, duration > 1 { return 0...duration }
        let end = max(range.upperBound, analysis.lineEnd + 2)
        let from = max(0, min(analysis.impactSeconds - 10, range.lowerBound))
        return from...max(from + 1, min(end, max(analysis.lineEnd + 10, range.upperBound)))
    }

    func toggle() {
        isPlaying.toggle()
        if isPlaying { player.play() } else { player.pause() }
    }

    func stop() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        if let failure { NotificationCenter.default.removeObserver(failure) }
        failure = nil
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
/// Same strokes as the exported clip. Drawn with layers on a display link rather than a
/// SwiftUI canvas: the canvas could stop reaching the screen while still being drawn,
/// leaving the line frozen, missing until the next redraw, or showing before the strike.
struct TracerOverlay: UIViewRepresentable {
    let analysis: TraceAnalysis
    let player: AVPlayer
    /// Which of the line colours to draw in.
    var colour = 0

    func makeUIView(context: Context) -> LineView {
        let view = LineView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.update(analysis: analysis, player: player, colour: colour)
        return view
    }

    func updateUIView(_ view: LineView, context: Context) {
        view.update(analysis: analysis, player: player, colour: colour)
    }

    static func dismantleUIView(_ view: LineView, coordinator: ()) {
        view.stop()
    }

    final class LineView: UIView {
        private var analysis: TraceAnalysis?
        private weak var player: AVPlayer?
        private var colour = -1
        private var strokes: [CAShapeLayer] = []
        private var link: CADisplayLink?

        func update(analysis: TraceAnalysis, player: AVPlayer, colour: Int) {
            self.analysis = analysis
            self.player = player
            if colour != self.colour {
                self.colour = colour
                strokes.forEach { $0.removeFromSuperlayer() }
                strokes = tracerStrokes(colour: colour).map { stroke in
                    let shape = CAShapeLayer()
                    shape.fillColor = nil
                    shape.strokeColor = UIColor(red: stroke.red, green: stroke.green, blue: stroke.blue, alpha: stroke.alpha).cgColor
                    shape.lineCap = .round
                    shape.lineJoin = .round
                    shape.actions = ["path": NSNull(), "lineWidth": NSNull()]
                    layer.addSublayer(shape)
                    return shape
                }
            }
            redraw()
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, link == nil {
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.add(to: .main, forMode: .common)
                self.link = link
            } else if window == nil {
                stop()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            strokes.forEach { $0.frame = bounds }
            redraw()
        }

        @objc private func tick() { redraw() }

        private func redraw() {
            guard let analysis, let player, bounds.width > 0 else { return }
            let points = analysis.line(at: player.currentTime().seconds)
            let k = bounds.width / CGFloat(max(1, analysis.width))
            let path = CGMutablePath()
            if points.count > 1 {
                path.move(to: CGPoint(x: points[0].x * k, y: points[0].y * k))
                for p in points.dropFirst() { path.addLine(to: CGPoint(x: p.x * k, y: p.y * k)) }
            }
            let unit = CGFloat(min(analysis.width, analysis.height)) / 1080 * k
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (shape, stroke) in zip(strokes, tracerStrokes(colour: colour)) {
                shape.path = path
                shape.lineWidth = stroke.width * unit
            }
            CATransaction.commit()
        }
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
    @Bindable var details: ShotDetails
    let hole: HoleStore
    let rounds: RoundStore
    let library: LibraryStore
    let highlights: HighlightStore
    /// Why the clip has no line, when one was looked for and not found.
    var note: String? = nil
    /// Set when a strike marked by hand found no ball: said once, then cleared.
    @Binding var markMissed: Bool
    /// Started from the Hole tab: Save adds the shot to the hole, and a video of it on its
    /// own is the second choice. Started anywhere else it is the other way round.
    var forHole = false
    /// Opens the clip so the strike can be marked by hand.
    let mark: () -> Void
    /// Opens the clip so the line can be drawn by hand.
    let draw: () -> Void
    let again: () -> Void
    /// Called once the shot is in the hole, so the hole screen can offer the next one.
    var kept: () -> Void = {}
    @State private var replay: ReplayPlayer?
    /// Set when the shot was saved on its own: closing the share sheet goes back home.
    @State private var savedAlone = false
    /// Off when the line is left off a traced shot.
    @State private var lineOn = true
    @State private var showTracer = false
    @State private var wantsMark = false
    @State private var wantsDraw = false
    @State private var adding = false
    @State private var keepFailed = false
    @State private var exporting = false
    @State private var shared: SharedClip?
    @State private var exportFailed = false
    @State private var editing = false
    @State private var describing = false
    @State private var overlayPicture: CGImage?
    /// Goes into the highlights when saved. On for a shot saved on its own, which is usually
    /// the good one; off for the next shot of a hole, which is usually just the next shot.
    @State private var starred: Bool?

    /// The shot as it is shown, kept and shared: with its line, or with the line left off.
    private var shown: TraceAnalysis {
        var shown = analysis
        shown.lineHidden = lineOn ? nil : true
        return shown
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: again) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark").font(.sonna(14, .bold))
                        Text("Close")
                    }
                    .font(.sonna(15, .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(exporting || adding)
                .accessibilityLabel("Close without saving")
                Spacer()
                Text(forHole ? holeTitleShort : "Single shot").sonnaLabel()
                Button { starred = !(starred ?? !forHole) } label: {
                    Image(systemName: (starred ?? !forHole) ? "star.fill" : "star")
                        .font(.sonna(18, .semibold))
                        .foregroundStyle((starred ?? !forHole) ? Sonna.signalText : Sonna.inkMute)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(exporting || adding)
                .accessibilityLabel("Add to the highlights")
                .accessibilityAddTraits((starred ?? !forHole) ? .isSelected : [])
            }
            ZStack {
                if let replay {
                    PlayerLayerView(player: replay.player)
                    TracerOverlay(analysis: shown, player: replay.player, colour: details.colour(details.playing))
                    if let overlayPicture {
                        Image(decorative: overlayPicture, scale: 1).resizable().allowsHitTesting(false)
                    }
                    if !replay.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.sonna(28, .bold))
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
            .accessibilityLabel(shown.hasLine ? "Replay of the traced shot" : "Replay of the shot")
            .accessibilityAddTraits(.isButton)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 8)

            if let replay {
                // With the line left off there is no strike the trim has to keep.
                TrimControl(replay: replay, window: replay.trimWindow(analysis), strike: analysis.traced && lineOn ? analysis.impactSeconds : nil)
                    .padding(.top, 10)
                    .disabled(exporting || adding)
            }
            if details.isGroup {
                PlayerChips(details: details, hole: hole, keeping: true)
                    .disabled(exporting || adding)
                    .padding(.top, 10)
            }

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                Button { editing = true } label: {
                    SonnaRow(label: "Course and hole", value: courseSummary, opens: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("From your Sonna Golf round, or typed in")
                Button { describing = true } label: {
                    SonnaRow(label: "Club and distance", value: shotSummary, opens: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choose what the shot's card says")
                Button { showTracer = true } label: {
                    SonnaRow(label: "Tracer line", value: lineSummary, opens: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 10)

            // The likely choice is one tap; the other sits right under it, never behind a sheet.
            Button { forHole ? keep() : export() } label: {
                if forHole ? adding : exporting {
                    HStack(spacing: 8) { ProgressView().tint(Sonna.signalInk); Text(forHole ? "Adding to the hole" : "Preparing the video") }
                } else if forHole {
                    Label(holeTitle, systemImage: "flag.fill").lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Label("Save and share", systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(SonnaButtonStyle(variant: .signal))
            .disabled(exporting || adding)
            .padding(.top, 12)
            Button { forHole ? export() : keep() } label: {
                if forHole ? exporting : adding {
                    HStack(spacing: 8) { ProgressView().tint(Sonna.ink); Text(forHole ? "Preparing the video" : "Adding to the hole") }
                } else if forHole {
                    Label("Save just this shot", systemImage: "square.and.arrow.up")
                } else {
                    Label(holeTitle, systemImage: "flag").lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .buttonStyle(SonnaButtonStyle(variant: .soft))
            .disabled(exporting || adding)
            .padding(.top, 8)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .onAppear {
            if replay == nil {
                replay = ReplayPlayer(analysis: analysis)
                // The club can be carried over from a clip that was discarded.
                if analysis.traced, details.overlay.club == "Putter" { lineOn = false }
            }
            // On a hole in progress the next shot number is already known.
            if !hole.shots.isEmpty { details.overlay.shot = hole.nextShot(for: details.playing) }
        }
        .onDisappear { replay?.stop() }
        .sheet(item: $shared, onDismiss: { if savedAlone { again() } }) { clip in ActivityView(url: clip.url) }
        .sheet(isPresented: $editing) { DetailsView(details: details, round: rounds.round, rounds: rounds) }
        .sheet(isPresented: $describing) {
            ShotView(facts: $details.facts, details: details) { hole.nextShot(for: $0) }
        }
        .sheet(isPresented: $showTracer, onDismiss: {
            // The marking screen opens once this sheet has gone, not on top of it.
            if wantsMark { wantsMark = false; mark() }
            if wantsDraw { wantsDraw = false; draw() }
        }) { tracerDetails.presentationDetents([.height(analysis.traced ? 490 : 380)]) }
        .alert("No ball found from that mark", isPresented: $markMissed) {
            Button("Draw the line") { draw() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("The ball could not be followed in this clip. You can draw the line yourself instead.")
        }
        .onChange(of: details.overlay.club) { before, club in
            // A putt has no flight worth a line. The switch is still there to put it back.
            guard analysis.traced else { return }
            if club == "Putter" { lineOn = false } else if before == "Putter" { lineOn = true }
        }
        .alert("The clip could not be added", isPresented: $keepFailed) { Button("OK", role: .cancel) {} }
        .onChange(of: details.overlay(for: details.playing), initial: true) { _, overlay in
            // Drawn by the same code as the exported clip, at about screen size.
            let k = max(1, analysis.width / 1080)
            overlayPicture = overlayImage(overlay, width: analysis.width / k, height: analysis.height / k)
        }
        .alert("The clip could not be prepared", isPresented: $exportFailed) { Button("OK", role: .cancel) {} }
    }

    private var lineSummary: String {
        if !analysis.traced { return note == nil ? "None" : "None found" }
        if !lineOn { return "Off" }
        return analysis.drawnByHand ? "Drawn by hand" : String(format: "Strike at %.1f s", analysis.impactSeconds)
    }

    /// The line's switch, and how the tracer got on with this clip: useful when a line
    /// looks wrong, not needed otherwise. A clip with no trace is offered one.
    private var tracerDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tracer line").sonnaLabel()
                .padding(.top, 28)
                .padding(.bottom, 12)
            if analysis.traced {
                LineToggle(isOn: $lineOn)
                SonnaRow(label: analysis.drawnByHand ? "Strike marked at" : "Strike found at", value: String(format: "%.2f s", analysis.impactSeconds))
                if analysis.drawnByHand {
                    SonnaRow(label: "Line drawn", value: lineOn ? "By hand" : "Left off")
                    SonnaRow(label: "In the air", value: String(format: "%.1f s", analysis.lineEnd - analysis.lineStart))
                } else {
                    SonnaRow(label: "Line drawn", value: !lineOn ? "Left off" : analysis.fullFlight ? "Whole flight" : "Up to last sighting")
                    SonnaRow(label: "Ball followed", value: String(format: "%.1f s", analysis.trackedSeconds))
                }
                // Distance is only shown when the app recorded the clip and so knows the lens and tilt.
                if analysis.cameraKnown, let carry = analysis.carryMetres {
                    SonnaRow(label: "Carry, estimated", value: String(format: "%.0f m", carry))
                }
            } else {
                Rectangle().fill(Sonna.line).frame(height: 1)
                Text((note.map { $0 + " " } ?? "") + "The clip goes into the video without a line. It still gets the hole, the score and the shot card.")
                    .sonnaBody()
                    .padding(.top, 14)
            }
            Spacer()
            Text(analysis.traced ? "Line in the wrong place, or on the wrong shot?" : "Is there a shot in it that should have a line?").sonnaBody()
            Button {
                wantsMark = true
                showTracer = false
            } label: {
                Label("Mark the strike yourself", systemImage: "scope")
            }
            .buttonStyle(SonnaButtonStyle(variant: .soft))
            .padding(.top, 10)
            Button {
                wantsDraw = true
                showTracer = false
            } label: {
                Label("Draw the line yourself", systemImage: "pencil.and.outline")
            }
            .buttonStyle(SonnaButtonStyle(variant: .soft))
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
        .background(Sonna.paper.ignoresSafeArea())
    }

    private var number: Int { details.overlay.shot ?? hole.nextShot(for: details.playing) }

    /// "Add to hole 7 as shot 3", or "Start a video of hole 7" for the hole's first shot.
    private var holeTitle: String {
        let name = details.overlay.hole.map { "hole \($0)" } ?? "the hole"
        if details.isGroup { return "Add to \(name): \(details.label(details.playing)), shot \(number)" }
        return hole.shots.isEmpty ? "Start a video of \(name)" : "Add to \(name) as shot \(number)"
    }

    private var holeTitleShort: String {
        (details.overlay.hole.map { "Hole \($0)" } ?? "Hole video") + " \u{00B7} shot \(number)"
    }

    private var courseSummary: String {
        let summary = details.holeSummary
        if summary == "Add", let round = rounds.round { return round.event.isEmpty ? round.course : round.event }
        return summary
    }

    private var shotSummary: String {
        let summary = details.facts.summary(unit: details.overlay.unit)
        return summary.isEmpty ? "Add" : summary
    }

    /// Puts this shot, as trimmed, into the hole video and goes back to the hole.
    private func keep() {
        guard let replay else { return }
        replay.stop()
        if details.overlay.shot == nil { details.overlay.shot = hole.nextShot(for: details.playing) }
        adding = true
        Task {
            do {
                try await hole.keep(shown, range: replay.range, details: details)
                if starred ?? !forHole, let last = hole.shots.last { hole.star(last, true) }
                kept()
            } catch {
                keepFailed = true
            }
            adding = false
        }
    }

    /// Burns the tracer and the on-screen details into the looped part of the clip, then opens the share sheet.
    private func export() {
        guard let replay else { return }
        exporting = true
        let analysis = shown, range = replay.range
        let overlay = details.overlay(for: details.playing), colour = details.colour(details.playing)
        Task {
            let url = TraceModel.exportURL(analysis.hasLine ? "traced-shot" : "shot")
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportClip(analysis, to: url, range: range, overlay: overlay, colour: colour)
                }.value
                let title = details.overlay.club.isEmpty ? "Shot" : details.overlay.club
                let summary = details.holeSummary
                await library.keep(url, kind: .shot, title: title, detail: summary == "Add" ? details.overlay.course : summary)
                if starred ?? !forHole {
                    await highlights.keep(FilmShot(analysis: analysis, range: range, overlay: overlay, colour: colour),
                                          title: title, detail: summary == "Add" ? details.overlay.course : summary)
                }
                savedAlone = true
                shared = SharedClip(url: url)
            } catch {
                exportFailed = true
            }
            exporting = false
        }
    }
}
