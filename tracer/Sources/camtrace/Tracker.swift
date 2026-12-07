import Foundation

struct Cand {
    var x: Double
    var y: Double
    var area: Int
    var peak: Int
    var core: Int = 0  // pixels at or above half the peak: a size that does not depend on the threshold
}

struct TrackPoint: Codable {
    var t: Double  // video time, seconds
    var x: Double  // pixels, origin top-left
    var y: Double
}

/// Small blobs that differ from the pre-impact background.
func findCandidates(luma: [UInt8], bg: [UInt8], w: Int, h: Int, thrMap: [UInt8], maxArea: Int) -> [Cand] {
    // Global brightness offset, so a small exposure drift does not light up the frame.
    var sum = 0, cnt = 0
    var i = 0
    while i < luma.count { sum += Int(luma[i]) - Int(bg[i]); cnt += 1; i += 97 }
    let offset = cnt > 0 ? sum / cnt : 0

    var mask = [UInt8](repeating: 0, count: w * h)
    var diff = [UInt8](repeating: 0, count: w * h)
    luma.withUnsafeBufferPointer { l in bg.withUnsafeBufferPointer { b in
        for p in 0..<(w * h) {
            let d = abs(Int(l[p]) - Int(b[p]) - offset)
            if d > Int(thrMap[p]) { mask[p] = 1; diff[p] = UInt8(min(255, d)) }
        }
    } }

    var out: [Cand] = []
    var stack: [Int32] = []
    stack.reserveCapacity(4096)
    for y0 in 2..<(h - 2) {
        for x0 in 2..<(w - 2) where mask[y0 * w + x0] == 1 {
            mask[y0 * w + x0] = 2
            stack.removeAll(keepingCapacity: true)
            stack.append(Int32(y0 * w + x0))
            var area = 0, peak = 0
            var members: [Int32] = []
            var sx = 0.0, sy = 0.0, sw = 0.0
            var minX = x0, maxX = x0, minY = y0, maxY = y0
            while let p32 = stack.popLast() {
                let p = Int(p32), py = p / w, px = p - py * w
                area += 1
                if area <= maxArea { members.append(p32) }
                let d = Int(diff[p])
                if d > peak { peak = d }
                sx += Double(px * d); sy += Double(py * d); sw += Double(d)
                if px < minX { minX = px }; if px > maxX { maxX = px }
                if py < minY { minY = py }; if py > maxY { maxY = py }
                for dy in -1...1 {
                    let ny = py + dy
                    if ny < 0 || ny >= h { continue }
                    for dx in -1...1 {
                        let nx = px + dx
                        if nx < 0 || nx >= w { continue }
                        let q = ny * w + nx
                        if mask[q] == 1 { mask[q] = 2; stack.append(Int32(q)) }
                    }
                }
            }
            let bw = maxX - minX + 1, bh = maxY - minY + 1
            if area <= maxArea && bw <= 6 * bh + 2 && bh <= 6 * bw + 2 && sw > 0 {
                let half = peak / 2
                let core = members.reduce(0) { $0 + (Int(diff[Int($1)]) >= half ? 1 : 0) }
                out.append(Cand(x: sx / sw, y: sy / sw, area: area, peak: peak, core: core))
            }
        }
    }
    if out.count > 250 { out.sort { $0.peak > $1.peak }; out.removeLast(out.count - 250) }
    return out
}

/// Noise level from two consecutive still frames (robust sigma of their difference).
func noiseSigma(_ a: [UInt8], _ b: [UInt8]) -> Double {
    var d: [Int] = []
    var i = 0
    while i < a.count { d.append(abs(Int(a[i]) - Int(b[i]))); i += 53 }
    d.sort()
    return Double(d[d.count / 2]) * 1.4826 / 2.0.squareRoot() + 0.5
}

/// Links candidates into the one chain that behaves like a launched ball:
/// starts just after impact, rises, and keeps a smoothly decaying apparent speed.
func linkBall(frames: [(t: Double, cands: [Cand])], width: Int, height: Int, scale: Double, fps: Double,
              impact: Double, origins: [Cand]) -> (chain: [TrackPoint], ghosts: [Cand], origin: Cand?) {
    var frames = frames
    let n = frames.count
    guard n > 3 else { return ([], [], nil) }
    // Ghosts: spots that light up in most of the first quarter second and never move
    // (where the club and ball used to be in the background frame). The ball is far
    // too fast this early to be mistaken for one. Drop them from every frame.
    let early = Array(frames[min(3, n - 1)..<min(n, 3 + max(6, Int(fps * 0.25)))])
    var ghosts: [Cand] = []
    if let seed = early.first {
        for c in seed.cands {
            let hits = early.filter { f in f.cands.contains { abs($0.x - c.x) < 1.5 * scale && abs($0.y - c.y) < 1.5 * scale } }.count
            if hits * 10 >= early.count * 6 { ghosts.append(c) }
        }
    }
    for i in 0..<n {
        frames[i].cands.removeAll { c in ghosts.contains { abs($0.x - c.x) < 2.5 * scale && abs($0.y - c.y) < 2.5 * scale } }
    }
    let minStep = 3.0 * scale, maxStep = 0.2 * Double(min(width, height))
    let longMiss = max(3, Int(fps * 0.2))
    var pool: [[TrackPoint]] = []

    for s in 0..<min(12, n - 1) {
        for a in frames[s].cands {
            for b in frames[s + 1].cands {
                var vx = b.x - a.x, vy = b.y - a.y
                let step = (vx * vx + vy * vy).squareRoot()
                if step < minStep || step > maxStep || vy >= 0 { continue }
                let ratio = Double(b.area) / Double(a.area)
                if ratio < 0.25 || ratio > 4 { continue }
                // A launched ball climbs: reject pairs travelling flatter than about 8 degrees.
                if -vy < 0.14 * step { continue }
                var chain = [TrackPoint(t: frames[s].t, x: a.x, y: a.y), TrackPoint(t: frames[s + 1].t, x: b.x, y: b.y)]
                var lx = b.x, ly = b.y, li = s + 1
                var lastArea = b.area
                var k = s + 2
                while k < n {
                    let gap = Double(k - li)
                    if k - li > (chain.count < 5 ? 2 : longMiss) { break }
                    let px = lx + vx * 0.9 * gap, py = ly + vy * 0.9 * gap
                    let speed = (vx * vx + vy * vy).squareRoot()
                    let gate = max(5 * scale, 0.45 * speed * gap)
                    var bd = gate, bc: Cand?
                    for c in frames[k].cands {
                        let d = ((c.x - px) * (c.x - px) + (c.y - py) * (c.y - py)).squareRoot()
                        if d >= bd { continue }
                        // The ball shrinks gradually; it never swaps size with a speck of noise.
                        let grow = Double(c.area) / Double(lastArea)
                        if grow < 0.2 || grow > 3 { continue }
                        // A ball's apparent speed fades smoothly and it does not turn corners.
                        // While it is still moving fast enough to tell, hold candidates to that.
                        if speed > 2 * scale {
                            let nx = (c.x - lx) / gap, ny = (c.y - ly) / gap
                            let ns = (nx * nx + ny * ny).squareRoot()
                            if ns < 0.45 * speed || ns > 1.25 * speed { continue }
                            if (nx * vx + ny * vy) / (ns * speed) < 0.85 { continue }
                        }
                        bd = d; bc = c
                    }
                    if let c = bc {
                        vx = (c.x - lx) / gap; vy = (c.y - ly) / gap
                        lx = c.x; ly = c.y; li = k; lastArea = c.area
                        chain.append(TrackPoint(t: frames[k].t, x: c.x, y: c.y))
                    }
                    k += 1
                }
                if chain.count >= 5 { pool.append(chain) }
            }
        }
    }
    // Longest chain that is also smooth. In cluttered areas (a treeline, textured
    // rough) a chain can hop between unrelated specks that happen to line up; those
    // jitter around any smooth curve, a real ball does not. No smooth chain, no track:
    // better to say so than to draw a tracer on the wrong thing.
    pool.sort { $0.count > $1.count }
    var best: [TrackPoint] = []
    var seen = Set<String>()
    var tested = 0
    for chain in pool {
        let key = "\(Int(chain[0].t * 1000))-\(Int(chain[chain.count - 1].x))-\(Int(chain[chain.count - 1].y))-\(chain.count)"
        if seen.contains(key) { continue }
        seen.insert(key)
        tested += 1
        if tested > 400 { break }
        // A struck ball leaves fast and climbs. Shadows, a club being waved and drifting
        // grass make long smooth chains too, but slow or flat ones.
        let m = min(chain.count - 1, 3)
        let dt0 = chain[m].t - chain[0].t
        let d0 = ((chain[m].x - chain[0].x) * (chain[m].x - chain[0].x) + (chain[m].y - chain[0].y) * (chain[m].y - chain[0].y)).squareRoot()
        if dt0 <= 0 || d0 / dt0 < 0.5 * Double(min(width, height)) { continue }
        var pathLen = 0.0
        for i in 1..<chain.count { pathLen += ((chain[i].x - chain[i - 1].x) * (chain[i].x - chain[i - 1].x) + (chain[i].y - chain[i - 1].y) * (chain[i].y - chain[i - 1].y)).squareRoot() }
        let rise = chain[0].y - chain.map { $0.y }.min()!
        if rise < 0.25 * pathLen { continue }
        guard let fit = fitImage(chain, impact: impact, fps: fps) else { continue }
        if fit.fit.rms <= 1.6 * scale && fit.inliers.count >= max(5, chain.count * 8 / 10) { best = chain; break }
    }
    guard best.count >= 2 else { return ([], ghosts, nil) }
    // Which resting ball did it come from, if any: on the line it left along, and no
    // further back than its speed allows.
    var origin: Cand?
    let vx = best[1].x - best[0].x, vy = best[1].y - best[0].y
    let step = (vx * vx + vy * vy).squareRoot() / max(1, ((best[1].t - best[0].t) * fps).rounded())
    let k = max(0.5, (best[0].t - impact) * fps)
    var bestAcross = Double.infinity
    for o in origins {
        let ox = best[0].x - o.x, oy = best[0].y - o.y
        let od = (ox * ox + oy * oy).squareRoot()
        if od > step * (k + 1) * 2 + 10 * scale || od < 1 { continue }
        let cosv = (ox * vx + oy * vy) / (od * (vx * vx + vy * vy).squareRoot())
        if cosv < 0.94 { continue }
        let across = od * (1 - cosv * cosv).squareRoot()
        if across < bestAcross { bestAcross = across; origin = o }
    }
    return (best, ghosts, origin)
}

/// The ball is part of the pre-impact background, so once it leaves, the spot
/// where it sat shows up as a ghost. It is the ghost lying just behind the start
/// of the track, on the line the ball left along. Its position is the address
/// point and its size gives the ball's apparent radius, hence the range.
func addressBlob(ghosts: [Cand], chain: [TrackPoint], scale: Double) -> Cand? {
    guard chain.count >= 2 else { return nil }
    let vx = chain[1].x - chain[0].x, vy = chain[1].y - chain[0].y
    let step = (vx * vx + vy * vy).squareRoot()
    guard step > 0 else { return nil }
    var best: Cand?
    var bestScore = Double.infinity
    for g in ghosts {
        let dx = chain[0].x - g.x, dy = chain[0].y - g.y
        let along = (dx * vx + dy * vy) / step
        let across = abs(dx * vy - dy * vx) / step
        if along < 0.3 * step || along > 4 * step || across > 0.2 * along + 3 * scale { continue }
        if across + 0.05 * along < bestScore { bestScore = across + 0.05 * along; best = g }
    }
    return best
}

/// Row of the strongest horizontal brightness edge in the middle of the frame.
/// A first guess at the horizon; the user confirms or drags it in the app.
func estimateHorizon(bg: [UInt8], w: Int, h: Int) -> Double {
    var rows = [Double](repeating: 0, count: h)
    for y in 0..<h {
        var s = 0
        var x = 0
        while x < w { s += Int(bg[y * w + x]); x += 4 }
        rows[y] = Double(s) / Double(w / 4)
    }
    var bestY = h / 2, bestG = 0.0
    let k = max(2, h / 300)
    for y in (h * 3 / 10)..<(h * 3 / 4) {
        var up = 0.0, dn = 0.0
        for j in 1...k { up += rows[y - j]; dn += rows[y + j] }
        let g = abs(up - dn)
        if g > bestG { bestG = g; bestY = y }
    }
    return Double(bestY)
}

/// Measures the ball where it sits in the still pre-impact frame: centre and
/// radius from the pixels above half-contrast against the surrounding turf.
/// Half-maximum is where a blurred disc's edge really is, so the radius does
/// not depend on the detection threshold.
func measureBall(bg: [UInt8], w: Int, h: Int, near: Cand) -> (x: Double, y: Double, r: Double)? {
    let reach = Int((Double(max(near.area, 9)) / .pi).squareRoot() * 2.5) + 4
    let cx = Int(near.x), cy = Int(near.y)
    let x0 = max(0, cx - reach), x1 = min(w - 1, cx + reach), y0 = max(0, cy - reach), y1 = min(h - 1, cy + reach)
    var border: [Int] = []
    for x in x0...x1 { border.append(Int(bg[y0 * w + x])); border.append(Int(bg[y1 * w + x])) }
    for y in y0...y1 { border.append(Int(bg[y * w + x0])); border.append(Int(bg[y * w + x1])) }
    border.sort()
    let floor = border[border.count / 2]
    var peak = 0
    for y in y0...y1 { for x in x0...x1 { peak = max(peak, abs(Int(bg[y * w + x]) - floor)) } }
    guard peak > 20 else { return nil }
    var n = 0, sx = 0.0, sy = 0.0
    var minX = Int.max, maxX = Int.min
    for y in y0...y1 { for x in x0...x1 where abs(Int(bg[y * w + x]) - floor) * 2 >= peak { n += 1; sx += Double(x); sy += Double(y); minX = min(minX, x); maxX = max(maxX, x) } }
    guard n >= 4 else { return nil }
    // In sunlight the shaded underside falls below half-contrast, so the lit width is
    // the better measure of size; take whichever says the ball is bigger.
    return (sx / Double(n), sy / Double(n), max((Double(n) / .pi).squareRoot(), Double(maxX - minX + 1) / 2))
}

/// Per-pixel detection threshold learned from the second before impact: wherever
/// the scene was already changing (the golfer, leaves in the wind, shimmer on
/// textured turf from tiny camera movements) the bar is raised to just above that
/// change. Quiet areas such as sky keep the low base threshold.
func buildThresholdMap(history: [[UInt8]], bg: [UInt8], w: Int, h: Int, base: Int) -> [UInt8] {
    var noise = [UInt8](repeating: 0, count: w * h)
    for f in history {
        f.withUnsafeBufferPointer { l in bg.withUnsafeBufferPointer { b in
            for p in 0..<(w * h) {
                let d = abs(Int(l[p]) - Int(b[p]))
                if d > Int(noise[p]) { noise[p] = UInt8(min(255, d)) }
            }
        } }
    }
    // Spread by two pixels so a slight shake does not slip past an edge.
    var tmp = noise
    for y in 0..<h { for x in 0..<w {
        var m = noise[y * w + x]
        for dx in -2...2 { let xx = x + dx; if xx >= 0 && xx < w { m = max(m, noise[y * w + xx]) } }
        tmp[y * w + x] = m
    } }
    var out = [UInt8](repeating: UInt8(base), count: w * h)
    for y in 0..<h { for x in 0..<w {
        var m = tmp[y * w + x]
        for dy in -2...2 { let yy = y + dy; if yy >= 0 && yy < h { m = max(m, tmp[yy * w + x]) } }
        out[y * w + x] = UInt8(min(255, max(base, Int(Double(m) * 1.3) + 4)))
    } }
    return out
}

/// Ball-like objects sitting still in the pre-impact frame: small, bright, roundish
/// blobs that stand out from their surroundings.
func findRestingBalls(bg: [UInt8], w: Int, h: Int, scale: Double) -> [Cand] {
    var integral = [Int](repeating: 0, count: (w + 1) * (h + 1))
    for y in 0..<h {
        var row = 0
        for x in 0..<w {
            row += Int(bg[y * w + x])
            integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row
        }
    }
    let r = max(8, Int(14 * scale))
    var mask = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h {
        let y0 = max(0, y - r), y1 = min(h, y + r + 1)
        for x in 0..<w {
            let v = Int(bg[y * w + x])
            if v < 150 { continue }
            let x0 = max(0, x - r), x1 = min(w, x + r + 1)
            let sum = integral[y1 * (w + 1) + x1] - integral[y0 * (w + 1) + x1] - integral[y1 * (w + 1) + x0] + integral[y0 * (w + 1) + x0]
            if v - sum / ((y1 - y0) * (x1 - x0)) >= 45 { mask[y * w + x] = 1 }
        }
    }
    let minArea = max(8, Int(12 * scale * scale)), maxArea = Int(1100 * scale * scale)
    var out: [Cand] = []
    var stack: [Int32] = []
    for y0 in 1..<(h - 1) {
        for x0 in 1..<(w - 1) where mask[y0 * w + x0] == 1 {
            mask[y0 * w + x0] = 2
            stack.removeAll(keepingCapacity: true)
            stack.append(Int32(y0 * w + x0))
            var area = 0, sx = 0, sy = 0, minX = x0, maxX = x0, minY = y0, maxY = y0
            while let p32 = stack.popLast() {
                let p = Int(p32), py = p / w, px = p - py * w
                area += 1; sx += px; sy += py
                minX = min(minX, px); maxX = max(maxX, px); minY = min(minY, py); maxY = max(maxY, py)
                for dy in -1...1 { for dx in -1...1 {
                    let nx = px + dx, ny = py + dy
                    if nx < 0 || ny < 0 || nx >= w || ny >= h { continue }
                    let q = ny * w + nx
                    if mask[q] == 1 { mask[q] = 2; stack.append(Int32(q)) }
                } }
            }
            let bw = maxX - minX + 1, bh = maxY - minY + 1
            if area < minArea || area > maxArea { continue }
            // Generous on shape: a sunlit ball's shaded underside drops out of the mask.
            if bw * 10 > bh * 26 || bh * 10 > bw * 26 { continue }
            if area * 100 < bw * bh * 45 { continue }
            out.append(Cand(x: Double(sx) / Double(area), y: Double(sy) / Double(area), area: area, peak: Int(bg[(sy / area) * w + sx / area]), core: area))
        }
    }
    return out
}

/// Keeps the resting balls that are gone after impact: in every later frame the
/// spot differs clearly from the pre-impact frame, and those later frames agree
/// with each other (bare turf sits still; a golfer or a branch does not).
func vanished(_ balls: [Cand], bg: [UInt8], later: [[UInt8]], w: Int, h: Int) -> [Cand] {
    guard later.count >= 2 else { return [] }
    return balls.filter { b in
        let x = min(w - 2, max(1, Int(b.x.rounded()))), y = min(h - 2, max(1, Int(b.y.rounded())))
        func mean(_ img: [UInt8]) -> Int {
            var d = 0
            for dy in -1...1 { for dx in -1...1 { d += Int(img[(y + dy) * w + x + dx]) } }
            return d / 9
        }
        let before = mean(bg)
        let after = later.map(mean)
        return after.allSatisfy { abs($0 - before) >= 40 } && (after.max()! - after.min()!) <= 25
    }
}
