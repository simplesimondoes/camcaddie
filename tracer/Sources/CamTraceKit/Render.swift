import AVFoundation
import CoreGraphics
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

/// Burns the tracer into the clip. The tip of the line sits where the model says
/// the ball is at that instant, so the tracer follows the real ball; the original
/// audio is copied across untouched.
func render(input: URL, output: URL, flight: Flight, debugPoints: [TrackPoint], poster: URL?,
            from: Double? = nil, length: Double? = nil, overlay: ShotOverlay? = nil) async throws {
    let src = try await VideoReader.open(input, audioPassthrough: true, from: from, length: length)
    let W = src.width, H = src.height
    let pieces = overlay.map { overlayPieces($0, width: W, height: H) } ?? []
    try? FileManager.default.removeItem(at: output)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(8_000_000, W * H * 8)],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
    ])
    writer.add(vIn)
    var aIn: AVAssetWriterInput?
    if src.audioOutput != nil {
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: src.audioFormat)
        if writer.canAdd(a) { writer.add(a); aIn = a }
    }
    guard writer.startWriting() else { throw writer.error ?? Err("writer failed") }
    // A trimmed export starts its timeline where the cut starts.
    writer.startSession(atSourceTime: CMTime(seconds: max(0, from ?? 0), preferredTimescale: 600))

    let scale = Double(min(W, H)) / 1080
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let posterTau = flight.landing + 0.25
    var posterDone = poster == nil

    let group = DispatchGroup()
    group.enter()
    vIn.requestMediaDataWhenReady(on: DispatchQueue(label: "video")) {
        while vIn.isReadyForMoreMediaData {
            guard let fr = src.nextFrame(), let pool = adaptor.pixelBufferPool else {
                vIn.markAsFinished(); group.leave(); return
            }
            var outPB: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outPB)
            guard let dst = outPB else { vIn.markAsFinished(); group.leave(); return }
            CVPixelBufferLockBaseAddress(fr.buffer, .readOnly)
            CVPixelBufferLockBaseAddress(dst, [])
            let sStride = CVPixelBufferGetBytesPerRow(fr.buffer), dStride = CVPixelBufferGetBytesPerRow(dst)
            let sBase = CVPixelBufferGetBaseAddress(fr.buffer)!, dBase = CVPixelBufferGetBaseAddress(dst)!
            for y in 0..<H { memcpy(dBase + y * dStride, sBase + y * sStride, min(sStride, dStride)) }
            CVPixelBufferUnlockBaseAddress(fr.buffer, .readOnly)

            let tau = fr.time - flight.t0
            if let ctx = CGContext(data: dBase, width: W, height: H, bitsPerComponent: 8, bytesPerRow: dStride, space: space, bitmapInfo: info) {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
                if tau > 0 {
                    let end = min(tau, flight.landing)
                    let path = CGMutablePath()
                    var u = 0.0
                    let p0 = flight.pos(0)
                    path.move(to: CGPoint(x: p0.x, y: p0.y))
                    while u < end { u = min(end, u + 1.0 / 240); let p = flight.pos(u); path.addLine(to: CGPoint(x: p.x, y: p.y)) }
                    ctx.setLineCap(.round); ctx.setLineJoin(.round)
                    for stroke in tracerStrokes {
                        ctx.addPath(path)
                        ctx.setLineWidth(stroke.width * scale)
                        ctx.setStrokeColor(red: stroke.red, green: stroke.green, blue: stroke.blue, alpha: stroke.alpha)
                        ctx.strokePath()
                    }
                }
                if !debugPoints.isEmpty {
                    ctx.setFillColor(red: 0.1, green: 1, blue: 0.3, alpha: 0.9)
                    for p in debugPoints where p.t <= fr.time {
                        ctx.fillEllipse(in: CGRect(x: p.x - 2 * scale, y: p.y - 2 * scale, width: 4 * scale, height: 4 * scale))
                    }
                }
                // The hole bar and shot card sit on top of the line, drawn the right way up.
                ctx.restoreGState()
                for piece in pieces { ctx.draw(piece.image, in: piece.rect) }
                if !posterDone && tau >= posterTau, let img = ctx.makeImage(), let poster,
                   let dest = CGImageDestinationCreateWithURL(poster as CFURL, UTType.png.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, img, nil)
                    CGImageDestinationFinalize(dest)
                    posterDone = true
                }
            }
            CVPixelBufferUnlockBaseAddress(dst, [])
            adaptor.append(dst, withPresentationTime: CMTime(seconds: fr.time, preferredTimescale: 60000))
        }
    }
    if let aIn, let aOut = src.audioOutput {
        group.enter()
        aIn.requestMediaDataWhenReady(on: DispatchQueue(label: "audio")) {
            while aIn.isReadyForMoreMediaData {
                guard let s = aOut.copyNextSampleBuffer() else { aIn.markAsFinished(); group.leave(); return }
                aIn.append(s)
            }
        }
    }
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in group.notify(queue: .global()) { c.resume() } }
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Err("render failed") }
}

/// Diagnostic still: one frame at `time`, downscaled, with tracked points (green)
/// and optionally the fitted flight (red) drawn on. Optional crop in pixels.
func still(input: URL, time: Double, output: URL, points: [TrackPoint], flight: Flight?, crop: CGRect?, maxDim: Int = 1400) async throws {
    let src = try await VideoReader.open(input)
    let W = src.width, H = src.height
    var got: CVPixelBuffer?
    while let fr = src.nextFrame() { if fr.time >= time { got = fr.buffer; break } }
    src.reader.cancelReading()
    guard let pb = got else { throw Err("no frame at \(time)s") }
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let full = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: W, height: H, bitsPerComponent: 8,
                               bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: space, bitmapInfo: info) else { throw Err("no context") }
    full.translateBy(x: 0, y: CGFloat(H)); full.scaleBy(x: 1, y: -1)
    let region = crop ?? CGRect(x: 0, y: 0, width: W, height: H)
    let k = Double(max(1, Int(region.width))) / Double(maxDim)  // marker size follows zoom
    let mark = max(1.5, 3 * max(k, 0.25))
    if let f = flight {
        full.setStrokeColor(red: 1, green: 0.2, blue: 0.1, alpha: 0.9); full.setLineWidth(mark * 0.8)
        var u = 0.0; let p0 = f.pos(0); full.move(to: CGPoint(x: p0.x, y: p0.y))
        while u < f.landing { u += 1.0 / 120; let p = f.pos(u); full.addLine(to: CGPoint(x: p.x, y: p.y)) }
        full.strokePath()
    }
    full.setStrokeColor(red: 0.1, green: 1, blue: 0.2, alpha: 1); full.setLineWidth(mark * 0.5)
    for p in points { full.strokeEllipse(in: CGRect(x: p.x - mark * 2, y: p.y - mark * 2, width: mark * 4, height: mark * 4)) }
    guard let img = full.makeImage(),
          let cut = img.cropping(to: CGRect(x: region.minX, y: region.minY, width: region.width, height: region.height)) else { throw Err("no image") }
    let s = min(1, Double(maxDim) / Double(max(cut.width, cut.height)))
    let ow = Int(Double(cut.width) * s), oh = Int(Double(cut.height) * s)
    guard let out = CGContext(data: nil, width: ow, height: oh, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { throw Err("no context") }
    out.interpolationQuality = .high
    out.draw(cut, in: CGRect(x: 0, y: 0, width: ow, height: oh))
    guard let final = out.makeImage(), let dest = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw Err("no dest") }
    CGImageDestinationAddImage(dest, final, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    CGImageDestinationFinalize(dest)
}
