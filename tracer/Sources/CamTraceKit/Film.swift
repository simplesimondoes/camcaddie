import AVFoundation
import CoreGraphics
import CoreVideo
import ImageIO

/// One shot in a hole film: the clip, traced or not, the part of it to show, and what is written over it.
public struct FilmShot: Sendable {
    public var analysis: TraceAnalysis
    /// Start and end within the clip, in seconds.
    public var range: ClosedRange<Double>
    public var overlay: ShotOverlay?
    /// Which of `tracerColours` the line is drawn in.
    public var colour: Int

    public init(analysis: TraceAnalysis, range: ClosedRange<Double>, overlay: ShotOverlay? = nil, colour: Int = 0) {
        self.analysis = analysis; self.range = range; self.overlay = overlay; self.colour = colour
    }
}

/// The card that closes a hole film, held over the last frame.
public struct FilmEndCard: Codable, Sendable, Equatable {
    /// Small line on the lime band, such as "Hole 7 · Par 4". Empty for no band.
    public var heading = ""
    /// The result, such as "Bogey".
    public var title = ""
    /// Under the result, such as "5 shots".
    public var detail = ""
    /// The running score, such as "+3 through 7".
    public var total = ""
    public var watermark = ""
    public var seconds = 2.5
    /// A group's results, one line each. When this is set the card shows these in
    /// place of `title` and `detail`, with `total` as a small line underneath.
    public var rows: [Row] = []

    /// One player's hole on the end card.
    public struct Row: Codable, Sendable, Equatable {
        public var name: String
        /// Such as "Bogey", or "5 shots" when the par is not known.
        public var result: String
        /// The running score after the hole, such as "+3". Empty for none.
        public var total: String
        public var colour: Int

        public init(name: String, result: String, total: String = "", colour: Int = 0) {
            self.name = name; self.result = result; self.total = total; self.colour = colour
        }
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        heading = try c.decodeIfPresent(String.self, forKey: .heading) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        total = try c.decodeIfPresent(String.self, forKey: .total) ?? ""
        watermark = try c.decodeIfPresent(String.self, forKey: .watermark) ?? ""
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 2.5
        rows = try c.decodeIfPresent([Row].self, forKey: .rows) ?? []
    }
}

/// What a score on a hole is called: 4 on a par 4 is "Par", 5 is "Bogey".
public func holeResultName(strokes: Int, par: Int) -> String {
    if strokes == 1 { return "Hole in one" }
    switch strokes - par {
    case ...(-3): return "Albatross"
    case -2: return "Eagle"
    case -1: return "Birdie"
    case 0: return "Par"
    case 1: return "Bogey"
    case 2: return "Double bogey"
    case 3: return "Triple bogey"
    default: return "+\(strokes - par)"
    }
}

/// The part of the clip a shot's replay and film segment cover: from just before
/// the strike to just after the line stops growing. A clip with no trace has no
/// strike to go by, so it is the whole clip until it is trimmed.
///
/// A line that stops where the ball was last seen often stops well before the ball comes
/// down, sometimes under a second after the strike, and cutting just after it ends the clip
/// with the ball still in the air. So the cut stays open for a good while after the strike
/// unless the line covers the whole flight. Players clamp the end to the clip's length.
public func shotRange(_ analysis: TraceAnalysis) -> ClosedRange<Double> {
    guard analysis.traced else { return 0...max(0.5, analysis.lineEnd) }
    let after = analysis.fullFlight ? analysis.lineEnd + 2 : max(analysis.lineEnd + 2, analysis.impactSeconds + 6)
    return max(0, analysis.impactSeconds - 2.5)...after
}

/// A clip that goes into a hole as it is, with no line: a putt, a chip, or a shot the
/// ball could not be followed in. It still gets the overlay and its place in the film.
public func untracedClip(input: URL) async throws -> TraceAnalysis {
    let asset = AVURLAsset(url: input)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Err("no video in this clip") }
    let (size, turn) = try await track.load(.naturalSize, .preferredTransform)
    let upright = CGRect(origin: .zero, size: size).applying(turn)
    let seconds = try await asset.load(.duration).seconds
    guard seconds.isFinite, seconds > 0, upright.width >= 1, upright.height >= 1 else { throw Err("this clip cannot be read") }
    return TraceAnalysis(input: input, width: Int(upright.width.rounded()), height: Int(upright.height.rounded()), impactSeconds: 0,
                         trackedSeconds: 0, fullFlight: false, carryMetres: nil, apexMetres: nil, cameraKnown: false,
                         lineStart: 0, lineEnd: seconds, flight: nil)
}

/// Cuts the clip down to `keep` (start and end, in clip seconds) without re-encoding
/// it, and returns the analysis for the cut clip, with its times moved to match.
/// `shift` is how much earlier every time in the cut clip is than it was in the original.
public func trimClip(_ analysis: TraceAnalysis, keeping keep: ClosedRange<Double>, to output: URL) async throws -> (analysis: TraceAnalysis, shift: Double) {
    let asset = AVURLAsset(url: analysis.input)
    let duration = try await asset.load(.duration).seconds
    let start = max(0, min(keep.lowerBound, duration - 0.5))
    let end = min(duration, max(keep.upperBound, start + 0.5))
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { throw Err("the clip cannot be cut") }
    try? FileManager.default.removeItem(at: output)
    session.outputURL = output
    session.outputFileType = .mov
    session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
    await session.export()
    guard session.status == .completed else { throw session.error ?? Err("the clip could not be cut") }
    return (analysis.moved(to: output, earlierBy: start, length: end - start), start)
}

/// Strokes the tracer for flight time `tau` into a context set up in clip pixels, top left origin.
func drawTracer(_ flight: Flight, tau: Double, scale: Double, colour: Int = 0, into ctx: CGContext) {
    guard tau > 0 else { return }
    let end = min(tau, flight.landing)
    let path = CGMutablePath()
    var u = 0.0
    let p0 = flight.pos(0)
    path.move(to: CGPoint(x: p0.x, y: p0.y))
    while u < end { u = min(end, u + 1.0 / 240); let p = flight.pos(u); path.addLine(to: CGPoint(x: p.x, y: p.y)) }
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    for stroke in tracerStrokes(colour: colour) {
        ctx.addPath(path)
        ctx.setLineWidth(stroke.width * scale)
        ctx.setStrokeColor(red: stroke.red, green: stroke.green, blue: stroke.blue, alpha: stroke.alpha)
        ctx.strokePath()
    }
}

/// The landing spot three times life size in a circle, in the upper corner away from it, from a
/// second before the ball comes down. `spot` is in the frame's pixels from the top left, and the
/// frame is copied as it stands, so the line is seen arriving too.
func drawLandingZoom(_ flight: Flight, tau: Double, spot: CGPoint, width W: Int, height H: Int, into ctx: CGContext) {
    let lead = min(1.0, flight.landing * 0.5)
    let since = tau - (flight.landing - lead)
    guard since > 0, let whole = ctx.makeImage() else { return }
    let short = CGFloat(min(W, H))
    let size = (short * 0.36).rounded(), side = (size / 3).rounded()
    let from = CGRect(x: min(max(0, spot.x - side / 2), CGFloat(W) - side), y: min(max(0, spot.y - side / 2), CGFloat(H) - side),
                      width: side, height: side).integral
    guard let part = whole.cropping(to: from) else { return }
    let margin = short * 0.06
    let cx = spot.x > CGFloat(W) / 2 ? margin + size / 2 : CGFloat(W) - margin - size / 2
    let top = CGFloat(H) * 0.17
    let rect = CGRect(x: cx - size / 2, y: CGFloat(H) - top - size, width: size, height: size)
    ctx.saveGState()
    ctx.setAlpha(CGFloat(min(1, since / 0.3)))
    ctx.saveGState()
    ctx.addEllipse(in: rect); ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(part, in: rect)
    ctx.restoreGState()
    ctx.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.45)
    ctx.setLineWidth(short * 0.012)
    ctx.strokeEllipse(in: rect)
    ctx.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.setLineWidth(short * 0.006)
    ctx.strokeEllipse(in: rect)
    ctx.restoreGState()
}

private func waitUntilReady(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
    while !input.isReadyForMoreMediaData {
        if writer.status == .failed || writer.status == .cancelled { throw writer.error ?? Err("film writer stopped") }
        try await Task.sleep(nanoseconds: 1_500_000)
    }
}

/// Joins the shots into one video, each with its tracer and overlay, the sound of
/// each kept, and the end card held over the last frame. The film takes the size
/// of the first shot; a shot of another shape is fitted inside it.
/// `stills` is a folder to leave one picture of each shot in, `shot-1.jpg` and on: the
/// frame just after the ball lands, with its line but none of the cards, for use behind
/// the scorecard at the end of a round.
public func exportFilm(_ shots: [FilmShot], endCard: FilmEndCard? = nil, to output: URL, stills: URL? = nil,
                       progress: (@Sendable (Double) -> Void)? = nil) async throws {
    guard let first = shots.first else { throw Err("a film needs at least one shot") }
    let (W, H) = fittedSize(width: first.analysis.width, height: first.analysis.height, shortSide: exportShortSide)
    var fps = 30.0
    if let track = try? await AVURLAsset(url: first.analysis.input).loadTracks(withMediaType: .video).first,
       let rate = try? await track.load(.nominalFrameRate), rate > 1 { fps = Double(rate) }

    // Where each shot starts in its clip, how long it runs, and where it sits in the film.
    var starts: [Double] = [], lengths: [Double] = [], bases: [Double] = []
    var total = 0.0
    for shot in shots {
        let duration = try await AVURLAsset(url: shot.analysis.input).load(.duration).seconds
        let start = max(0, min(shot.range.lowerBound, duration - 0.1))
        let length = max(0.05, min(shot.range.upperBound, duration) - start)
        starts.append(start); lengths.append(length); bases.append(total)
        total += length
    }
    let cardSeconds = endCard.map { max(0, $0.seconds) } ?? 0
    let whole = total + cardSeconds

    try? FileManager.default.removeItem(at: output)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: exportVideoSettings(width: W, height: H, fps: fps, for: writer))
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
    ])
    writer.add(vIn)
    // Clips from different cameras record sound differently, so it is decoded and
    // written again in one format rather than copied across.
    let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000,
    ])
    let hasAudio = writer.canAdd(aIn)
    if hasAudio { writer.add(aIn) }
    guard writer.startWriting() else { throw writer.error ?? Err("film writer failed") }
    writer.startSession(atSourceTime: .zero)

    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    try await withThrowingTaskGroup(of: Void.self) { group in
        // Picture.
        group.addTask {
            var lastTime = -1.0
            var clean: [UInt8] = []   // the last frame, with its line but without the overlay
            var cleanStride = 0
            for (i, shot) in shots.enumerated() {
                let src = try await VideoReader.open(shot.analysis.input, from: starts[i], length: lengths[i], maxShortSide: exportShortSide)
                let flight = shot.analysis.drawn, colour = shot.colour
                let stamper = OverlayStamper(shot.overlay, width: W, height: H, flight: flight)
                let look = LookPainter(VideoLook(named: shot.overlay?.look))
                let sw = src.width, sh = src.height
                let same = sw == W && sh == H
                let k = min(Double(W) / Double(sw), Double(H) / Double(sh))
                let fit = CGRect(x: (Double(W) - Double(sw) * k) / 2, y: (Double(H) - Double(sh) * k) / 2, width: Double(sw) * k, height: Double(sh) * k)
                // The line is in the clip's own pixels; `shrink` takes it to the frames as delivered.
                let shrink = src.shrink
                let lineScale = Double(min(sw, sh)) / 1080 / shrink
                let keepClean = endCard != nil && i == shots.count - 1
                // The still: just after the landing for a traced shot, a third of the way in for any other.
                let clipEnd = starts[i] + lengths[i]
                let stillAt = max(starts[i], flight.map { min($0.t0 + $0.landing + 0.4, clipEnd - 0.15) } ?? starts[i] + lengths[i] * 0.35)
                var stillTaken = stills == nil
                while let fr = src.nextFrame() {
                    let t = bases[i] + max(0, fr.time - starts[i])
                    guard t > lastTime + 0.0005 else { continue }
                    try await waitUntilReady(vIn, writer)
                    guard let pool = adaptor.pixelBufferPool else { throw Err("no pixel buffers for the film") }
                    var made: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let dst = made else { throw Err("no pixel buffer for the film") }
                    CVPixelBufferLockBaseAddress(fr.buffer, .readOnly)
                    CVPixelBufferLockBaseAddress(dst, [])
                    let dStride = CVPixelBufferGetBytesPerRow(dst), dBase = CVPixelBufferGetBaseAddress(dst)!
                    let sStride = CVPixelBufferGetBytesPerRow(fr.buffer), sBase = CVPixelBufferGetBaseAddress(fr.buffer)!
                    if same {
                        for y in 0..<H { memcpy(dBase + y * dStride, sBase + y * sStride, min(sStride, dStride)) }
                    }
                    if let ctx = CGContext(data: dBase, width: W, height: H, bitsPerComponent: 8, bytesPerRow: dStride, space: space, bitmapInfo: info) {
                        if !same {
                            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
                            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
                            if let picture = CGContext(data: sBase, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sStride, space: space, bitmapInfo: info)?.makeImage() {
                                ctx.interpolationQuality = .medium
                                ctx.draw(picture, in: CGRect(x: fit.minX, y: Double(H) - fit.maxY, width: fit.width, height: fit.height))
                            }
                        }
                        // The look colours the picture only: the line and the cards go on after it.
                        look?.paint(dBase, width: W, height: H, stride: dStride)
                        ctx.saveGState()
                        ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
                        if !same { ctx.translateBy(x: fit.minX, y: fit.minY); ctx.scaleBy(x: k, y: k) }
                        ctx.scaleBy(x: shrink, y: shrink)
                        if let flight { drawTracer(flight, tau: fr.time - flight.t0, scale: lineScale, colour: colour, into: ctx) }
                        ctx.restoreGState()
                        if !stillTaken, fr.time >= stillAt, let stills, let picture = ctx.makeImage() {
                            stillTaken = true
                            writeJPEG(picture, to: stills.appendingPathComponent("shot-\(i + 1).jpg"))
                        }
                        if keepClean {
                            if clean.count != dStride * H { clean = [UInt8](repeating: 0, count: dStride * H); cleanStride = dStride }
                            clean.withUnsafeMutableBytes { _ = memcpy($0.baseAddress!, dBase, dStride * H) }
                        }
                        if let flight, shot.analysis.landingZoom == true {
                            let at = flight.pos(flight.landing), s = shrink * (same ? 1 : k)
                            let spot = CGPoint(x: (same ? 0 : fit.minX) + at.x * s, y: (same ? 0 : fit.minY) + at.y * s)
                            drawLandingZoom(flight, tau: fr.time - flight.t0, spot: spot, width: W, height: H, into: ctx)
                        }
                        for piece in stamper.pieces(at: fr.time) { ctx.draw(piece.image, in: piece.rect) }
                    }
                    CVPixelBufferUnlockBaseAddress(fr.buffer, .readOnly)
                    CVPixelBufferUnlockBaseAddress(dst, [])
                    adaptor.append(dst, withPresentationTime: CMTime(seconds: t, preferredTimescale: 60000))
                    lastTime = t
                    progress?(min(1, t / whole))
                }
                src.reader.cancelReading()
            }
            // The end card: the last frame, dimmed, with the result on it.
            if let endCard, cardSeconds > 0, !clean.isEmpty {
                clean.withUnsafeMutableBytes { raw in
                    guard let ctx = CGContext(data: raw.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: cleanStride, space: space, bitmapInfo: info) else { return }
                    paintEndCard(endCard, into: ctx, width: CGFloat(W), height: CGFloat(H))
                }
                let frames = Int((cardSeconds * 30).rounded())
                for n in 0..<frames {
                    try await waitUntilReady(vIn, writer)
                    guard let pool = adaptor.pixelBufferPool else { break }
                    var made: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let dst = made else { break }
                    CVPixelBufferLockBaseAddress(dst, [])
                    let dStride = CVPixelBufferGetBytesPerRow(dst), dBase = CVPixelBufferGetBaseAddress(dst)!
                    clean.withUnsafeBytes { raw in
                        for y in 0..<H { memcpy(dBase + y * dStride, raw.baseAddress! + y * cleanStride, min(dStride, cleanStride)) }
                    }
                    CVPixelBufferUnlockBaseAddress(dst, [])
                    let t = max(total, lastTime + 1.0 / 60) + Double(n) / 30
                    adaptor.append(dst, withPresentationTime: CMTime(seconds: t, preferredTimescale: 60000))
                    progress?(min(1, t / whole))
                }
            }
            vIn.markAsFinished()
        }
        // Sound.
        if hasAudio {
            group.addTask {
                var lastEnd = CMTime.zero
                for (i, shot) in shots.enumerated() {
                    let asset = AVURLAsset(url: shot.analysis.input)
                    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { continue }
                    let reader = try AVAssetReader(asset: asset)
                    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
                        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                    ])
                    guard reader.canAdd(out) else { continue }
                    reader.add(out)
                    reader.timeRange = CMTimeRange(start: CMTime(seconds: starts[i], preferredTimescale: 600),
                                                   duration: CMTime(seconds: lengths[i], preferredTimescale: 600))
                    guard reader.startReading() else { continue }
                    let shift = CMTime(seconds: bases[i] - starts[i], preferredTimescale: 44_100)
                    while let sample = out.copyNextSampleBuffer() {
                        var at = CMSampleBufferGetPresentationTimeStamp(sample) + shift
                        if at < lastEnd { at = lastEnd }   // never step backwards where two shots meet
                        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44_100), presentationTimeStamp: at, decodeTimeStamp: .invalid)
                        var moved: CMSampleBuffer?
                        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &moved)
                        guard let moved else { continue }
                        try await waitUntilReady(aIn, writer)
                        aIn.append(moved)
                        lastEnd = at + CMSampleBufferGetDuration(sample)
                    }
                }
                aIn.markAsFinished()
            }
        }
        try await group.waitForAll()
    }
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Err("the film could not be written") }
}

/// A frame saved as a JPEG, for a still the app offers later. A failure only means no still.
func writeJPEG(_ picture: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, picture, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    CGImageDestinationFinalize(dest)
}

/// The end of a round as a video with no sound: the standings for a few seconds, then
/// the full scorecard, both over the card's background, with a short dissolve between.
public func exportRoundCard(_ card: RoundCard, width: Int, height: Int, to output: URL) async throws {
    let W = max(2, width / 2 * 2), H = max(2, height / 2 * 2)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let stride = W * 4
    let backdrop = loadBackdrop(card)
    func render(_ paint: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: stride, space: space, bitmapInfo: info) else { return nil }
        paint(ctx)
        return ctx.makeImage()
    }
    let showStandings = card.standingsTime > 0 && !card.players.isEmpty
    let first = showStandings ? render { paintStandings(card, into: $0, width: CGFloat(W), height: CGFloat(H), backdrop: backdrop) } : nil
    guard let scorecard = render({ paintRoundCard(card, into: $0, width: CGFloat(W), height: CGFloat(H), backdrop: backdrop) }) else {
        throw Err("the scorecard could not be drawn")
    }
    let fade = 12
    let standingFrames = first == nil ? 0 : Int((card.standingsTime * 30).rounded())
    let cardFrames = max(1, Int((card.seconds * 30).rounded()))

    try? FileManager.default.removeItem(at: output)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: exportVideoSettings(width: W, height: H, fps: 30, for: writer))
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
    ])
    writer.add(vIn)
    guard writer.startWriting() else { throw writer.error ?? Err("scorecard writer failed") }
    writer.startSession(atSourceTime: .zero)
    let frames = standingFrames + cardFrames
    for n in 0..<frames {
        try await waitUntilReady(vIn, writer)
        guard let pool = adaptor.pixelBufferPool else { throw Err("no pixel buffers for the scorecard") }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let dst = made else { throw Err("no pixel buffer for the scorecard") }
        CVPixelBufferLockBaseAddress(dst, [])
        let dStride = CVPixelBufferGetBytesPerRow(dst), dBase = CVPixelBufferGetBaseAddress(dst)!
        if let ctx = CGContext(data: dBase, width: W, height: H, bitsPerComponent: 8, bytesPerRow: dStride, space: space, bitmapInfo: info) {
            let frame = CGRect(x: 0, y: 0, width: W, height: H)
            // The scorecard comes in over the last few frames of the standings.
            let into = n - (standingFrames - fade)
            if let first, n < standingFrames {
                ctx.draw(first, in: frame)
                if into > 0 { ctx.setAlpha(CGFloat(into) / CGFloat(fade)); ctx.draw(scorecard, in: frame) }
            } else {
                ctx.draw(scorecard, in: frame)
            }
        }
        CVPixelBufferUnlockBaseAddress(dst, [])
        adaptor.append(dst, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
    }
    vIn.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: 30))
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Err("the scorecard could not be written") }
}

public enum JoinError: Error {
    case nothingToJoin
    case unreadable(URL)
    case failed
}

/// Joins finished videos end to end, in the order given: the holes of a round, as
/// one film. Videos that all have one size are copied as they are, which is quick
/// and loses nothing. A different shape is fitted inside the first video's, with
/// black bars, and the film is encoded again. `scorecard` closes the film with the
/// round's card. `ranges` keeps only part of a film, in seconds from its start: one per
/// film, nil for all of it. A film cut short is encoded again, as a cut between key frames
/// cannot be copied cleanly. `shapeFrom` names the film whose size the whole takes: the
/// first hole, say, rather than a wide intro clip ahead of it.
public func joinFilms(_ films: [URL], ranges: [ClosedRange<Double>?] = [], shapeFrom: Int = 0, scorecard: RoundCard? = nil, to output: URL,
                      progress: (@Sendable (Double) -> Void)? = nil) async throws {
    guard !films.isEmpty else { throw JoinError.nothingToJoin }
    let shapeFrom = films.indices.contains(shapeFrom) ? shapeFrom : 0
    var films = films
    var ranges = ranges + Array(repeating: nil, count: max(0, films.count - ranges.count))
    // The scorecard is a short video of its own, the size of the first hole's, joined on like another hole.
    var cardFile: URL?
    if let scorecard, scorecard.seconds > 0,
       let track = try await AVURLAsset(url: films[shapeFrom]).loadTracks(withMediaType: .video).first {
        let size = try await track.load(.naturalSize)
        let file = output.deletingLastPathComponent().appendingPathComponent("scorecard-\(UUID().uuidString).mp4")
        try await exportRoundCard(scorecard, width: Int(size.width), height: Int(size.height), to: file)
        films.append(file)
        ranges.append(nil)
        cardFile = file
    }
    defer { if let cardFile { try? FileManager.default.removeItem(at: cardFile) } }
    let composition = AVMutableComposition()
    guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
          let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw JoinError.failed }

    var parts: [(range: CMTimeRange, size: CGSize)] = []
    // What has to match for parts to be copied untouched: codec, size and bit depth.
    var kinds: Set<String> = []
    var cursor = CMTime.zero
    var hasSound = false
    var cut = false
    for (n, url) in films.enumerated() {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw JoinError.unreadable(url) }
        // The picture decides how long a part is: its sound can run a frame over.
        var span = try await track.load(.timeRange)
        if let keep = ranges[n] {
            let from = CMTime(seconds: max(0, keep.lowerBound), preferredTimescale: 600)
            let to = CMTime(seconds: keep.upperBound, preferredTimescale: 600)
            let part = CMTimeRange(start: span.start + from, end: min(span.end, span.start + to))
            if part.duration > CMTime(value: 1, timescale: 10), part != span {
                span = part
                cut = true
            }
        }
        try video.insertTimeRange(span, of: track, at: cursor)
        if let sound = try await asset.loadTracks(withMediaType: .audio).first {
            let heard = try await sound.load(.timeRange).intersection(span)
            if heard.duration > .zero {
                try audio.insertTimeRange(heard, of: sound, at: cursor + (heard.start - span.start))
                hasSound = true
            }
        }
        for format in try await track.load(.formatDescriptions) {
            let size = CMVideoFormatDescriptionGetDimensions(format)
            let depth = (CMFormatDescriptionGetExtensions(format) as? [String: Any])?["BitsPerComponent"] as? Int ?? 8
            kinds.insert("\(CMFormatDescriptionGetMediaSubType(format)) \(size.width)x\(size.height) \(depth)")
        }
        parts.append((CMTimeRange(start: cursor, duration: span.duration), try await track.load(.naturalSize)))
        cursor = cursor + span.duration
    }
    if !hasSound { composition.removeTrack(audio) }

    let size = parts[shapeFrom].size
    let sameShape = kinds.count == 1 && parts.allSatisfy { $0.size == size }
    guard let export = AVAssetExportSession(asset: composition, presetName: sameShape && !cut ? AVAssetExportPresetPassthrough : AVAssetExportPresetHEVCHighestQuality) else {
        throw JoinError.failed
    }
    if !sameShape {
        let fitted = AVMutableVideoComposition()
        fitted.renderSize = size
        fitted.frameDuration = CMTime(value: 1, timescale: 30)
        fitted.instructions = parts.map { part in
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
            let k = min(size.width / part.size.width, size.height / part.size.height)
            layer.setTransform(CGAffineTransform(scaleX: k, y: k)
                .concatenating(CGAffineTransform(translationX: (size.width - part.size.width * k) / 2, y: (size.height - part.size.height * k) / 2)), at: part.range.start)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = part.range
            instruction.layerInstructions = [layer]
            return instruction
        }
        export.videoComposition = fitted
    }
    try? FileManager.default.removeItem(at: output)
    export.outputURL = output
    export.outputFileType = .mp4
    export.shouldOptimizeForNetworkUse = true
    // Copying is quick; encoding again takes a while, so how far it has got is passed on.
    let watcher = Task {
        while !Task.isCancelled {
            progress?(Double(export.progress))
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
    await export.export()
    watcher.cancel()
    guard export.status == .completed else { throw export.error ?? JoinError.failed }
}
