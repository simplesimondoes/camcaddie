import AVFoundation
import Foundation

/// Second tracking pass. The first pass finds the launch at about 1080p; a second or so
/// later the ball is one or two source pixels wide and vanishes from that downscaled
/// picture. This pass keeps following it in the full-resolution frames, looking only
/// in a small window around where the flight so far says the ball should be.
///
/// Inside the window the ball is found as a small spot that changed since a frame a
/// few steps back (far enough back that the ball has moved clear of itself), and that
/// stands out from its immediate surroundings. Slow changes such as drifting cloud are
/// larger than the spot and cancel out.
///
/// `seed` is the first-pass track in source pixels. Returns the points added after it.
func followBall(url: URL, seed: [TrackPoint], impact: Double, ballDiameter: Double, until: Double, debug: Bool = false) async throws -> [TrackPoint] {
    guard seed.count >= 5, let lastSeed = seed.last else { return [] }
    let ringSeconds = 0.42
    let src = try await VideoReader.open(url, from: lastSeed.t - ringSeconds - 0.1, length: until - lastSeed.t + 1)
    let W = src.width, H = src.height, fps = src.fps
    let ringMax = max(4, Int(ringSeconds * fps))
    var ring: [(t: Double, luma: [UInt8])] = []
    var pts = seed
    var added: [TrackPoint] = []
    var misses = 0
    let maxMisses = Int(0.30 * fps)
    var diameter = max(2, ballDiameter)

    /// Where the flight so far puts the ball at time t. Early on the ball's speed across
    /// the picture falls away fast (it is flying away from the lens), which a parabola
    /// in time turns into a U-turn, so the prediction uses the same perspective curve as
    /// the image fit, over the most recent half second of points (at least 14).
    let cGrid: [Double] = { var cs: [Double] = [], c = 0.0; while c <= 80 { cs.append(c); c += max(0.1, c * 0.08) }; return cs }()
    var model: ImageFit?
    func refit() {
        var use = pts.filter { $0.t >= pts.last!.t - 0.5 }
        if use.count < 14 { use = Array(pts.suffix(14)) }
        var best: ImageFit?
        for c in cGrid { if let r = fitGiven(use, c: c, t0: impact), r.rms < (best?.rms ?? .infinity) { best = r } }
        model = best
    }
    func predict(_ t: Double) -> (x: Double, y: Double, vx: Double, vy: Double) {
        guard let m = model else { return (pts.last!.x, pts.last!.y, 0, 0) }
        let p = m.pos(t - impact), q = m.pos(t - impact + 0.004)
        return (p.x, p.y, (q.x - p.x) / 0.004, (q.y - p.y) / 0.004)
    }
    refit()
    var lastGood = predict(lastSeed.t)

    while let fr = src.nextFrame() {
        if Task.isCancelled { break }
        if fr.time > until { break }
        let luma = lumaPlane(fr.buffer)
        defer { ring.append((fr.time, luma)); if ring.count > ringMax { ring.removeFirst() } }
        if fr.time <= lastSeed.t + 0.25 / fps { continue }
        guard !ring.isEmpty else { continue }
        let p = predict(fr.time)
        if p.x < 8 || p.y < 8 || p.x > Double(W - 9) || p.y > Double(H - 9) { break }
        let speed = (p.vx * p.vx + p.vy * p.vy).squareRoot() / fps   // px per frame
        // While coasting through missed frames the prediction may not speed up or swerve.
        let s0 = (lastGood.vx * lastGood.vx + lastGood.vy * lastGood.vy).squareRoot() / fps
        if misses >= 2 {
            let cosTurn = (p.vx * lastGood.vx + p.vy * lastGood.vy) / max(1e-9, speed * fps * s0 * fps)
            if speed > 1.5 * s0 + 1.5 || (s0 > 3 && cosTurn < 0.9) { break }
        }
        // Reference frame: far enough back that the ball has cleared its own footprint.
        let need = 2 * diameter + 2
        let k = min(ring.count, max(1, Int((need / max(0.05, speed)).rounded(.up))))
        let ref = ring[ring.count - k]
        let refPos = predict(ref.t)
        let c = diameter > 5 ? 2 : 1            // half-width of the centre box
        let o = c + 2 + Int(diameter / 3)      // half-width of the surround
        let R0 = max(7, 0.45 * speed + 4)
        let R = min(90, Int(R0 + Double(misses) * (0.2 * speed + 1.5)))
        let cx = Int(p.x.rounded()), cy = Int(p.y.rounded())
        // The window is at least 33 px across so there is enough of it to measure noise in;
        // the search itself stays within R of the prediction.
        let Rw = max(R, 16)
        let x0 = max(o, cx - Rw), x1 = min(W - 1 - o, cx + Rw), y0 = max(o, cy - Rw), y1 = min(H - 1 - o, cy + Rw)
        if x1 - x0 < 6 || y1 - y0 < 6 { break }
        let ww = x1 - x0 + 1, hh = y1 - y0 + 1
        // Temporal difference over the window plus the filter margin.
        let dw = ww + 2 * o, dh = hh + 2 * o
        var d = [Int32](repeating: 0, count: dw * dh)
        for y in 0..<dh {
            let row = (y0 - o + y) * W + (x0 - o)
            for x in 0..<dw { d[y * dw + x] = Int32(luma[row + x]) - Int32(ref.luma[row + x]) }
        }
        // Centre mean minus surround mean.
        var resp = [Float](repeating: 0, count: ww * hh)
        let nc = Float((2 * c + 1) * (2 * c + 1)), no = Float((2 * o + 1) * (2 * o + 1)) - nc
        for y in 0..<hh {
            for x in 0..<ww {
                var sc: Int32 = 0, so: Int32 = 0
                for dy in -o...o {
                    let row = (y + o + dy) * dw + (x + o)
                    for dx in -o...o {
                        let v = d[row + dx]
                        so += v
                        if abs(dy) <= c && abs(dx) <= c { sc += v }
                    }
                }
                resp[y * ww + x] = Float(sc) / nc - Float(so - sc) / no
            }
        }
        let mags = resp.map { abs($0) }.sorted()
        let sigma = max(0.6, 1.4826 * mags[mags.count / 2])
        // Best spot, favouring ones near the prediction; the ball's old position in the
        // reference frame shows up too (with the opposite sign) and is skipped.
        var best: (score: Float, x: Int, y: Int, v: Float)?
        let s2 = Float(max(4, R * R)) / 2.5
        for y in 0..<hh {
            for x in 0..<ww {
                let v = resp[y * ww + x]
                let ddx = Float(x0 + x) - Float(p.x), ddy = Float(y0 + y) - Float(p.y)
                let r2 = ddx * ddx + ddy * ddy
                if r2 > Float(R * R) { continue }
                let gx = Double(x0 + x) - refPos.x, gy = Double(y0 + y) - refPos.y
                if gx * gx + gy * gy < diameter * diameter && speed * Double(k) > diameter { continue }
                let score = abs(v) * exp(-r2 / (2 * s2))
                if score > (best?.score ?? 0) { best = (score, x, y, v) }
            }
        }
        var found: TrackPoint?
        // After missed frames the search is wider, and a spot found out towards its edge
        // has to be that much clearer to count. A faint speck well off the ball's course is
        // noise; taking it for the ball bends the line, and the next speck bends it again,
        // until the track is wandering across the picture after nothing.
        let off = best.map { b -> Double in
            let ddx = Double(x0 + b.x) - p.x, ddy = Double(y0 + b.y) - p.y
            return (ddx * ddx + ddy * ddy).squareRoot()
        } ?? 0
        if let b = best, abs(b.v) >= max(5 * sigma, 3.5) * Float(max(1, (off / R0) * (off / R0))) {
            // Sub-pixel centre: weighted by same-sign response around the peak.
            var sw: Float = 0, sx: Float = 0, sy: Float = 0
            for dy in -2...2 { for dx in -2...2 {
                let x = b.x + dx, y = b.y + dy
                if x < 0 || y < 0 || x >= ww || y >= hh { continue }
                let v = resp[y * ww + x] * (b.v > 0 ? 1 : -1)
                if v > abs(b.v) * 0.4 { sw += v; sx += v * Float(x); sy += v * Float(y) }
            } }
            found = TrackPoint(t: fr.time, x: Double(x0) + Double(sx / sw), y: Double(y0) + Double(sy / sw))
        }
        if debug {
            print(String(format: "  follow %.3f: predict (%.0f,%.0f) v %.1f px/f, k %d, R %d, sigma %.1f, best %.1f -> %@", fr.time, p.x, p.y, speed, k, R, sigma,
                         abs(best?.v ?? 0), found.map { String(format: "(%.1f,%.1f)", $0.x, $0.y) } ?? "miss"))
        }
        if let f = found {
            pts.append(f); added.append(f); misses = 0
            refit(); lastGood = predict(f.t)
            // The ball shrinks as it flies away; let the size estimate follow slowly down.
            diameter = max(2, diameter * 0.995)
        } else {
            misses += 1
            if misses > maxMisses { break }
        }
    }
    src.reader.cancelReading()
    // Drop stragglers: a point with fewer than two neighbours within five frames is
    // more likely noise than ball, and everything after a quarter-second hole with
    // little behind it goes too.
    let all = seed + added
    var kept = added.filter { p in all.filter { abs($0.t - p.t) <= max(5.5 / fps, 0.12) && $0.t != p.t }.count >= 2 }
    var prev = lastSeed.t
    for (i, p) in kept.enumerated() {
        if p.t - prev > 0.25 && kept.count - i < 8 { kept = Array(kept.prefix(i)); break }
        prev = p.t
    }
    return kept.count >= 4 ? kept : []
}
