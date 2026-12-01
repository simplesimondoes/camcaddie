import AVFoundation
import Foundation

struct Analysis: Codable {
    var width: Int
    var height: Int
    var fps: Double
    var impact: Impact
    var tracked: [TrackPoint]
    var trackedSeconds: Double
    var ballRadiusAtAddress: Double?
    var horizonY: Double
    var horizonSource: String
    var flight: Flight
}

func usage() -> Never {
    print("""
    camtrace synth <out.mov> [--truth truth.json] [--speed m/s] [--launch deg] [--azimuth deg] [--lift k] [--curve k] [--seed n]
    camtrace trace <clip> [--out traced.mp4] [--json analysis.json] [--poster frame.png]
                          [--impact seconds] [--horizon 0..1] [--landing x,y] [--fov deg] [--distance m]
                          [--truth truth.json] [--vision] [--debug]
    """)
    exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else { usage() }
let command = args.removeFirst()
let target = URL(fileURLWithPath: args.removeFirst())
func opt(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func flag(_ name: String) -> Bool { args.contains(name) }

func trace() async throws {
    // 1. Impact.
    var impact: Impact
    if let s = opt("--impact"), let v = Double(s) {
        impact = Impact(time: v, strength: 0, source: "manual")
    } else if let found = try await detectImpact(url: target) {
        impact = found
    } else {
        throw Err("no audio track to find the strike in; pass --impact <seconds>")
    }
    print(String(format: "impact: %.3fs (%@, onset x%.0f)", impact.time, impact.source, impact.strength))

    // 2. Track.
    let src = try await VideoReader.open(target)
    let W = src.width, H = src.height, fps = src.fps
    let scale = Double(min(W, H)) / 1080
    var ring: [(t: Double, luma: [UInt8])] = []
    var bg: [UInt8] = []
    var thr = 12
    var frames: [(t: Double, cands: [Cand])] = []
    let startAt = impact.time - 1.5 / fps
    while let fr = src.nextFrame() {
        if fr.time > impact.time + 3.5 { break }
        let luma = lumaPlane(fr.buffer)
        if fr.time < startAt {
            ring.append((fr.time, luma))
            if ring.count > Int(0.45 * fps) + 2 { ring.removeFirst() }
            continue
        }
        if bg.isEmpty {
            guard ring.count >= 3 else { throw Err("impact is too close to the start of the clip") }
            // Background from around the top of the backswing: the club is well away
            // from the ball there, so the ball's own ghost stays a clean, separate blob.
            var use = ring.filter { $0.t >= impact.time - 0.40 && $0.t <= impact.time - 0.25 }.map { $0.luma }
            if use.count < 2 { use = ring.prefix(max(2, ring.count - 2)).map { $0.luma } }
            var acc = [UInt16](repeating: 0, count: W * H)
            for f in use { for i in 0..<(W * H) { acc[i] += UInt16(f[i]) } }
            bg = acc.map { UInt8($0 / UInt16(use.count)) }
            let sigma = noiseSigma(ring[0].luma, ring[1].luma)
            thr = max(9, Int((5 * sigma).rounded()))
            print(String(format: "video: %dx%d @ %.0f fps, noise sigma %.1f, threshold %d", W, H, fps, sigma, thr))
        }
        frames.append((fr.time, findCandidates(luma: luma, bg: bg, w: W, h: H, thr: thr, maxArea: Int(1500 * scale * scale))))
    }
    src.reader.cancelReading()
    let linked = linkBall(frames: frames, height: H, scale: scale, fps: fps)
    let chain = linked.chain
    guard !chain.isEmpty else { throw Err("no ball track found after impact") }

    // 3. Fit. The image-space curve trims outliers; the physics fit does the real work.
    guard let img = fitImage(chain, impact: impact.time, fps: fps) else {
        throw Err("could not fit a flight to \(chain.count) points")
    }
    let inliers = img.inliers
    let lastTau = (inliers.last?.t ?? impact.time) - impact.time
    var horizon = estimateHorizon(bg: bg, w: W, h: H)
    var horizonSource = "auto"
    if let s = opt("--horizon"), let v = Double(s) { horizon = v * Double(H); horizonSource = "manual" }

    let fovDeg = opt("--fov").flatMap(Double.init) ?? 40
    let focal = Double(W) / 2 / tan(fovDeg * .pi / 360)
    let address = addressBlob(ghosts: linked.ghosts, chain: chain, scale: scale)
    let measured = address.flatMap { measureBall(bg: bg, w: W, h: H, near: $0) }
    var r0 = measured?.r ?? address.map { (Double($0.core) / .pi).squareRoot() }
    if let d = opt("--distance").flatMap(Double.init) { r0 = focal * ballRadius / d }
    let start = measured.map { (x: $0.x, y: $0.y) } ?? address.map { (x: $0.x, y: $0.y) } ?? img.fit.pos(0)

    var truthForLanding: Truth?
    if let s = opt("--truth") { truthForLanding = try JSONDecoder().decode(Truth.self, from: Data(contentsOf: URL(fileURLWithPath: s))) }
    var landingPx: (x: Double, y: Double)?
    if let s = opt("--landing") {
        if s == "truth", let p = truthForLanding?.points.last { landingPx = (p.x, p.y) }
        else {
            let parts = s.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2 { landingPx = (parts[0] * Double(W), parts[1] * Double(H)) }
        }
    }

    var flight: Flight
    if let r0, r0 > 0.5 {
        let cam = Camera(f: focal, w: Double(W), h: Double(H), horizonY: horizon, ballX: start.x, ballY: start.y, ballRadiusPx: r0)
        guard let ph = fitPhysics(inliers, impact: impact.time, fps: fps, camera: cam, landingPx: landingPx) else {
            throw Err("physics fit failed")
        }
        let px = ph.path.map { cam.project($0) }
        let end = ph.path.last!
        flight = Flight(model: "physics", t0: impact.time + ph.shot.delay, landing: Double(ph.path.count - 1) / 240,
                        landingSource: landingPx == nil ? "level-ground" : "confirmed", rms: ph.rms, dt: 1.0 / 240,
                        xs: px.map { $0.x }, ys: px.map { $0.y }, speed: ph.shot.speed, launchDeg: ph.shot.launch,
                        azimuthDeg: ph.shot.azimuth, carry: (end.x * end.x + end.z * end.z).squareRoot(),
                        apex: ph.path.map { $0.y }.max(), cameraDistance: focal * ballRadius / r0)
        print(String(format: "camera: %.1f m behind the ball, %.2f m high, pitch %+.1f deg (ball radius at address %.1f px, horizon row %.0f %@)",
                     -cam.pos.z, cam.pos.y, cam.pitch * 180 / .pi, r0, horizon, horizonSource))
        print(String(format: "shot: %.0f m/s (%.0f mph), launch %.1f deg, %+.1f deg direction, lift %.4f, curve %+.4f",
                     ph.shot.speed, ph.shot.speed * 2.23694, ph.shot.launch, ph.shot.azimuth, ph.shot.lift, ph.shot.side))
        print(String(format: "result: carry %.0f m, apex %.0f m, %.2fs in the air (landing: %@)",
                     flight.carry!, flight.apex!, flight.landing, flight.landingSource))
    } else {
        var xs: [Double] = [], ys: [Double] = []
        var u = 0.0
        while u <= lastTau { let p = img.fit.pos(u + impact.time - img.fit.t0); xs.append(p.x); ys.append(p.y); u += 1.0 / 240 }
        flight = Flight(model: "image", t0: impact.time, landing: lastTau, landingSource: "end-of-track", rms: img.fit.rms,
                        dt: 1.0 / 240, xs: xs, ys: ys)
        print("address ball not found: tracer covers only the tracked part. Pass --distance <metres behind ball>.")
    }
    print(String(format: "track: %d points (%d kept), ball followed for %.2fs, fit rms %.2f px", chain.count, inliers.count, lastTau, flight.rms))
    let land = flight.pos(flight.landing)

    // 4. Score against ground truth, if we have it.
    if let s = opt("--truth") {
        let truth = try JSONDecoder().decode(Truth.self, from: Data(contentsOf: URL(fileURLWithPath: s)))
        func err(_ p: TrackPoint) -> Double {
            let q = flight.pos(min(max(0, p.t - flight.t0), flight.landing))
            return ((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)).squareRoot()
        }
        let seen = truth.points.filter { $0.t - truth.impact <= lastTau }
        let unseen = truth.points.filter { $0.t - truth.impact > lastTau }
        func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        let all = truth.points.map(err)
        let apexT = truth.points.min { $0.y < $1.y }!
        var apexF = flight.pos(0), u = 0.0
        while u < flight.landing { let p = flight.pos(u); if p.y < apexF.y { apexF = p }; u += 1.0 / 240 }
        let tl = truth.points.last!
        print("--- against ground truth ---")
        print(String(format: "impact time error: %+.0f ms", (impact.time - truth.impact) * 1000))
        print(String(format: "while ball was tracked: mean %.1f px, max %.1f px", mean(seen.map(err)), seen.map(err).max() ?? 0))
        print(String(format: "extrapolated part:      mean %.1f px, max %.1f px", mean(unseen.map(err)), unseen.map(err).max() ?? 0))
        print(String(format: "whole flight:           mean %.1f px, max %.1f px (%.1f%% of frame height)", mean(all), all.max() ?? 0, (all.max() ?? 0) / Double(H) * 100))
        print(String(format: "apex: %.1f px off; landing: %.1f px off, %+.2fs", ((apexF.x - apexT.x) * (apexF.x - apexT.x) + (apexF.y - apexT.y) * (apexF.y - apexT.y)).squareRoot(),
                     ((land.x - tl.x) * (land.x - tl.x) + (land.y - tl.y) * (land.y - tl.y)).squareRoot(), flight.landing - truth.landing))
    }

    if flag("--vision") {
        let trajs = try await visionTrajectories(url: target, from: impact.time - 0.5, to: impact.time + 3.5)
        print("--- Apple Vision trajectory detector ---")
        print("found \(trajs.count) trajectories in the 4s around impact")
        for t in trajs {
            let d = t.points.map { p -> Double in
                var best = Double.infinity, u = 0.0
                while u <= flight.landing { let q = flight.pos(u); best = min(best, ((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)).squareRoot()); u += 1.0 / 240 }
                return best
            }
            print(String(format: "  %.2f-%.2fs, %d points, confidence %.2f, mean distance from our curve %.1f px",
                         t.start, t.end, t.points.count, t.confidence, d.reduce(0, +) / Double(max(1, d.count))))
        }
    }

    let analysis = Analysis(width: W, height: H, fps: fps, impact: impact, tracked: inliers, trackedSeconds: lastTau,
                            ballRadiusAtAddress: r0, horizonY: horizon, horizonSource: horizonSource, flight: flight)
    if let s = opt("--json") {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(analysis).write(to: URL(fileURLWithPath: s))
    }
    if let s = opt("--out") {
        try await render(input: target, output: URL(fileURLWithPath: s), flight: flight,
                         debugPoints: flag("--debug") ? inliers : [], poster: opt("--poster").map { URL(fileURLWithPath: $0) })
        print("wrote \(s)")
    }
}

do {
    switch command {
    case "synth":
        var o = SynthOptions()
        if let v = opt("--speed").flatMap(Double.init) { o.speed = v }
        if let v = opt("--launch").flatMap(Double.init) { o.launchDeg = v }
        if let v = opt("--azimuth").flatMap(Double.init) { o.azimuthDeg = v }
        if let v = opt("--lift").flatMap(Double.init) { o.lift = v }
        if let v = opt("--curve").flatMap(Double.init) { o.curve = v }
        if let v = opt("--seed").flatMap(UInt64.init) { o.seed = v }
        try await synth(out: target, truthURL: opt("--truth").map { URL(fileURLWithPath: $0) }, opt: o)
    case "trace":
        try await trace()
    default:
        usage()
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
