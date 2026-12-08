import AVFoundation
import CoreGraphics
import CoreVideo

/// One shot in a hole film: the traced clip, the part of it to show, and what is written over it.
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
/// the strike to just after the line stops growing.
public func shotRange(_ analysis: TraceAnalysis) -> ClosedRange<Double> {
    max(0, analysis.impactSeconds - 2.5)...(analysis.lineEnd + 2)
}

/// Cuts the clip down to `keep` (start and end, in clip seconds) without re-encoding
/// it, and returns the analysis for the cut clip, with its times moved to match.
public func trimClip(_ analysis: TraceAnalysis, keeping keep: ClosedRange<Double>, to output: URL) async throws -> TraceAnalysis {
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
    return analysis.moved(to: output, earlierBy: start)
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

private func waitUntilReady(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
    while !input.isReadyForMoreMediaData {
        if writer.status == .failed || writer.status == .cancelled { throw writer.error ?? Err("film writer stopped") }
        try await Task.sleep(nanoseconds: 1_500_000)
    }
}

/// Joins the shots into one video, each with its tracer and overlay, the sound of
/// each kept, and the end card held over the last frame. The film takes the size
/// of the first shot; a shot of another shape is fitted inside it.
public func exportFilm(_ shots: [FilmShot], endCard: FilmEndCard? = nil, to output: URL,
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
                let pieces = shot.overlay.map { overlayPieces($0, width: W, height: H) } ?? []
                let flight = shot.analysis.flight, colour = shot.colour
                let sw = src.width, sh = src.height
                let same = sw == W && sh == H
                let k = min(Double(W) / Double(sw), Double(H) / Double(sh))
                let fit = CGRect(x: (Double(W) - Double(sw) * k) / 2, y: (Double(H) - Double(sh) * k) / 2, width: Double(sw) * k, height: Double(sh) * k)
                // The line is in the clip's own pixels; `shrink` takes it to the frames as delivered.
                let shrink = src.shrink
                let lineScale = Double(min(sw, sh)) / 1080 / shrink
                let keepClean = endCard != nil && i == shots.count - 1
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
                        ctx.saveGState()
                        ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
                        if !same { ctx.translateBy(x: fit.minX, y: fit.minY); ctx.scaleBy(x: k, y: k) }
                        ctx.scaleBy(x: shrink, y: shrink)
                        drawTracer(flight, tau: fr.time - flight.t0, scale: lineScale, colour: colour, into: ctx)
                        ctx.restoreGState()
                        if keepClean {
                            if clean.count != dStride * H { clean = [UInt8](repeating: 0, count: dStride * H); cleanStride = dStride }
                            clean.withUnsafeMutableBytes { _ = memcpy($0.baseAddress!, dBase, dStride * H) }
                        }
                        for piece in pieces { ctx.draw(piece.image, in: piece.rect) }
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
