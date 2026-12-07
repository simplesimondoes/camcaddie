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

struct Tracking {
    var srcWidth: Int, srcHeight: Int, fps: Double, factor: Int, W: Int, H: Int, scale: Double
    var bg: [UInt8]
    var chain: [TrackPoint]
    var ghosts: [Cand]
    var origin: Cand?
    var log: [String]
}

/// Tracks the ball for one candidate impact time. Quiet: what it would print is
/// returned in `log`, so several candidates can be tried and only the winner shown.
func trackBall(impact: Impact) async throws -> Tracking {
    var log: [String] = []
    func print(_ s: String) { log.append(s) }
    // 2. Track. Analysis runs at about 1080p whatever the source resolution.
    let src = try await VideoReader.open(target, from: impact.time - 1.3, length: 5.2)
    let fps = src.fps
    let factor = max(1, Int((Double(min(src.width, src.height)) / 1080).rounded()))
    let W = src.width / factor, H = src.height / factor
    let scale = Double(min(W, H)) / 1080
    var ring: [(t: Double, luma: [UInt8])] = []
    var bg: [UInt8] = []
    var thrMap: [UInt8] = []
    var frames: [(t: Double, cands: [Cand])] = []
    var later: [[UInt8]] = []
    var laterAt = [0.4, 0.6, 0.9]
    let startAt = impact.time - 1.5 / fps
    while let fr = src.nextFrame() {
        if fr.time > impact.time + 3.5 { break }
        let luma = lumaPlane(fr.buffer, factor: factor)
        if fr.time < startAt {
            ring.append((fr.time, luma))
            if ring.count > Int(1.0 * fps) + 2 { ring.removeFirst() }
            continue
        }
        if bg.isEmpty {
            guard ring.count >= 3 else { throw Err("impact is too close to the start of the clip") }
            // Background from around the top of the backswing: the club is well away
            // from the ball there.
            var use = ring.filter { $0.t >= impact.time - 0.40 && $0.t <= impact.time - 0.25 }.map { $0.luma }
            if use.count < 2 { use = ring.prefix(max(2, ring.count - 2)).map { $0.luma } }
            var acc = [UInt16](repeating: 0, count: W * H)
            for f in use { for i in 0..<(W * H) { acc[i] += UInt16(f[i]) } }
            bg = acc.map { UInt8($0 / UInt16(use.count)) }
            let sigma = noiseSigma(ring[0].luma, ring[1].luma)
            let base = max(9, Int((5 * sigma).rounded()))
            thrMap = buildThresholdMap(history: ring.map { $0.luma }, bg: bg, w: W, h: H, base: base)
            let raised = thrMap.reduce(0) { $0 + ($1 > UInt8(base) ? 1 : 0) }
            print(String(format: "video: %dx%d @ %.0f fps (analysed at %dx%d), base threshold %d, raised over %.0f%% of the frame",
                         src.width, src.height, fps, W, H, base, Double(raised) / Double(W * H) * 100))
        }
        if let next = laterAt.first, fr.time >= impact.time + next { later.append(luma); laterAt.removeFirst() }
        frames.append((fr.time, findCandidates(luma: luma, bg: bg, w: W, h: H, thrMap: thrMap, maxArea: Int(1500 * scale * scale))))
    }
    src.reader.cancelReading()
    let resting = vanished(findRestingBalls(bg: bg, w: W, h: H, scale: scale), bg: bg, later: later, w: W, h: H)
    print("resting balls that vanished at impact: \(resting.count)" + (resting.count <= 60 ? " " + resting.map { String(format: "(%.0f,%.0f r%.1f)", $0.x, $0.y, (Double($0.area) / .pi).squareRoot()) }.joined(separator: " ") : ""))
    if flag("--dump") {
        for f in frames.prefix(14) {
            let big = f.cands.filter { Double($0.area) >= 12 * scale * scale }.sorted { $0.y > $1.y }
            print(String(format: "  %.3f: %d cands, ball-sized: ", f.t, f.cands.count) + big.prefix(40).map { String(format: "(%.0f,%.0f a%d p%d)", $0.x, $0.y, $0.area, $0.peak) }.joined(separator: " "))
        }
    }
    let linked = linkBall(frames: frames, width: W, height: H, scale: scale, fps: fps, impact: impact.time, origins: resting)
    let chain = linked.chain

    return Tracking(srcWidth: src.width, srcHeight: src.height, fps: fps, factor: factor, W: W, H: H, scale: scale,
                    bg: bg, chain: chain, ghosts: linked.ghosts, origin: linked.origin, log: log)
}

func trace() async throws {
    // 1. Impact. Audio proposes moments; the video decides which one launched a ball.
    var candidates: [Impact]
    if let s = opt("--impact"), let v = Double(s) {
        candidates = [Impact(time: v, strength: 0, source: "manual")]
    } else {
        candidates = try await impactCandidates(url: target)
        if candidates.isEmpty { throw Err("no audio track to find the strike in; pass --impact <seconds>") }
    }
    var picked: (Impact, Tracking)?
    var fallback: (Impact, Tracking)?
    for c in candidates {
        guard let t = try? await trackBall(impact: c) else { continue }
        let good = t.chain.count >= 8
        print(String(format: "candidate %.3fs (onset x%.0f): %d points%@", c.time, c.strength, t.chain.count, t.origin != nil ? ", from a resting ball" : ""))
        // A track that starts from a ball seen lying still beats one that does not
        // (a neighbour's shot on the range, a bird), whichever sound was louder.
        if good && t.origin != nil { picked = (c, t); break }
        if good { if fallback == nil { fallback = (c, t) }; continue }
        if t.chain.count > (picked?.1.chain.count ?? 0) { picked = (c, t) }
    }
    if let f = fallback, !((picked?.1.chain.count ?? 0) >= 8 && picked?.1.origin != nil) { picked = f }
    guard let (impact, tr) = picked, !tr.chain.isEmpty else { throw Err("no ball track found after any candidate impact") }
    print(String(format: "impact: %.3fs (%@)", impact.time, impact.source))
    tr.log.forEach { print($0) }
    let W = tr.W, H = tr.H, fps = tr.fps, factor = tr.factor, scale = tr.scale, bg = tr.bg
    var chain = tr.chain
    let firstPassEnd = tr.chain.last?.t ?? impact.time
    _ = scale
    // 2b. Keep following the ball at full resolution once the 1080p pass loses it.
    if !flag("--no-follow"), chain.count >= 8 {
        let k = Double(factor)
        let seed = chain.map { TrackPoint(t: $0.t, x: ($0.x + 0.5) * k - 0.5, y: ($0.y + 0.5) * k - 0.5) }
        let more = try await followBall(url: target, seed: seed, impact: impact.time, ballDiameter: 2 * k, until: impact.time + 9, debug: flag("--dump"))
        print(String(format: "follow: first pass lost the ball at %.2fs, full-resolution pass added %d points up to %.2fs",
                     (chain.last?.t ?? impact.time) - impact.time, more.count, (more.last?.t ?? chain.last!.t) - impact.time))
        chain += more.map { TrackPoint(t: $0.t, x: ($0.x + 0.5) / k - 0.5, y: ($0.y + 0.5) / k - 0.5) }
    }
    let src = (width: tr.srcWidth, height: tr.srcHeight)
    let linked = (ghosts: tr.ghosts, origin: tr.origin)

    // 3. Fit. The image-space curve trims outliers; the physics fit does the real work.
    // The curve is fitted to the launch only (it cannot describe a whole flight); points
    // from the follow pass have already been checked against the flight as it went.
    let headCount = min(chain.count, 24)
    guard let img = fitImage(Array(chain.prefix(headCount)), impact: impact.time, fps: fps) else {
        throw Err("could not fit a flight to \(chain.count) points")
    }
    let inliers = img.inliers + chain.dropFirst(headCount)
    let lastTau = (inliers.last?.t ?? impact.time) - impact.time
    var horizon = estimateHorizon(bg: bg, w: W, h: H)
    var horizonSource = "auto"
    if let s = opt("--horizon"), let v = Double(s) { horizon = v * Double(H); horizonSource = "manual" }

    // Focal length is not known for an imported clip, so try the common lenses and keep
    // the one the ball's flight agrees with: phone main camera, phone wide, action camera.
    let focals: [Double] = opt("--fov").flatMap(Double.init).map { [Double(W) / 2 / tan($0 * .pi / 360)] }
        ?? [1.373, 0.95, 0.62].map { $0 * Double(min(W, H)) }
    var focal = focals[0]
    let address = linked.origin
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
    var physics: (fit: PhysicsFit, cam: Camera)?
    if let r0m = r0, r0m > 0.5 {
        // Fit the whole track; if no lens makes sense of it, fall back to the first-pass
        // points alone (the faint far end of a follow can pull the model off).
        let sets = inliers.count > inliers.filter({ $0.t <= firstPassEnd }).count ? [inliers, inliers.filter { $0.t <= firstPassEnd }] : [inliers]
        for (si, set) in sets.enumerated() where si == 0 || physics == nil { for f in focals {
            let r = opt("--distance").flatMap(Double.init).map { f * ballRadius / $0 } ?? r0m
            let cam = Camera(f: f, w: Double(W), h: Double(H), horizonY: horizon, ballX: start.x, ballY: start.y, ballRadiusPx: r)
            guard let ph = fitPhysics(set, impact: impact.time, fps: fps, camera: cam, landingPx: landingPx) else { continue }
            if flag("--dump") { print(String(format: "physics with lens %.2f: %.0f m/s, launch %.1f, az %+.1f, rms %.2f px, %@", f / Double(min(W, H)), ph.shot.speed, ph.shot.launch, ph.shot.azimuth, ph.rms, ph.trusted ? "trusted" : "not trusted")) }
            if ph.trusted && ph.rms < (physics?.fit.rms ?? .infinity) { physics = (ph, cam); focal = f }
        } }
    }
    if let (ph, cam) = physics, let r0 {
        let px = ph.path.map { cam.project($0) }
        let end = ph.path.last!
        flight = Flight(model: "physics", t0: impact.time + ph.shot.delay, landing: Double(ph.path.count - 1) / 240,
                        landingSource: landingPx == nil ? "level-ground" : "confirmed", rms: ph.rms, dt: 1.0 / 240,
                        xs: px.map { $0.x }, ys: px.map { $0.y }, speed: ph.shot.speed, launchDeg: ph.shot.launch,
                        azimuthDeg: ph.shot.azimuth, carry: (end.x * end.x + end.z * end.z).squareRoot(),
                        apex: ph.path.map { $0.y }.max(), cameraDistance: focal * ballRadius / r0)
        // Where the ball was actually seen, the line goes through the sightings; the
        // physics model supplies the launch before the first one and the rest of the
        // flight after the last, eased in so there is no step where they meet.
        let sm = smoothPath(inliers, impact: flight.t0, early: img.fit, head: img.inliers.count, fps: fps, dt: 1.0 / 240)
        let i0 = max(0, Int(((inliers.first?.t ?? flight.t0) - flight.t0) * 240))
        let n = min(sm.xs.count, flight.xs.count)
        if n > i0 + 2 {
            let ox = sm.xs[n - 1] - flight.xs[n - 1], oy = sm.ys[n - 1] - flight.ys[n - 1]
            for i in i0..<n {
                let w = min(1, Double(i - i0) / 12)
                flight.xs[i] += (sm.xs[i] - flight.xs[i]) * w; flight.ys[i] += (sm.ys[i] - flight.ys[i]) * w
            }
            for i in n..<flight.xs.count {
                let w = exp(-Double(i - n) / 240 / 0.6)
                flight.xs[i] += ox * w; flight.ys[i] += oy * w
            }
        }
        print(String(format: "camera: %.1f m from the ball, %.2f m high, pitch %+.1f deg, lens %.2f (ball radius at address %.1f px, horizon row %.0f %@)",
                     (cam.pos.x * cam.pos.x + cam.pos.z * cam.pos.z).squareRoot(), cam.pos.y, cam.pitch * 180 / .pi, focal / Double(min(W, H)), r0, horizon, horizonSource))
        print(String(format: "shot: %.0f m/s (%.0f mph), launch %.1f deg, %+.1f deg direction, lift %.4f, curve %+.4f",
                     ph.shot.speed, ph.shot.speed * 2.23694, ph.shot.launch, ph.shot.azimuth, ph.shot.lift, ph.shot.side))
        print(String(format: "result: carry %.0f m, apex %.0f m, %.2fs in the air (landing: %@)",
                     flight.carry!, flight.apex!, flight.landing, flight.landingSource))
    } else {
        let path = smoothPath(inliers, impact: impact.time, early: img.fit, head: img.inliers.count, fps: fps, dt: 1.0 / 240)
        flight = Flight(model: "image", t0: impact.time, landing: lastTau, landingSource: "end-of-track", rms: 0,
                        dt: 1.0 / 240, xs: path.xs, ys: path.ys)
        var sse = 0.0
        for p in inliers { let q = flight.pos(p.t - impact.time); sse += (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y) }
        flight.rms = (sse / Double(inliers.count)).squareRoot()
        print(r0 == nil ? "partial: ball at address not found, tracer covers only the tracked part" : "partial: flight fit not trustworthy with any lens assumption, tracer covers only the tracked part")
    }
    print(String(format: "track: %d points (%d kept), ball followed for %.2fs, fit rms %.2f px", chain.count, inliers.count, lastTau, flight.rms))
    // Back to source pixels for output.
    let k = Double(factor)
    flight.xs = flight.xs.map { $0 * k }; flight.ys = flight.ys.map { $0 * k }; flight.rms *= k
    let tracked = inliers.map { TrackPoint(t: $0.t, x: $0.x * k, y: $0.y * k) }
    horizon *= k
    r0 = r0.map { $0 * k }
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
        print(String(format: "whole flight:           mean %.1f px, max %.1f px (%.1f%% of frame height)", mean(all), all.max() ?? 0, (all.max() ?? 0) / Double(src.height) * 100))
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

    let analysis = Analysis(width: src.width, height: src.height, fps: fps, impact: impact, tracked: tracked, trackedSeconds: lastTau,
                            ballRadiusAtAddress: r0, horizonY: horizon, horizonSource: horizonSource, flight: flight)
    if let s = opt("--json") {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(analysis).write(to: URL(fileURLWithPath: s))
    }
    if let s = opt("--out") {
        try await render(input: target, output: URL(fileURLWithPath: s), flight: flight,
                         debugPoints: flag("--debug") ? tracked : [], poster: opt("--poster").map { URL(fileURLWithPath: $0) })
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
    case "onsets":
        if let i = try await detectImpact(url: target) { print(String(format: "picked %.3fs", i.time)) }
    case "still":
        // camtrace still <clip> --at seconds --out frame.jpg [--json analysis.json] [--crop x,y,w,h]
        var pts: [TrackPoint] = []
        var fl: Flight?
        if let j = opt("--json") {
            let a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: j)))
            pts = a.tracked; fl = a.flight
        }
        var crop: CGRect?
        if let c = opt("--crop")?.split(separator: ",").compactMap({ Double($0) }), c.count == 4 { crop = CGRect(x: c[0], y: c[1], width: c[2], height: c[3]) }
        try await still(input: target, time: opt("--at").flatMap(Double.init) ?? 0, output: URL(fileURLWithPath: opt("--out") ?? "still.jpg"),
                        points: pts, flight: fl, crop: crop)
    default:
        usage()
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
