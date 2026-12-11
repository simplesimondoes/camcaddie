import AVFoundation
import CoreGraphics

/// A tracer line drawn by hand, for a shot the ball could not be followed in:
/// where the ball starts, where it comes down, and the point the line rises to.
/// Points are in the clip's own pixels, upright, from the top left.
public struct DrawnLine: Sendable, Equatable {
    /// Clip time of the strike, in seconds.
    public var strike: Double
    /// Clip time at which the ball comes down or goes out of sight.
    public var landing: Double
    public var start: CGPoint
    public var end: CGPoint
    /// The line passes through this point halfway along. Moving it up or down
    /// sets the height, moving it sideways sets the curve.
    public var apex: CGPoint

    public init(strike: Double, landing: Double, start: CGPoint, end: CGPoint, apex: CGPoint) {
        self.strike = strike; self.landing = landing; self.start = start; self.end = end; self.apex = apex
    }

    /// Where the line is, `part` of the way along it (0 at the ball, 1 where it comes down).
    public func point(_ part: Double) -> CGPoint {
        let s = CGFloat(min(1, max(0, part)))
        // A curve through the apex at its midpoint, with a rounded top: two handles at the
        // height of the top, set apart sideways. A plain parabola between a ball and a landing
        // spot that sit almost above each other, as they do from behind, comes to a sharp point.
        let rise = max(1, min(start.y, end.y) - apex.y)
        let top = (8 * apex.y - start.y - end.y) / 6
        let middle = (8 * apex.x - start.x - end.x) / 6
        let side: CGFloat = end.x >= start.x ? 1 : -1
        let spread = side * max(abs(end.x - start.x) * 0.45, rise * 0.16)
        let a = (1 - s) * (1 - s) * (1 - s), b = 3 * (1 - s) * (1 - s) * s, c = 3 * (1 - s) * s * s, d = s * s * s
        return CGPoint(x: a * start.x + b * (middle - spread) + c * (middle + spread) + d * end.x,
                       y: a * start.y + (b + c) * top + d * end.y)
    }

    /// The whole line, for showing it while it is being drawn.
    public func path(samples: Int = 96) -> [CGPoint] {
        (0...max(2, samples)).map { point(Double($0) / Double(max(2, samples))) }
    }

    /// A first guess at the apex for a line between two points in a clip of this height.
    public static func apexGuess(from start: CGPoint, to end: CGPoint, clipHeight: Int) -> CGPoint {
        let rise = max(CGFloat(clipHeight) * 0.18, abs(end.y - start.y) * 0.6)
        return CGPoint(x: (start.x + end.x) / 2, y: max(CGFloat(clipHeight) * 0.04, min(start.y, end.y) - rise))
    }
}

/// How far along its line the ball is, `part` of the way through its flight. Seen from
/// behind, the ball crosses the picture fastest off the club and slows as it gets smaller.
public func drawnProgress(_ part: Double) -> Double {
    let u = min(1, max(0, part))
    return 0.3 * u + 0.7 * (1 - pow(1 - u, 2.4))
}

/// The clip with a line drawn by hand in place of a tracked one. Nothing is written.
public func drawnClip(input: URL, line: DrawnLine) async throws -> TraceAnalysis {
    let plain = try await untracedClip(input: input)
    let seconds = plain.lineEnd
    let strike = min(max(0, line.strike), max(0, seconds - 0.3))
    let flightTime = max(0.3, min(line.landing, seconds) - strike)
    let steps = max(24, Int((flightTime * 120).rounded()))
    var xs: [Double] = [], ys: [Double] = []
    for i in 0...steps {
        let p = line.point(drawnProgress(Double(i) / Double(steps)))
        xs.append(Double(p.x)); ys.append(Double(p.y))
    }
    let flight = Flight(model: "drawn", t0: strike, landing: flightTime, landingSource: "drawn", rms: 0,
                        dt: flightTime / Double(steps), xs: xs, ys: ys)
    return TraceAnalysis(input: input, width: plain.width, height: plain.height, impactSeconds: strike, trackedSeconds: 0,
                         fullFlight: true, carryMetres: nil, apexMetres: nil, cameraKnown: false,
                         lineStart: strike, lineEnd: strike + flightTime, flight: flight)
}
