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
    camtrace trace <clip> [--out traced.mp4] [--json analysis.json] [--poster frame.png] [--overlay overlay.json]
    camtrace render <clip> --json analysis.json [--out traced.mp4] [--overlay overlay.json] [--from s] [--length s]
    camtrace film <film.json> [--out film.mp4]
                          [--impact seconds] [--near seconds] [--horizon 0..1] [--landing x,y] [--fov deg] [--distance m]
                          [--truth truth.json] [--vision] [--debug]
    """)
    exit(2)
}

// The engine grew up as a command-line tool, and its options are still looked up by
// name. These hold the current run's clip and options; one run at a time.
var args: [String] = []
var target = URL(fileURLWithPath: "/")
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
        // A trace the app gave up on (a putt, skipped) stops here rather than running on.
        if Task.isCancelled { break }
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
    // A strike marked in the clip's last moments leaves no frames to follow a ball through.
    guard !bg.isEmpty, frames.count >= 3 else { throw Err("impact is too close to the end of the clip") }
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

/// Make and model of the camera, from the clip's metadata ("Apple iPhone 14 Pro", "DJI OsmoAction4").
func deviceName(_ url: URL) async -> String {
    let asset = AVURLAsset(url: url)
    var parts: [String] = []
    for fmt in (try? await asset.load(.availableMetadataFormats)) ?? [] {
        for item in (try? await asset.loadMetadata(for: fmt)) ?? [] {
            let k = item.identifier?.rawValue ?? ""
            guard k.hasSuffix("quicktime.make") || k.hasSuffix("quicktime.model") || k.hasSuffix("too") else { continue }
            if let v = try? await item.load(.stringValue) { parts.append(v) }
        }
    }
    return parts.joined(separator: " ")
}

@discardableResult
func trace() async throws -> Analysis {
    // 1. Impact. Audio proposes moments; the video decides which one launched a ball.
    var candidates: [Impact]
    if let s = opt("--impact"), let v = Double(s) {
        candidates = [Impact(time: v, strength: 0, source: "manual")]
    } else if let s = opt("--near"), let v = Double(s) {
        // A strike marked by hand is good to a few frames. A sound close to the mark pins
        // it down exactly; without one, the mark and its neighbours are tried. Late is
        // tried before early: a mark a little after the strike still finds the ball, one
        // well before it does not. A mark made by dragging along a long clip can be a second or
        // more out, so sounds a little further away are tried last, nearest first.
        let sounds = (try? await impactCandidates(url: target, limit: 12)) ?? []
        let heard = sounds.filter { abs($0.time - v) <= 0.35 }
        let further = sounds.filter { abs($0.time - v) > 0.35 && abs($0.time - v) <= 1.5 }.sorted { abs($0.time - v) < abs($1.time - v) }
        candidates = Array(heard.prefix(2)) + [0, 0.05, 0.10, -0.05].map { Impact(time: max(0, v + $0), strength: 0, source: "manual") } + Array(further.prefix(2))
    } else {
        candidates = try await impactCandidates(url: target)
        if candidates.isEmpty { throw Err("no audio track to find the strike in; pass --impact <seconds>") }
    }
    var picked: (Impact, Tracking)?
    var fallback: (Impact, Tracking)?
    for c in candidates {
        try Task.checkCancellation()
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
    try Task.checkCancellation()
    guard let (impact, tr) = picked, !tr.chain.isEmpty else { throw Err("no ball track found after any candidate impact") }
    // A strike marked by hand has no sound to vouch for it, so a few stray points are not
    // enough: better to say nothing was found than to draw a line on a practice swing.
    if opt("--near") != nil, tr.chain.count < 8 { throw Err("no ball track found near the marked strike") }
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
        try Task.checkCancellation()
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
    // Almost any moment in a clip has something that moves like a ball for a third of a
    // second: a club head, a shadow, a bird. A real ball goes on being found. With a sound
    // to vouch for the strike a short track is still worth drawing; with only a hand mark
    // it is more likely one of those, and no line is better than a line on nothing.
    if opt("--near") != nil, lastTau < 0.6 { throw Err("no ball track found near the marked strike") }
    var horizon = estimateHorizon(bg: bg, w: W, h: H)
    var horizonSource = "auto"
    if let s = opt("--horizon"), let v = Double(s) { horizon = v * Double(H); horizonSource = "manual" }

    // Focal length is not known for an imported clip, so try the common lenses and keep
    // the one the ball's flight agrees with: phone main camera, phone wide, action camera.
    // What filmed it narrows the lens down a great deal: the flight alone cannot tell a
    // long lens and a hard low shot from a wide lens and a soft high one.
    let device = await deviceName(target)
    var lensSigma = 0.25
    var presets = [1.373, 0.95, 0.62]
    if device.contains("iPhone") { presets = [1.373]; lensSigma = 0.06 }
    else if device.contains("DJI") { presets = [0.62, 0.48]; lensSigma = 0.15 }
    print("filmed on: \(device.isEmpty ? "unknown device" : device)")
    var focals: [Double] = opt("--fov").flatMap(Double.init).map { [Double(W) / 2 / tan($0 * .pi / 360)] }
        ?? presets.map { $0 * Double(min(W, H)) }
    // A clip recorded in the app comes with its lens (focal length in source pixels) and
    // the phone's tilt from its motion sensor, so neither has to be guessed.
    // How far the solved tilt may stray from what the horizon in the picture suggests.
    // A second or two of flight cannot tell a camera tilted down from a low shot, so the
    // horizon has to carry real weight, or the line comes down in mid-air.
    var pitchSigma = 0.07
    if let f = opt("--focal-px").flatMap(Double.init) { focals = [f / Double(factor)]; lensSigma = 0.02 }
    if let deg = opt("--pitch").flatMap(Double.init) {
        horizon = Double(H) / 2 + focals[0] * tan(deg * .pi / 180)
        horizonSource = "device"
        pitchSigma = 0.02
    }
    var focal = focals[0]
    let address = linked.origin
    let measured = address.flatMap { measureBall(bg: bg, w: W, h: H, near: $0) }
    var r0 = measured?.r ?? address.map { (Double($0.core) / .pi).squareRoot() }
    if let d = opt("--distance").flatMap(Double.init) { r0 = focal * ballRadius / d }
    // Where the ball was struck from. Best is the ball seen lying there; next, a first
    // sighting right at the strike that the launch curve could not reach (it is the
    // ball leaving the tee, in line with the flight); last, the launch curve run back.
    var strike: (x: Double, y: Double)?
    if let c0 = chain.first, inliers.count >= 3, c0.t < inliers[0].t, c0.t - impact.time <= 1.5 / fps {
        let a = inliers[0], b = inliers[2]
        let ux = a.x - c0.x, uy = a.y - c0.y, vx = b.x - a.x, vy = b.y - a.y
        let cosine = (ux * vx + uy * vy) / max(1e-9, (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot())
        if cosine > 0.9 { strike = (c0.x, c0.y) }
    }
    let seenStart = measured.map { (x: $0.x, y: $0.y) } ?? address.map { (x: $0.x, y: $0.y) } ?? strike
    let start = seenStart ?? img.fit.pos(0)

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
    // No camera from the ball at address (not seen, or it gave a flight that makes no
    // sense): with a second or more of flight, solve for the tilt and distance as well,
    // held near what the device and the horizon suggest. This gives a line that
    // continues the flight believably; its distances are rougher than a known camera's.
    var solved = false
    if physics == nil, lastTau >= 1.0, !flag("--fixed-camera") {
        var best: PhysicsFit?
        for f in focals {
            let cam0 = Camera(f: f, w: Double(W), h: Double(H), pitch: atan((horizon - Double(H) / 2) / f), ballX: start.x, ballY: start.y,
                              range: r0.map { f * ballRadius / max(0.5, $0) } ?? 5)
            guard let ph = fitPhysics(inliers, impact: impact.time, fps: fps, camera: cam0, landingPx: landingPx,
                                      solveCamera: true, rangeKnown: r0 != nil, lensSigma: opt("--fov") != nil ? 0.03 : lensSigma, pitchSigma: pitchSigma, ball: start) else { continue }
            if flag("--dump") { print(String(format: "solved camera from lens %.2f: lens %.2f, pitch %+.1f, range %.1f m, height %.2f m; %.0f m/s, launch %.1f, az %+.1f, rms %.2f px, %@", f / Double(min(W, H)), ph.camera.f / Double(min(W, H)), ph.camera.pitch * 180 / .pi, rangeOf(ph.camera), ph.camera.pos.y, ph.shot.speed, ph.shot.launch, ph.shot.azimuth, ph.rms, ph.trusted ? "trusted" : "not trusted")) }
            if ph.trusted && ph.rms < (best?.rms ?? .infinity) { best = ph }
        }
        if let b = best { physics = (b, b.camera); focal = b.camera.f; solved = true }
    }
    if let (ph, cam) = physics {
        let px = ph.path.map { cam.project($0) }
        let end = ph.path.last!
        flight = Flight(model: "physics", t0: impact.time + ph.shot.delay, landing: Double(ph.path.count - 1) / 240,
                        landingSource: landingPx == nil ? "level-ground" : "confirmed", rms: ph.rms, dt: 1.0 / 240,
                        xs: px.map { $0.x }, ys: px.map { $0.y }, speed: ph.shot.speed, launchDeg: ph.shot.launch,
                        azimuthDeg: ph.shot.azimuth, carry: (end.x * end.x + end.z * end.z).squareRoot(),
                        apex: ph.path.map { $0.y }.max(), cameraDistance: rangeOf(cam))
        // Where the ball was actually seen, the line goes through the sightings; the
        // physics model supplies the launch before the first one and the rest of the
        // flight after the last, eased in so there is no step where they meet.
        let sm = smoothPath(inliers, impact: flight.t0, early: img.fit, head: img.inliers.count, fps: fps, dt: 1.0 / 240)
        let i0 = max(0, Int(((inliers.first?.t ?? flight.t0) - flight.t0) * 240))
        let n = min(sm.xs.count, flight.xs.count)
        if n > i0 + 2 {
            // How far the sightings sit from the model where they end, and how fast that gap
            // was changing. Both are carried on and eased away, so the line leaves the last
            // sighting in the direction the ball was seen going: no step and no corner.
            let ox = sm.xs[n - 1] - flight.xs[n - 1], oy = sm.ys[n - 1] - flight.ys[n - 1]
            let back = min(36, n - 1 - i0)
            var gx = (ox - (sm.xs[n - 1 - back] - flight.xs[n - 1 - back])) / (Double(back) / 240)
            var gy = (oy - (sm.ys[n - 1 - back] - flight.ys[n - 1 - back])) / (Double(back) / 240)
            let fastest = 0.08 * Double(min(W, H)), g = (gx * gx + gy * gy).squareRoot()
            if g > fastest { gx *= fastest / g; gy *= fastest / g }
            for i in i0..<n {
                let w = min(1, Double(i - i0) / 12)
                flight.xs[i] += (sm.xs[i] - flight.xs[i]) * w; flight.ys[i] += (sm.ys[i] - flight.ys[i]) * w
            }
            let ease = 0.6
            for i in n..<flight.xs.count {
                let u = Double(i - n + 1) / 240, w = exp(-u / ease)
                flight.xs[i] += (ox + (gx + ox / ease) * u) * w; flight.ys[i] += (oy + (gy + oy / ease) * u) * w
            }
        }
        print(String(format: "camera: %.1f m from the ball, %.2f m high, pitch %+.1f deg, lens %.2f (ball radius at address %.1f px, horizon row %.0f %@)",
                     (cam.pos.x * cam.pos.x + cam.pos.z * cam.pos.z).squareRoot(), cam.pos.y, cam.pitch * 180 / .pi, focal / Double(min(W, H)), r0 ?? 0, horizon, solved ? "solved from the flight" : horizonSource))
        print(String(format: "shot: %.0f m/s (%.0f mph), launch %.1f deg, %+.1f deg direction, lift %.4f, curve %+.4f",
                     ph.shot.speed, ph.shot.speed * 2.23694, ph.shot.launch, ph.shot.azimuth, ph.shot.lift, ph.shot.side))
        print(String(format: "result: carry %.0f m, apex %.0f m, %.2fs in the air (landing: %@)",
                     flight.carry!, flight.apex!, flight.landing, flight.landingSource))
    } else {
        let path = smoothPath(inliers, impact: impact.time, early: img.fit, head: img.inliers.count, fps: fps, dt: 1.0 / 240)
        flight = Flight(model: "image", t0: impact.time, landing: lastTau, landingSource: "end-of-track", rms: 0,
                        dt: 1.0 / 240, xs: path.xs, ys: path.ys)
        // Up to the first sighting, a straight run from where the ball was struck.
        if let o = seenStart, let a = inliers.first, a.t > impact.time {
            let span = a.t - impact.time
            for i in 0..<flight.xs.count where Double(i) / 240 <= span {
                let w = Double(i) / 240 / span; flight.xs[i] = o.x + (a.x - o.x) * w; flight.ys[i] = o.y + (a.y - o.y) * w
            }
        }
        var sse = 0.0
        for p in inliers { let q = flight.pos(p.t - impact.time); sse += (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y) }
        flight.rms = (sse / Double(inliers.count)).squareRoot()
        print("partial: no believable flight model for this track, tracer covers only the tracked part" + (seenStart == nil ? " (strike point not seen)" : ""))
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
                         debugPoints: flag("--debug") ? tracked : [], poster: opt("--poster").map { URL(fileURLWithPath: $0) },
                         overlay: try overlayOption())
        print("wrote \(s)")
    }
    return analysis
}

/// The `camtrace` command line: `camtrace <command> <clip> [options]`.
/// `--overlay file.json`: the hole bar, score and shot card to draw over the clip.
func overlayOption() throws -> ShotOverlay? {
    guard let path = opt("--overlay") else { return nil }
    return try JSONDecoder().decode(ShotOverlay.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

public func camtraceMain(_ arguments: [String]) async -> Int32 {
    args = arguments
    guard args.count >= 2 else { usage() }
    let command = args.removeFirst()
    target = URL(fileURLWithPath: args.removeFirst())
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
        case "render":
            // camtrace render <clip> --json analysis.json --out traced.mp4 [--overlay overlay.json] [--from s] [--length s] [--poster frame.png]
            guard let j = opt("--json") else { usage() }
            let a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: j)))
            try await render(input: target, output: URL(fileURLWithPath: opt("--out") ?? "traced.mp4"), flight: a.flight, debugPoints: [],
                             poster: opt("--poster").map { URL(fileURLWithPath: $0) },
                             from: opt("--from").flatMap(Double.init), length: opt("--length").flatMap(Double.init), overlay: try overlayOption())
        case "film":
            // camtrace film <film.json> --out film.mp4
            // film.json: {"shots": [{"clip": path, "analysis": path, "from": s, "length": s, "overlay": {...}, "colour": 0...3}], "endCard": {...}}
            // A shot with no "analysis" goes in without a line (a putt, a chip); "noLine": true leaves the line off a traced one.
            struct Spec: Decodable {
                struct Shot: Decodable { var clip: String; var analysis: String?; var noLine: Bool?; var zoom: Bool?; var from: Double?; var length: Double?; var overlay: ShotOverlay?; var colour: Int? }
                var shots: [Shot]
                var endCard: FilmEndCard?
            }
            let spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: target))
            var shots: [FilmShot] = []
            for s in spec.shots {
                var t: TraceAnalysis
                if let path = s.analysis {
                    let a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                    t = traceAnalysis(a, input: URL(fileURLWithPath: s.clip), cameraKnown: false)
                } else {
                    t = try await untracedClip(input: URL(fileURLWithPath: s.clip))
                }
                t.lineHidden = s.noLine
                t.landingZoom = s.zoom
                let whole = shotRange(t)
                let start = s.from ?? whole.lowerBound
                shots.append(FilmShot(analysis: t, range: start...(s.length.map { start + $0 } ?? whole.upperBound), overlay: s.overlay, colour: s.colour ?? 0))
            }
            try await exportFilm(shots, endCard: spec.endCard, to: URL(fileURLWithPath: opt("--out") ?? "film.mp4"))
        case "join":
            // camtrace join <first.mp4> --with second.mp4,third.mp4 [--scorecard card.json] --out round.mp4
            let rest = (opt("--with") ?? "").split(separator: ",").map { URL(fileURLWithPath: String($0)) }
            let card = try opt("--scorecard").map { try JSONDecoder().decode(RoundCard.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) }
            try await joinFilms([target] + rest, scorecard: card, to: URL(fileURLWithPath: opt("--out") ?? "round.mp4"))
        case "scorecard":
            // camtrace scorecard <card.json> --size 1080x1920 [--standings] [--background photo.jpg] --out card.png
            var card = try JSONDecoder().decode(RoundCard.self, from: Data(contentsOf: target))
            if let background = opt("--background") { card.background = background }
            let size = (opt("--size") ?? "1920x1080").split(separator: "x").compactMap { Int($0) }
            guard size.count == 2, let image = roundCardImage(card, width: size[0], height: size[1], standings: flag("--standings")) else { usage() }
            let out = URL(fileURLWithPath: opt("--out") ?? "card.png")
            guard let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil) else { usage() }
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        case "trim":
            // camtrace trim <clip> --json analysis.json --from s --to s --out cut.mov --json-out cut.json
            guard let j = opt("--json") else { usage() }
            var a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: j)))
            let t = traceAnalysis(a, input: target, cameraKnown: false)
            let whole = shotRange(t)
            let from = opt("--from").flatMap(Double.init) ?? whole.lowerBound, to = opt("--to").flatMap(Double.init) ?? whole.upperBound
            let moved = try await trimClip(t, keeping: from...to, to: URL(fileURLWithPath: opt("--out") ?? "cut.mov")).shift
            a.impact.time -= moved; a.flight.t0 -= moved
            a.tracked = a.tracked.map { TrackPoint(t: $0.t - moved, x: $0.x, y: $0.y) }
            if let o = opt("--json-out") { try JSONEncoder().encode(a).write(to: URL(fileURLWithPath: o)) }
            print(String(format: "kept %.2f s to %.2f s; times moved by %.3f s", from, to, moved))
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
        return 1
    }
    return 0
}

/// What the app knows about the camera when it recorded the clip itself.
public struct KnownCamera: Sendable {
    /// Focal length in pixels of the recorded frame.
    public var focalPixels: Double
    /// Tilt of the lens above the horizon, in degrees (negative looks down).
    public var pitchDegrees: Double
    public init(focalPixels: Double, pitchDegrees: Double) {
        self.focalPixels = focalPixels; self.pitchDegrees = pitchDegrees
    }
}

/// A shot in a clip: where the line goes over time, plus what the app shows about it.
/// A clip can also go in with no trace at all (a putt, a chip): see `untracedClip`.
public struct TraceAnalysis: Codable, Sendable {
    /// The clip. It can be changed when the clip is moved, as long as the picture is the same.
    public var input: URL
    /// Size of the clip as it plays, upright, in pixels. Line points are in these pixels.
    public let width: Int
    public let height: Int
    /// When in the clip the ball was struck, in seconds. Zero for a clip with no trace.
    public let impactSeconds: Double
    public let trackedSeconds: Double
    /// True when the line covers the whole flight, false when it stops where the ball was last seen.
    public let fullFlight: Bool
    public let carryMetres: Double?
    public let apexMetres: Double?
    /// True when lens and tilt came from the recording rather than being estimated.
    public let cameraKnown: Bool
    /// Clip times at which the line starts and stops growing. For a clip with no trace
    /// these are the start and the end of the clip.
    public let lineStart: Double
    public let lineEnd: Double
    /// Missing for a clip that went in without a trace.
    let flight: Flight?
    /// Set to leave the line off a traced shot. The trace is kept, so the line can be put back.
    public var lineHidden: Bool?
    /// Set to show the landing spot enlarged in a circle as the ball comes down.
    public var landingZoom: Bool?

    /// False for a clip the ball was never followed in: a putt, a chip, or a shot that could not be traced.
    public var traced: Bool { flight != nil }
    /// Whether a line is drawn over this shot.
    public var hasLine: Bool { drawn != nil }
    /// True when the line was drawn by hand rather than followed in the clip.
    public var drawnByHand: Bool { flight?.model == "drawn" }
    /// The flight to draw, if a line is drawn at all.
    var drawn: Flight? { lineHidden == true ? nil : flight }

    /// The same shot in a copy of the clip that starts `seconds` later than this one did and runs for `length`.
    func moved(to clip: URL, earlierBy seconds: Double, length: Double) -> TraceAnalysis {
        guard var flight else {
            return TraceAnalysis(input: clip, width: width, height: height, impactSeconds: 0, trackedSeconds: 0, fullFlight: false,
                                 carryMetres: nil, apexMetres: nil, cameraKnown: false, lineStart: 0, lineEnd: length, flight: nil)
        }
        flight.t0 -= seconds
        var copy = TraceAnalysis(input: clip, width: width, height: height, impactSeconds: impactSeconds - seconds,
                             trackedSeconds: trackedSeconds, fullFlight: fullFlight, carryMetres: carryMetres, apexMetres: apexMetres,
                             cameraKnown: cameraKnown, lineStart: lineStart - seconds, lineEnd: lineEnd - seconds, flight: flight,
                             lineHidden: lineHidden)
        copy.landingZoom = landingZoom
        return copy
    }

    /// The line as it stands at clip time `time`: empty before the strike, the whole flight after landing.
    /// Always empty for a shot with no line.
    public func line(at time: Double) -> [CGPoint] {
        guard let flight = drawn else { return [] }
        let tau = min(time - flight.t0, flight.landing)
        guard tau > 0 else { return [] }
        var pts: [CGPoint] = []
        var u = 0.0
        while u < tau { let p = flight.pos(u); pts.append(CGPoint(x: p.x, y: p.y)); u += 1.0 / 120 }
        let p = flight.pos(tau); pts.append(CGPoint(x: p.x, y: p.y))
        return pts
    }
}

/// Finds the shot in `input` and works out the tracer line. Nothing is written.
/// With `near`, the strike is looked for around that clip time (marked by hand) instead of by its sound alone.
public func analyzeClip(input: URL, camera: KnownCamera? = nil, near: Double? = nil) async throws -> TraceAnalysis {
    target = input
    args = camera.map { ["--focal-px", String($0.focalPixels), "--pitch", String($0.pitchDegrees)] } ?? []
    if let near { args += ["--near", String(near)] }
    return traceAnalysis(try await trace(), input: input, cameraKnown: camera != nil)
}

/// The clip time of the sharpest sound in `input`, a first guess at the strike. Nil for a silent clip.
public func strikeGuess(input: URL) async -> Double? {
    (try? await impactCandidates(url: input, limit: 1))?.first?.time
}

func traceAnalysis(_ a: Analysis, input: URL, cameraKnown: Bool) -> TraceAnalysis {
    TraceAnalysis(input: input, width: a.width, height: a.height, impactSeconds: a.impact.time,
                  trackedSeconds: a.trackedSeconds, fullFlight: a.flight.model == "physics",
                  carryMetres: a.flight.carry, apexMetres: a.flight.apex, cameraKnown: cameraKnown,
                  lineStart: a.flight.t0, lineEnd: a.flight.t0 + a.flight.landing, flight: a.flight)
}

/// Writes the clip with the tracer burned in, original sound kept. A shot with no line gets the overlay alone.
/// With `range`, only that part of the clip (start and end, in clip seconds) is written.
/// With `overlay`, the hole bar, score and shot card are drawn over it.
/// `colour` picks the line colour from `tracerColours`.
public func exportClip(_ analysis: TraceAnalysis, to output: URL, range: ClosedRange<Double>? = nil, overlay: ShotOverlay? = nil, colour: Int = 0) async throws {
    try await render(input: analysis.input, output: output, flight: analysis.drawn, debugPoints: [], poster: nil,
                     from: range?.lowerBound, length: range.map { $0.upperBound - $0.lowerBound }, overlay: overlay, colour: colour,
                     zoomLanding: analysis.landingZoom == true)
}
