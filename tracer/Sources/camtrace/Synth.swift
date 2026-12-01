import AVFoundation
import CoreVideo

struct Truth: Codable {
    var impact: Double
    var landing: Double  // seconds after impact
    var horizonY: Double
    var points: [TrackPoint]
}

struct SynthOptions {
    var speed = 62.0        // m/s ball speed
    var launchDeg = 13.0
    var azimuthDeg = 1.5
    var lift = 0.0033
    var curve = -0.0006     // sideways acceleration per v², negative = draws left
    var cameraBack = 4.0    // metres behind the ball
    var cameraHeight = 1.3
    var noise = 1           // 0 none, 1 phone-like
    var seed: UInt64 = 7
}

/// Writes a test clip with a known answer: a fixed portrait camera behind the
/// ball, a swinging golfer as a distractor, sensor noise, a strike sound, and a
/// ball flown with drag and lift (so it does NOT obey the tracer's own model).
func synth(out: URL, truthURL: URL?, opt: SynthOptions) async throws {
    let W = 1080, H = 1920, fps = 60
    let impact = 2.0
    let f = 1483.0, cx = Double(W) / 2, cy = Double(H) * 0.5

    // Fly the ball.
    var pos = (x: 0.0, y: 0.02135, z: 0.0)
    let la = opt.launchDeg * .pi / 180, az = opt.azimuthDeg * .pi / 180
    var vel = (x: opt.speed * cos(la) * sin(az), y: opt.speed * sin(la), z: opt.speed * cos(la) * cos(az))
    let dt = 1.0 / 600
    var path: [(Double, Double, Double)] = [(pos.x, pos.y, pos.z)]
    while pos.y > 0 && path.count < 600 * 15 {
        let v = (vel.x * vel.x + vel.y * vel.y + vel.z * vel.z).squareRoot()
        // Deliberately not the tracer's own model: drag varies with speed and the
        // lift fades as spin decays, so the fit has to cope with a mismatch.
        let tauNow = Double(path.count - 1) * dt
        let drag = (0.0043 + 0.02 / max(v, 5)) * v
        let lift = opt.lift * exp(-tauNow / 7) * v * v
        // Lift acts perpendicular to the velocity, in the vertical plane.
        let horiz = (vel.x * vel.x + vel.z * vel.z).squareRoot()
        let ax = -drag * vel.x + opt.curve * v * v - lift * (vel.y / v) * (vel.x / max(horiz, 1e-6))
        let ay = -drag * vel.y - 9.81 + lift * (horiz / v)
        let az2 = -drag * vel.z - lift * (vel.y / v) * (vel.z / max(horiz, 1e-6))
        vel = (vel.x + ax * dt, vel.y + ay * dt, vel.z + az2 * dt)
        pos = (pos.x + vel.x * dt, pos.y + vel.y * dt, pos.z + vel.z * dt)
        path.append((pos.x, pos.y, pos.z))
    }
    let flightTime = Double(path.count - 1) * dt
    let duration = impact + flightTime + 1.0
    let frames = Int(duration * Double(fps))
    func project(_ p: (Double, Double, Double)) -> (x: Double, y: Double, r: Double) {
        let z = p.2 + opt.cameraBack
        return (cx + f * p.0 / z, cy - f * (p.1 - opt.cameraHeight) / z, f * 0.02135 / z)
    }
    func ballAt(_ t: Double) -> (x: Double, y: Double, r: Double) {
        let tau = min(max(0, t - impact), flightTime)
        return project(path[min(path.count - 1, Int((tau / dt).rounded()))])
    }

    // Static scene.
    var base = [UInt8](repeating: 255, count: W * H * 4)
    let treeTop = Int(cy) - 60
    for y in 0..<H {
        for x in 0..<W {
            let p = (y * W + x) * 4
            let hsh = UInt32(truncatingIfNeeded: (x &* 73856093) ^ (y &* 19349663))
            let tex = Int(hsh >> 13 & 15) - 8
            let tree = treeTop + Int(14 * sin(Double(x) * 0.021) + 9 * sin(Double(x) * 0.067))
            var b = 0, g = 0, r = 0
            if y < tree {
                let k = Double(y) / Double(treeTop)
                b = 235; g = Int(185 + 30 * k); r = Int(135 + 60 * k)
            } else if y < Int(cy) {
                b = 40 + tex; g = 72 + tex * 2; r = 46 + tex
            } else {
                let stripe = ((y - Int(cy)) / 90) % 2 == 0 ? 0 : 10
                b = 62 + tex; g = 138 + stripe + tex * 2; r = 74 + tex
            }
            base[p] = UInt8(max(0, min(255, b))); base[p + 1] = UInt8(max(0, min(255, g))); base[p + 2] = UInt8(max(0, min(255, r)))
        }
    }

    try? FileManager.default.removeItem(at: out)
    let writer = try AVAssetWriter(outputURL: out, fileType: .mov)
    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
    ])
    let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000,
    ])
    vIn.expectsMediaDataInRealTime = true; aIn.expectsMediaDataInRealTime = true
    writer.add(vIn); writer.add(aIn)
    guard writer.startWriting() else { throw writer.error ?? Err("writer failed") }
    writer.startSession(atSourceTime: .zero)

    // Audio: hiss, a low "voice" burst as a decoy, and the strike (delayed by the speed of sound).
    var rng = opt.seed &* 6364136223846793005 &+ 1442695040888963407
    func rnd() -> Double { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Double(rng >> 40) / Double(1 << 24) * 2 - 1 }
    let rate = 44100
    let total = Int(duration * Double(rate))
    var pcm = [Int16](repeating: 0, count: total)
    let strike = impact + opt.cameraBack / 343
    for i in 0..<total {
        let t = Double(i) / Double(rate)
        var s = 0.008 * rnd()
        if t > 0.5 && t < 0.9 { s += 0.2 * sin(2 * .pi * 190 * t) * sin(.pi * (t - 0.5) / 0.4) }
        if t >= strike && t < strike + 0.06 { s += 0.75 * exp(-(t - strike) / 0.006) * rnd() }
        pcm[i] = Int16(max(-1, min(1, s)) * 32767)
    }
    var asbd = AudioStreamBasicDescription(mSampleRate: Float64(rate), mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 2,
        mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
    var afmt: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
        magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &afmt)
    func audioBuffer(from: Int, count: Int) -> CMSampleBuffer? {
        var bb: CMBlockBuffer?
        let bytes = count * 2
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bb)
        guard let block = bb else { return nil }
        CMBlockBufferAssureBlockMemory(block)
        pcm.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress! + from * 2, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        }
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: afmt!, sampleCount: count, presentationTimeStamp: CMTime(value: Int64(from), timescale: Int32(rate)),
            packetDescriptions: nil, sampleBufferOut: &sb)
        return sb
    }

    // Golfer geometry.
    let address = project((0, 0.02135, 0))
    let hands = (x: Double(W) * 0.33, y: address.y - 330)
    let clubLen = ((address.x - hands.x) * (address.x - hands.x) + (address.y - hands.y) * (address.y - hands.y)).squareRoot()
    let clubRest = atan2(address.y - hands.y, address.x - hands.x)
    func clubAngle(_ t: Double) -> Double {
        func ease(_ u: Double) -> Double { let c = max(0, min(1, u)); return c * c * (3 - 2 * c) }
        if t < 1.0 { return clubRest }
        if t < 1.7 { return clubRest + 3.8 * ease((t - 1.0) / 0.7) }
        if t < impact { return clubRest + 3.8 * (1 - ease((t - 1.7) / 0.3)) }
        return clubRest - 3.5 * ease((t - impact) / 0.35)
    }

    var truth = Truth(impact: impact, landing: flightTime, horizonY: cy, points: [])
    var audioPos = 0
    for i in 0..<frames {
        let t = Double(i) / Double(fps)
        // Feed audio while waiting for the video input: the writer interleaves the two,
        // so blocking on one while the other starves would deadlock.
        while true {
            let want = min(total, Int((t + 0.5) * Double(rate)))
            if aIn.isReadyForMoreMediaData && want > audioPos {
                let n = min(4096, want - audioPos)
                if let sb = audioBuffer(from: audioPos, count: n) { aIn.append(sb) }
                audioPos += n
                continue
            }
            if vIn.isReadyForMoreMediaData { break }
            usleep(1000)
        }
        guard let pool = adaptor.pixelBufferPool else { throw Err("no pixel buffer pool") }
        var pbOut: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut)
        guard let pb = pbOut else { throw Err("no pixel buffer") }
        CVPixelBufferLockBaseAddress(pb, [])
        let stride = CVPixelBufferGetBytesPerRow(pb)
        let dst = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)

        base.withUnsafeBufferPointer { src in
            for y in 0..<H {
                let row = dst + y * stride
                let s = src.baseAddress! + y * W * 4
                for x in 0..<W {
                    var n = 0
                    if opt.noise > 0 {
                        rng = rng &* 6364136223846793005 &+ 1442695040888963407
                        n = Int(rng >> 33 & 7) + Int(rng >> 40 & 7) - 7
                    }
                    let p = x * 4
                    row[p] = UInt8(max(0, min(255, Int(s[p]) + n)))
                    row[p + 1] = UInt8(max(0, min(255, Int(s[p + 1]) + n)))
                    row[p + 2] = UInt8(max(0, min(255, Int(s[p + 2]) + n)))
                    row[p + 3] = 255
                }
            }
        }
        func blend(_ x: Int, _ y: Int, _ wgt: Double, _ c: (Double, Double, Double)) {
            guard x >= 0, x < W, y >= 0, y < H, wgt > 0.003 else { return }
            let p = dst + y * stride + x * 4
            p[0] = UInt8(Double(p[0]) + (c.0 - Double(p[0])) * wgt)
            p[1] = UInt8(Double(p[1]) + (c.1 - Double(p[1])) * wgt)
            p[2] = UInt8(Double(p[2]) + (c.2 - Double(p[2])) * wgt)
        }
        func disc(_ px: Double, _ py: Double, _ rx: Double, _ ry: Double, _ c: (Double, Double, Double)) {
            for y in Int(py - ry - 1)...Int(py + ry + 1) {
                for x in Int(px - rx - 1)...Int(px + rx + 1) {
                    let d = (((Double(x) - px) / rx) * ((Double(x) - px) / rx) + ((Double(y) - py) / ry) * ((Double(y) - py) / ry)).squareRoot()
                    blend(x, y, max(0, min(1, (1 - d) * min(rx, ry))), c)
                }
            }
        }
        // Golfer body, then the club as a row of discs.
        disc(Double(W) * 0.30, address.y - 330, 110, 330, (38, 34, 30))
        let ang = clubAngle(t)
        for k in 0...60 {
            let u = Double(k) / 60 * clubLen
            disc(hands.x + cos(ang) * u, hands.y + sin(ang) * u, 5, 5, (70, 70, 74))
        }
        // Ball: a blurred white spot whose contrast falls away once it is under a pixel wide.
        let ball = ballAt(t)
        let s2 = 0.64 + ball.r * ball.r / 2
        let amp = (ball.r * ball.r / 2) / s2
        let reach = Int(3 * s2.squareRoot()) + 1
        for y in (Int(ball.y) - reach)...(Int(ball.y) + reach) {
            for x in (Int(ball.x) - reach)...(Int(ball.x) + reach) {
                let d2 = (Double(x) - ball.x) * (Double(x) - ball.x) + (Double(y) - ball.y) * (Double(y) - ball.y)
                // A proper soft-edged disc while it is big enough to have an edge;
                // a blurred point once it is not.
                let wgt = ball.r >= 1.5 ? min(1, max(0, (ball.r - d2.squareRoot()) / 1.4 + 0.5)) : amp * exp(-d2 / (2 * s2))
                blend(x, y, wgt, (250, 250, 250))
            }
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        adaptor.append(pb, withPresentationTime: CMTime(value: Int64(i), timescale: Int32(fps)))
        if t >= impact && t <= impact + flightTime { truth.points.append(TrackPoint(t: t, x: ball.x, y: ball.y)) }

    }
    while audioPos < total {
        if aIn.isReadyForMoreMediaData {
            let n = min(4096, total - audioPos)
            if let sb = audioBuffer(from: audioPos, count: n) { aIn.append(sb) }
            audioPos += n
        } else { usleep(1000) }
    }
    vIn.markAsFinished(); aIn.markAsFinished()
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Err("synth write failed") }
    if let truthURL { try JSONEncoder().encode(truth).write(to: truthURL) }
    print(String(format: "synth: %d frames, impact %.2fs, flight %.2fs, carry %.0f m, apex %.0f m",
                 frames, impact, flightTime, path.last!.2, path.map { $0.1 }.max()!))
}
