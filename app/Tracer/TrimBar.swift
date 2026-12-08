import SwiftUI

/// The part of the clip that is kept, with a handle at each end to drag. The strike
/// is marked on it and always stays inside; a thin line shows where the replay is.
/// A clip with no trace has no strike, and its ends only have to stay half a second apart.
struct TrimBar: View {
    let replay: ReplayPlayer
    /// The stretch of the clip the bar covers, in seconds.
    let window: ClosedRange<Double>
    /// When the ball is struck, in clip seconds. Nil for a clip with no trace.
    let strike: Double?
    @State private var grabbed: Double?

    private let grip: CGFloat = 16
    private let reach: CGFloat = 44

    private var latestStart: Double { max(window.lowerBound, strike.map { $0 - 0.3 } ?? replay.range.upperBound - 0.5) }
    private var earliestEnd: Double { min(window.upperBound, strike.map { $0 + 0.5 } ?? replay.range.lowerBound + 0.5) }

    var body: some View {
        GeometryReader { geo in
            let span = max(0.1, window.upperBound - window.lowerBound)
            let track = max(1, geo.size.width - 2 * grip)
            let perPoint = span / Double(track)
            let a = place(replay.range.lowerBound, span, track), b = place(replay.range.upperBound, span, track)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10).fill(Sonna.paperSoft)
                Rectangle().fill(Sonna.signal.opacity(0.5))
                    .frame(width: max(0, b - a))
                    .offset(x: a)
                if let strike {
                    Rectangle().fill(Sonna.ink)
                        .frame(width: 2)
                        .offset(x: place(strike, span, track) - 1)
                        .accessibilityHidden(true)
                }
                TimelineView(.animation) { _ in
                    let now = replay.player.currentTime().seconds
                    Rectangle().fill(Sonna.ink.opacity(0.5))
                        .frame(width: 1.5)
                        .offset(x: place(now.isFinite ? now : replay.range.lowerBound, span, track))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                handle(start: true)
                    .offset(x: a - grip)
                    .gesture(drag(start: true, perPoint: perPoint))
                handle(start: false)
                    .offset(x: b + grip - reach)
                    .gesture(drag(start: false, perPoint: perPoint))
            }
        }
        .frame(height: 44)
    }

    private func place(_ time: Double, _ span: Double, _ track: CGFloat) -> CGFloat {
        let t = min(max(time, window.lowerBound), window.upperBound)
        return grip + CGFloat((t - window.lowerBound) / span) * track
    }

    /// The dark end piece. Its touch area reaches into the kept part, so it is easy to grab.
    private func handle(start: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: start ? 10 : 0, bottomLeadingRadius: start ? 10 : 0,
                               bottomTrailingRadius: start ? 0 : 10, topTrailingRadius: start ? 0 : 10)
            .fill(Sonna.ink)
            .frame(width: grip)
            .overlay { Capsule().fill(Sonna.paper).frame(width: 3, height: 16) }
            .frame(width: reach, alignment: start ? .leading : .trailing)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(start ? "Start of the clip" : "End of the clip")
            .accessibilityValue(String(format: "%.1f seconds", start ? replay.range.lowerBound : replay.range.upperBound))
            .accessibilityAdjustableAction { direction in
                move(start: start, to: (start ? replay.range.lowerBound : replay.range.upperBound) + (direction == .increment ? 0.5 : -0.5))
                replay.endPreview()
            }
    }

    private func drag(start: Bool, perPoint: Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let from = grabbed ?? (start ? replay.range.lowerBound : replay.range.upperBound)
                if grabbed == nil { grabbed = from }
                move(start: start, to: from + Double(value.translation.width) * perPoint)
            }
            .onEnded { _ in
                grabbed = nil
                replay.endPreview()
            }
    }

    /// Moves one end, keeping the strike inside, and shows the frame it lands on.
    private func move(start: Bool, to time: Double) {
        if start {
            let value = min(max(window.lowerBound, time), latestStart)
            replay.range = value...max(value, replay.range.upperBound)
            replay.preview(at: value)
        } else {
            let value = max(min(window.upperBound, time), earliestEnd)
            replay.range = min(value, replay.range.lowerBound)...value
            replay.preview(at: value)
        }
    }
}

/// The trim bar with a line under it saying what it is and how long the clip now runs.
struct TrimControl: View {
    let replay: ReplayPlayer
    let window: ClosedRange<Double>
    let strike: Double?

    var body: some View {
        VStack(spacing: 6) {
            TrimBar(replay: replay, window: window, strike: strike)
            HStack {
                Text("Drag the ends to trim")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Sonna.inkMute)
                Spacer()
                Text(String(format: "%.1f s", replay.range.upperBound - replay.range.lowerBound))
                    .font(.system(size: 13, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Sonna.ink)
            }
        }
    }
}
