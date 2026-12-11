import AVFoundation
import CamTraceKit
import SwiftUI

/// A clip waiting for its line to be drawn by hand.
struct DrawRequest: Identifiable {
    let id = UUID()
    let clip: URL
    /// Size of the clip as it plays, upright, in pixels.
    let width: Int
    let height: Int
    /// Where to open the clip, in seconds. Nil opens it at the sharpest sound, if there is one.
    let start: Double?
    /// Which of the line colours to draw in.
    var colour = 0
}

/// Lets the line be drawn by hand, for a shot the ball could not be followed in:
/// the ball at the strike, where it comes down, then the height and the curve.
struct DrawLineView: View {
    enum Step: Int { case ball, landing, shape }

    let request: DrawRequest
    let done: (DrawnLine) -> Void
    let cancel: () -> Void
    @State private var marker: StrikeMarker?
    @State private var step = Step.ball
    @State private var ball: CGPoint?
    @State private var strike = 0.0
    @State private var end: CGPoint?
    @State private var landing = 0.0
    @State private var apex: CGPoint?
    /// Set once the apex has been moved by hand, so moving an end no longer resets it.
    @State private var shaped = false
    /// Where the dot was when the finger came down, while a drag is moving it.
    @State private var grabbed: CGPoint?
    /// The frame on show as a picture, for the magnifier.
    @State private var still: CGImage?
    @State private var stills: AVAssetImageGenerator?

    private var line: DrawnLine? {
        guard let ball, let end, step != .ball else { return nil }
        let top = apex ?? DrawnLine.apexGuess(from: ball, to: end, clipHeight: request.height)
        return DrawnLine(strike: strike, landing: landing, start: ball, end: end, apex: top)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "Draw the line · \(step.rawValue + 1) of 3").sonnaLabel()
                Spacer()
                Button("Cancel", action: cancel)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 4)

            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Sonna.paperSoft)
                .clipShape(RoundedRectangle(cornerRadius: 16))

            Text(prompt)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Sonna.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .padding(.top, 12)

            if let marker {
                // With the line drawn, the clip can be run from the strike to the landing to see
                // that the line sits over the ball all the way.
                Slider(value: Binding(get: { marker.position }, set: { marker.scrub(to: $0) }),
                       in: step == .shape ? strike...max(strike + 0.1, landing) : 0...max(0.1, marker.duration))
                    .tint(Sonna.ink)
                    .accessibilityLabel(step == .shape ? "Follow the ball along the line" : "Place in the clip")
                    .padding(.top, 4)
                if step == .shape {
                    HStack(spacing: 6) {
                        nudge("arrow.left", "Move the top of the line left") { shift(-1, 0) }
                        nudge("arrow.right", "Move the top of the line right") { shift(1, 0) }
                        nudge("arrow.up", "Make the line higher") { shift(0, -1) }
                        nudge("arrow.down", "Make the line lower") { shift(0, 1) }
                        Spacer(minLength: 0)
                        nudge("minus", "A tenth of a second less in the air") { air(-0.1, marker) }
                        VStack(spacing: 1) {
                            Text(String(format: "%.1f s", landing - strike))
                                .font(.system(size: 15, weight: .bold)).monospacedDigit()
                                .foregroundStyle(Sonna.ink)
                            Text("in the air")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Sonna.inkMute)
                        }
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                        nudge("plus", "A tenth of a second more in the air") { air(0.1, marker) }
                    }
                    .padding(.top, 6)
                }
                if step != .shape {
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
                }
                HStack(spacing: 8) {
                    if step != .ball {
                        Button("Back") { back(marker) }
                            .buttonStyle(SonnaButtonStyle(variant: .soft))
                    }
                    Button(nextTitle(marker)) { forward(marker) }
                        .buttonStyle(SonnaButtonStyle(variant: step == .shape ? .signal : .primary))
                        .disabled(!ready(marker))
                        .opacity(ready(marker) ? 1 : 0.35)
                }
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .onAppear {
            if marker == nil { marker = StrikeMarker(request: MarkRequest(clip: request.clip, start: request.start)) }
        }
        .onDisappear { marker?.stop() }
        .task(id: marker.map { Int(($0.position * 240).rounded()) }) {
            guard let marker, step != .shape else { return }
            if stills == nil {
                let maker = AVAssetImageGenerator(asset: AVURLAsset(url: request.clip))
                maker.appliesPreferredTrackTransform = true
                maker.requestedTimeToleranceBefore = .zero
                maker.requestedTimeToleranceAfter = .zero
                maker.maximumSize = CGSize(width: 2160, height: 2160)
                stills = maker
            }
            // Wait for the slider to settle: a frame per step is plenty.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let stills else { return }
            if let made = try? await stills.image(at: CMTime(seconds: marker.position, preferredTimescale: 600)).image, !Task.isCancelled {
                still = made
            }
        }
    }

    private var prompt: String {
        switch step {
        case .ball: "Stop on the frame where the club meets the ball, then touch the ball. Drag anywhere to nudge the ring: the magnifier shows what is under it."
        case .landing: "Move on to where the ball comes down or goes out of sight, then touch that spot in the picture."
        case .shape: "Drag for the height and the curve, and use the arrows for small moves. Set how long the ball is in the air, then slide through the clip to check."
        }
    }

    /// What to touch in the picture, shown over it until the dot for this step is placed.
    private var hint: String? {
        switch step {
        case .ball: ball == nil ? "Touch the ball" : nil
        case .landing: end == nil ? "Touch where it lands" : nil
        case .shape: nil
        }
    }

    /// The main button says what is still missing, so it never looks ready when it is not.
    private func nextTitle(_ marker: StrikeMarker) -> String {
        switch step {
        case .ball: ball == nil ? "Touch the ball first" : "Next"
        case .landing:
            if marker.position < strike + 0.3 { "Move on past the strike" }
            else if end == nil { "Touch the spot first" }
            else { "Next" }
        case .shape: "Use this line"
        }
    }

    /// The clip's frame with the line and its dots over it, sized to the clip so a
    /// touch can be read straight off in clip pixels.
    private var picture: some View {
        GeometryReader { geo in
            let k = geo.size.width / CGFloat(max(1, request.width))
            ZStack {
                if let marker { PlayerLayerView(player: marker.player).allowsHitTesting(false) }
                Canvas { context, _ in
                    if let line {
                        let points = line.path()
                        var path = Path()
                        path.move(to: CGPoint(x: points[0].x * k, y: points[0].y * k))
                        for p in points.dropFirst() { path.addLine(to: CGPoint(x: p.x * k, y: p.y * k)) }
                        let unit = CGFloat(min(request.width, request.height)) / 1080 * k
                        for stroke in tracerStrokes(colour: request.colour) {
                            context.stroke(path, with: .color(Color(red: stroke.red, green: stroke.green, blue: stroke.blue).opacity(stroke.alpha)),
                                           style: StrokeStyle(lineWidth: stroke.width * unit, lineCap: .round, lineJoin: .round))
                        }
                    }
                    if let ball { dot(ball, k: k, active: step == .ball, in: &context) }
                    if let end, step != .ball { dot(end, k: k, active: step == .landing, in: &context) }
                    if let line, step == .shape {
                        dot(line.apex, k: k, active: true, in: &context)
                        // Where the line says the ball is in the frame on show.
                        if let marker, landing > strike {
                            let at = line.point(drawnProgress((marker.position - strike) / (landing - strike)))
                            let c = CGPoint(x: at.x * k, y: at.y * k)
                            context.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(.white))
                            context.stroke(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(.black.opacity(0.6)), lineWidth: 1.5)
                        }
                    }
                }
                .allowsHitTesting(false)
                if step != .shape, let current, let still {
                    // Out of the finger's way: in the top corner away from the dot.
                    let left = current.x * k > geo.size.width / 2
                    magnifier(still, at: current)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .topLeading : .topTrailing)
                        .padding(10)
                        .allowsHitTesting(false)
                }
                if let hint {
                    Label(hint, systemImage: "hand.tap.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.signalInk)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Sonna.signal, in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                        .allowsHitTesting(false)
                }
                // The touch layer sits on top of everything, so nothing under it can take the touch.
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { touch in
                            let moved = hypot(touch.translation.width, touch.translation.height) > 8
                            if let from = grabbed ?? (moved ? current : nil) {
                                // A drag moves the dot by as much as the finger moves,
                                // so the finger does not have to sit on top of the ball.
                                if moved {
                                    grabbed = from
                                    // The top of the line moves at half the finger's speed, for a finer hand.
                                    let gear: CGFloat = step == .shape ? 0.5 : 1
                                    place(clamped(CGPoint(x: from.x + touch.translation.width / k * gear,
                                                          y: from.y + touch.translation.height / k * gear)))
                                }
                            } else if current == nil {
                                place(clamped(CGPoint(x: touch.location.x / k, y: touch.location.y / k)))
                            }
                        }
                        .onEnded { touch in
                            let moved = hypot(touch.translation.width, touch.translation.height) > 8
                            if grabbed == nil, !moved {
                                place(clamped(CGPoint(x: touch.location.x / k, y: touch.location.y / k)))
                            }
                            grabbed = nil
                        })
            }
            .accessibilityLabel("The clip. Touch it to place the dot for this step.")
        }
        .aspectRatio(CGFloat(max(1, request.width)) / CGFloat(max(1, request.height)), contentMode: .fit)
    }

    /// The frame four times life size around the dot, so the ball can be seen while a
    /// finger is on the picture.
    private func magnifier(_ image: CGImage, at point: CGPoint) -> some View {
        let side: CGFloat = 132, zoom: CGFloat = 4
        return Canvas { context, size in
            // Clip pixels to magnifier points: the same fit as the picture, times the zoom.
            let scale = size.width / CGFloat(max(1, request.width)) * zoom * (UIScreen.main.bounds.width - 40) / side
            let w = CGFloat(request.width) * scale, h = CGFloat(request.height) * scale
            context.draw(Image(decorative: image, scale: 1),
                         in: CGRect(x: size.width / 2 - point.x * scale, y: size.height / 2 - point.y * scale, width: w, height: h))
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r: CGFloat = 16
            let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            context.stroke(ring, with: .color(.black.opacity(0.55)), lineWidth: 3.5)
            context.stroke(ring, with: .color(Sonna.signal), lineWidth: 2)
            context.fill(Path(ellipseIn: CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)), with: .color(.white))
        }
        .frame(width: side, height: side)
        .background(Sonna.ink)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white, lineWidth: 3))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }

    /// A ring with a small centre, so what is under the dot can still be seen.
    private func dot(_ point: CGPoint, k: CGFloat, active: Bool, in context: inout GraphicsContext) {
        let centre = CGPoint(x: point.x * k, y: point.y * k)
        let r: CGFloat = active ? 13 : 9
        let ring = Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        context.stroke(ring, with: .color(.black.opacity(0.55)), lineWidth: 4)
        context.stroke(ring, with: .color(active ? Sonna.signal : .white), lineWidth: 2)
        context.fill(Path(ellipseIn: CGRect(x: centre.x - 1.5, y: centre.y - 1.5, width: 3, height: 3)), with: .color(.white))
    }

    /// The dot this step moves, if it has been placed.
    private var current: CGPoint? {
        switch step {
        case .ball: ball
        case .landing: end
        case .shape: line?.apex
        }
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(0, point.x), CGFloat(request.width)), y: min(max(0, point.y), CGFloat(request.height)))
    }

    private func place(_ point: CGPoint) {
        marker?.pause()
        switch step {
        case .ball: ball = point
        case .landing: end = point
        case .shape: apex = point; shaped = true
        }
    }

    private func ready(_ marker: StrikeMarker) -> Bool {
        switch step {
        case .ball: ball != nil
        case .landing: end != nil && marker.position >= strike + 0.3
        case .shape: line != nil
        }
    }

    private func forward(_ marker: StrikeMarker) {
        switch step {
        case .ball:
            strike = marker.position
            step = .landing
            // A full shot is in the air for a few seconds: start the search there.
            marker.scrub(to: max(landing, min(marker.duration, strike + 3)))
        case .landing:
            landing = marker.position
            if !shaped { apex = nil }
            step = .shape
            // Start a little way into the flight, where the ball is still easy to see.
            marker.scrub(to: strike + min(0.6, (landing - strike) / 3))
        case .shape:
            guard let line else { return }
            marker.stop()
            done(line)
        }
    }

    private func back(_ marker: StrikeMarker) {
        switch step {
        case .ball: break
        case .landing:
            landing = marker.position
            step = .ball
            marker.scrub(to: strike)
        case .shape:
            step = .landing
            marker.scrub(to: landing)
        }
    }

    /// Moves the top of the line a small step: about a four hundredth of the picture's width.
    private func shift(_ x: CGFloat, _ y: CGFloat) {
        guard let from = line?.apex else { return }
        let by = max(1, CGFloat(request.width) / 400)
        apex = clamped(CGPoint(x: from.x + x * by, y: from.y + y * by))
        shaped = true
    }

    /// Makes the flight longer or shorter, for a ball that cannot be seen coming down.
    private func air(_ change: Double, _ marker: StrikeMarker) {
        let longest = max(strike + 0.3, marker.duration)
        let seconds = ((landing - strike + change) * 10).rounded() / 10
        landing = min(longest, strike + max(0.3, seconds))
        if marker.position > landing { marker.scrub(to: landing) }
    }

    private func nudge(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .frame(width: 44, height: 44)
                .background(Sonna.paperSoft, in: Circle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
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
