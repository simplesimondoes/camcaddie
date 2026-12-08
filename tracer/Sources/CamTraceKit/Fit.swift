import Foundation

/// The flight as the renderer and the app consume it: the ball's on-screen
/// position sampled every `dt` seconds from impact (τ = 0) to landing.
struct Flight: Codable, Sendable {
    var model: String            // "physics" or "image"
    var t0: Double               // video time of τ = 0
    var landing: Double          // τ at which the ball comes down
    var landingSource: String    // "level-ground", "confirmed", "end-of-track"
    var rms: Double              // fit residual over tracked points, pixels
    var dt: Double
    var xs: [Double]
    var ys: [Double]
    var speed: Double?           // m/s
    var launchDeg: Double?
    var azimuthDeg: Double?
    var carry: Double?           // metres
    var apex: Double?            // metres
    var cameraDistance: Double?  // metres from lens to ball at address

    func pos(_ tau: Double) -> (x: Double, y: Double) {
        guard !xs.isEmpty else { return (0, 0) }
        let u = max(0, min(Double(xs.count - 1), tau / dt))
        let i = min(xs.count - 2, Int(u)), fr = u - Double(i)
        if xs.count == 1 { return (xs[0], ys[0]) }
        return (xs[i] + (xs[i + 1] - xs[i]) * fr, ys[i] + (ys[i + 1] - ys[i]) * fr)
    }
}

/// Camera-agnostic curve used to reject outliers and as a fallback when the
/// camera geometry cannot be recovered:
///     x(τ) = (a0 + a1·τ + a2·τ²) / (1 + c·τ),  same for y.
/// It follows the visible part of the flight well but cannot be trusted to
/// extrapolate, because it knows nothing about drag or lift.
struct ImageFit {
    var a: [Double]
    var b: [Double]
    var c: Double
    var t0: Double
    var rms: Double
    func pos(_ tau: Double) -> (x: Double, y: Double) {
        let d = 1 + c * tau
        return ((a[0] + a[1] * tau + a[2] * tau * tau) / d, (b[0] + b[1] * tau + b[2] * tau * tau) / d)
    }
}

func solveLinear(_ m: [[Double]], _ r: [Double]) -> [Double]? {
    let n = r.count
    var a = m, b = r
    for i in 0..<n {
        var p = i
        for j in (i + 1)..<n where abs(a[j][i]) > abs(a[p][i]) { p = j }
        if abs(a[p][i]) < 1e-14 { return nil }
        a.swapAt(i, p); b.swapAt(i, p)
        for j in (i + 1)..<n {
            let f = a[j][i] / a[i][i]
            for k in i..<n { a[j][k] -= f * a[i][k] }
            b[j] -= f * b[i]
        }
    }
    var x = [Double](repeating: 0, count: n)
    for i in stride(from: n - 1, through: 0, by: -1) {
        var s = b[i]
        for k in (i + 1)..<n { s -= a[i][k] * x[k] }
        x[i] = s / a[i][i]
    }
    return x
}

func fitGiven(_ pts: [TrackPoint], c: Double, t0: Double) -> ImageFit? {
    var m = [[Double]](repeating: [0, 0, 0], count: 3)
    var rx = [0.0, 0.0, 0.0], ry = [0.0, 0.0, 0.0]
    for p in pts {
        let tau = p.t - t0, d = 1 + c * tau
        if d <= 0.05 { return nil }
        let phi = [1 / d, tau / d, tau * tau / d]
        for i in 0..<3 {
            for j in 0..<3 { m[i][j] += phi[i] * phi[j] }
            rx[i] += phi[i] * p.x; ry[i] += phi[i] * p.y
        }
    }
    guard let a = solveLinear(m, rx), let b = solveLinear(m, ry) else { return nil }
    var fit = ImageFit(a: a, b: b, c: c, t0: t0, rms: 0)
    var sse = 0.0
    for p in pts { let q = fit.pos(p.t - t0); sse += (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y) }
    fit.rms = (sse / Double(pts.count)).squareRoot()
    return fit
}

private func fitImageOnce(_ pts: [TrackPoint], impact: Double, fps: Double) -> ImageFit? {
    var best: ImageFit?
    var cs: [Double] = []
    var c = 0.0
    while c <= 80 { cs.append(c); c += max(0.05, c * 0.04) }
    for dt in stride(from: -1.5, through: 1.5, by: 0.25).map({ $0 / fps }) {
        let t0 = impact + dt
        if let first = pts.first, first.t - t0 < -1e-6 { continue }
        for c in cs {
            if let r = fitGiven(pts, c: c, t0: t0), r.rms < (best?.rms ?? .infinity) { best = r }
        }
    }
    return best
}

/// Image-space fit with one round of outlier trimming.
func fitImage(_ pts: [TrackPoint], impact: Double, fps: Double) -> (fit: ImageFit, inliers: [TrackPoint])? {
    guard pts.count >= 6, let f1 = fitImageOnce(pts, impact: impact, fps: fps) else { return nil }
    let res = pts.map { p -> Double in
        let q = f1.pos(p.t - f1.t0)
        return ((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)).squareRoot()
    }
    let sorted = res.sorted()
    let limit = max(2.5, 3 * 1.4826 * sorted[sorted.count / 2])
    let keep = zip(pts, res).filter { $0.1 <= limit }.map { $0.0 }
    guard keep.count >= 6, keep.count < pts.count, let f2 = fitImageOnce(keep, impact: impact, fps: fps) else { return (f1, pts) }
    return (f2, keep)
}

/// The tracked part of the flight as a smooth line through the points themselves:
/// a local quadratic over the nearest points in time (LOESS, about 0.15 s of them), sampled every `dt`.
/// Before the first tracked point it follows `early`, the perspective curve fitted
/// to the launch. Unlike a single global curve this stays on the ball however long
/// the track is.
func smoothPath(_ pts: [TrackPoint], impact: Double, early: ImageFit, head: Int, fps: Double, dt: Double) -> (xs: [Double], ys: [Double]) {
    var xs: [Double] = [], ys: [Double] = []
    guard let first = pts.first, let last = pts.last else { return (xs, ys) }
    var lo = 0
    var tau = 0.0
    let k = max(5, Int(fps * 0.15))
    while tau <= last.t - impact + 1e-9 {
        let t = impact + tau
        // The launch curve is good over the points it was fitted to (`head` of them);
        // the local fit takes over across the second half of those.
        let e = early.pos(t - early.t0)
        let hEnd = pts[min(head, pts.count) - 1].t, hMid = pts[min(head, pts.count) / 2].t
        let wLocal = pts.count <= head ? 0 : max(0, min(1, (t - hMid) / max(1e-6, hEnd - hMid)))
        if t <= first.t || wLocal == 0 {
            xs.append(e.x); ys.append(e.y)
        } else {
            while lo + k < pts.count && abs(pts[lo + k].t - t) < abs(pts[lo].t - t) { lo += 1 }
            let use = pts[lo..<min(pts.count, lo + k)]
            let h = max(use.map { abs($0.t - t) }.max()!, 1e-3) * 1.05
            var m = [[Double]](repeating: [0, 0, 0], count: 3), rx = [0.0, 0.0, 0.0], ry = [0.0, 0.0, 0.0]
            for p in use {
                let u = p.t - t, a = abs(u) / h, w = pow(1 - a * a * a, 3)
                let phi = [1, u, u * u]
                for i in 0..<3 { for j in 0..<3 { m[i][j] += w * phi[i] * phi[j] }; rx[i] += w * phi[i] * p.x; ry[i] += w * phi[i] * p.y }
            }
            if let a = solveLinear(m, rx), let b = solveLinear(m, ry) {
                xs.append(e.x + (a[0] - e.x) * wLocal); ys.append(e.y + (b[0] - e.y) * wLocal)
            } else { xs.append(xs.last ?? first.x); ys.append(ys.last ?? first.y) }
        }
        tau += dt
    }
    return (xs, ys)
}
