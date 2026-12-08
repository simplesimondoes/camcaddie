import Foundation

/// Pinhole camera on a tripod. World axes: X right, Y up, Z along the camera's
/// forward direction on the ground; origin on the ground under the ball.
struct Camera {
    var f: Double        // focal length, pixels
    var w: Double
    var h: Double
    var pitch: Double    // radians, positive looks up
    var pos: (x: Double, y: Double, z: Double)

    /// Recover the camera from three things the app can measure: the horizon row
    /// (pitch), where the ball sits at address, and how big it looks there (range).
    init(f: Double, w: Double, h: Double, horizonY: Double, ballX: Double, ballY: Double, ballRadiusPx: Double) {
        self.init(f: f, w: w, h: h, pitch: atan((horizonY - h / 2) / f), ballX: ballX, ballY: ballY, range: f * ballRadius / ballRadiusPx)
    }

    /// The same camera from its tilt and its range to the ball (along the lens axis).
    init(f: Double, w: Double, h: Double, pitch: Double, ballX: Double, ballY: Double, range zc: Double) {
        self.f = f; self.w = w; self.h = h
        self.pitch = pitch
        let xc = (ballX - w / 2) * zc / f, yc = -(ballY - h / 2) * zc / f
        let dy = yc * cos(pitch) + zc * sin(pitch), dz = zc * cos(pitch) - yc * sin(pitch)
        pos = (-xc, ballRadius - dy, -dz)
    }

    func project(_ p: (x: Double, y: Double, z: Double)) -> (x: Double, y: Double) {
        let dx = p.x - pos.x, dy = p.y - pos.y, dz = p.z - pos.z
        let zc = max(0.05, dz * cos(pitch) + dy * sin(pitch))
        let yc = dy * cos(pitch) - dz * sin(pitch)
        return (w / 2 + f * dx / zc, h / 2 - f * yc / zc)
    }
}

let ballRadius = 0.02135

struct Shot {
    var speed: Double       // m/s
    var launch: Double      // degrees
    var azimuth: Double     // degrees, positive right
    var lift: Double        // lift acceleration per v²
    var side: Double        // sideways acceleration per v², positive right
    var delay: Double       // seconds between the detected strike and true impact
}

/// Point-mass ball flight with quadratic drag, lift and a sideways (spin) term.
/// Returns 3D samples every `dt` until the ball is back on the ground.
func simulate(_ s: Shot, dt: Double = 1.0 / 240, maxTime: Double = 14) -> [(x: Double, y: Double, z: Double)] {
    let la = s.launch * .pi / 180, az = s.azimuth * .pi / 180
    var p = (x: 0.0, y: ballRadius, z: 0.0)
    var v = (x: s.speed * cos(la) * sin(az), y: s.speed * sin(la), z: s.speed * cos(la) * cos(az))
    var out = [p]
    let sub = 4, h = dt / Double(sub)
    while out.count < Int(maxTime / dt) {
        for _ in 0..<sub {
            let sp = (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
            let hz = max(1e-6, (v.x * v.x + v.z * v.z).squareRoot())
            let drag = 0.0047 * sp
            let l = s.lift * sp * sp, sd = s.side * sp * sp
            let ax = -drag * v.x - l * (v.y / sp) * (v.x / hz) + sd * (v.z / hz)
            let ay = -drag * v.y - 9.81 + l * (hz / sp)
            let az2 = -drag * v.z - l * (v.y / sp) * (v.z / hz) - sd * (v.x / hz)
            v = (v.x + ax * h, v.y + ay * h, v.z + az2 * h)
            p = (p.x + v.x * h, p.y + v.y * h, p.z + v.z * h)
        }
        out.append(p)
        if p.y <= 0 { break }
    }
    return out
}

struct PhysicsFit {
    /// False when the answer is pinned against a limit or misses the tracked points:
    /// the camera assumptions were wrong and the extrapolation must not be drawn.
    var trusted: Bool {
        let range = (camera.pos.x * camera.pos.x + camera.pos.z * camera.pos.z).squareRoot()
        return shot.speed < 93 && shot.speed > 6 && shot.launch > 2 && shot.launch < 58 && rms < 3.5
            && camera.pos.y > 0.1 && camera.pos.y < 4 && range > 1 && range < 40 && Double(path.count) / 240 < 9
    }
    var shot: Shot
    var camera: Camera
    var path: [(x: Double, y: Double, z: Double)]
    var rms: Double
}

/// Fits launch speed, launch angle, direction, lift and curve to the tracked points
/// (Levenberg–Marquardt). Lift and curve are barely visible in the first second of
/// flight, so they carry priors from typical shots; a confirmed landing point, when
/// supplied, pins them down properly.
///
/// With `solveCamera`, the lens, the tilt and the range to the ball are fitted too,
/// starting from `camera` and held near it by priors (`rangeKnown` says the range came
/// from the ball's measured size rather than a guess). Gravity is what makes this
/// possible: a couple of seconds of flight only looks right for one scale and tilt.
func fitPhysics(_ pts: [TrackPoint], impact: Double, fps: Double, camera cam0: Camera,
                landingPx: (x: Double, y: Double)?, solveCamera: Bool = false, rangeKnown: Bool = true, lensSigma: Double = 0.25, pitchSigma: Double = 0.14,
                ball: (x: Double, y: Double) = (0, 0)) -> PhysicsFit? {
    let dt = 1.0 / 240
    let np = solveCamera ? 9 : 6
    let range0 = max(1, rangeOf(cam0))
    func cameraFor(_ p: [Double]) -> Camera {
        guard solveCamera else { return cam0 }
        return Camera(f: exp(min(log(cam0.f) + 0.7, max(log(cam0.f) - 0.7, p[6]))), w: cam0.w, h: cam0.h,
                      pitch: min(1.0, max(-1.0, p[7])), ballX: ball.x, ballY: ball.y, range: exp(min(4.0, max(0, p[8]))))
    }
    func unpack(_ p: [Double]) -> Shot {
        Shot(speed: min(95, max(5, p[0])), launch: min(60, max(1, p[1])), azimuth: min(175, max(-175, p[2])),
             lift: min(0.006, max(0, p[3])), side: min(0.003, max(-0.003, p[4])), delay: min(2 / fps, max(-2 / fps, p[5])))
    }
    var useLanding = false
    func residuals(_ p: [Double]) -> [Double] {
        let s = unpack(p)
        let camera = cameraFor(p)
        let path = simulate(s, dt: dt)
        var r: [Double] = []
        r.reserveCapacity(pts.count * 2 + 4)
        for q in pts {
            let u = max(0, min(Double(path.count - 1), (q.t - impact - s.delay) / dt))
            let i = min(path.count - 2, Int(u)), fr = u - Double(i)
            let a = path[i], b = path[i + 1]
            let m = camera.project((a.x + (b.x - a.x) * fr, a.y + (b.y - a.y) * fr, a.z + (b.z - a.z) * fr))
            r.append((m.x - q.x) / 1.5); r.append((m.y - q.y) / 1.5)
        }
        let n = Double(pts.count).squareRoot()
        if useLanding, let l = landingPx {
            let m = camera.project(path.last!)
            r.append((m.x - l.x) / 4 * n); r.append((m.y - l.y) / 4 * n)
            r.append((s.lift - 0.0028) / 0.004); r.append(s.side / 0.002)
        } else {
            r.append((s.lift - 0.0028) / 0.0008 * 0.5); r.append(s.side / 0.0005 * 0.5)
        }
        if solveCamera {
            r.append((p[6] - log(cam0.f)) / lensSigma * n * 0.3)
            r.append((p[7] - cam0.pitch) / pitchSigma * n * 0.3)
            r.append((p[8] - log(range0)) / (rangeKnown ? 0.3 : 0.8) * n * 0.3)
            // The lens is somewhere between ankle and head height.
            let hgt = camera.pos.y
            r.append((hgt < 0.25 ? (0.25 - hgt) / 0.05 : hgt > 2.5 ? (hgt - 2.5) / 0.3 : 0) * n)
        }
        return r
    }
    func cost(_ r: [Double]) -> Double { r.reduce(0) { $0 + $1 * $1 } }

    let steps = [0.05, 0.02, 0.02, 1e-5, 1e-5, 2e-4, 0.002, 0.001, 0.002]
    func descend(from start: [Double]) -> (p: [Double], c: Double) {
        var p = start
        var r = residuals(p), c = cost(r), lambda = 1e-2
        for _ in 0..<60 {
            var jac = [[Double]](repeating: [Double](repeating: 0, count: np), count: r.count)
            for k in 0..<np {
                var q = p; q[k] += steps[k]
                let rk = residuals(q)
                for i in 0..<r.count { jac[i][k] = (rk[i] - r[i]) / steps[k] }
            }
            var jtj = [[Double]](repeating: [Double](repeating: 0, count: np), count: np)
            var jtr = [Double](repeating: 0, count: np)
            for i in 0..<r.count {
                for a in 0..<np {
                    jtr[a] += jac[i][a] * r[i]
                    for b in 0..<np { jtj[a][b] += jac[i][a] * jac[i][b] }
                }
            }
            var improved = false
            for _ in 0..<8 {
                var m = jtj
                for a in 0..<np { m[a][a] *= 1 + lambda; m[a][a] += 1e-12 }
                guard let step = solveLinear(m, jtr.map { -$0 }) else { lambda *= 10; continue }
                let q = zip(p, step).map { $0 + $1 }
                let rq = residuals(q), cq = cost(rq)
                if cq < c {
                    let gain = c - cq
                    p = q; r = rq; c = cq; lambda = max(1e-7, lambda / 3); improved = gain > 1e-9 * c
                    break
                }
                lambda *= 4
            }
            if !improved { break }
        }
        return (p, c)
    }
    // Several starting points, because speed and launch angle trade off early in the fit.
    var best: (p: [Double], c: Double)?
    // Direction too: the camera may be behind the player, face-on, or anywhere between.
    for az in [0.0, 60, -60] {
        for v0 in [30.0, 60] {
            for la in [12.0, 30] {
                let r = descend(from: [v0, la, az, 0.0028, 0, 0] + (solveCamera ? [log(cam0.f), cam0.pitch, log(range0)] : []))
                if r.c < (best?.c ?? .infinity) { best = r }
            }
        }
    }
    // A confirmed landing refines the automatic answer rather than competing with it.
    if landingPx != nil, let auto = best {
        useLanding = true
        best = descend(from: auto.p)
    }
    guard let b = best else { return nil }
    let shot = unpack(b.p)
    let camera = cameraFor(b.p)
    let path = simulate(shot, dt: dt)
    var sse = 0.0
    for q in pts {
        let u = max(0, min(Double(path.count - 1), (q.t - impact - shot.delay) / dt))
        let m = camera.project(path[Int(u.rounded())])
        sse += (m.x - q.x) * (m.x - q.x) + (m.y - q.y) * (m.y - q.y)
    }
    return PhysicsFit(shot: shot, camera: camera, path: path, rms: (sse / Double(pts.count)).squareRoot())
}

/// Range from the lens to the ball along the lens axis.
func rangeOf(_ c: Camera) -> Double {
    let dy = ballRadius - c.pos.y, dz = -c.pos.z
    return dz * cos(c.pitch) + dy * sin(c.pitch)
}
