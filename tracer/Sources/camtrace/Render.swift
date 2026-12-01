import AVFoundation
import CoreGraphics
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

/// Burns the tracer into the clip. The tip of the line sits where the model says
/// the ball is at that instant, so the tracer follows the real ball; the original
/// audio is copied across untouched.
func render(input: URL, output: URL, flight: Flight, debugPoints: [TrackPoint], poster: URL?) async throws {
    let src = try await VideoReader.open(input, audioPassthrough: true)
    let W = src.width, H = src.height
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
    writer.startSession(atSourceTime: .zero)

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
                ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
                if tau > 0 {
                    let end = min(tau, flight.landing)
                    let path = CGMutablePath()
                    var u = 0.0
                    let p0 = flight.pos(0)
                    path.move(to: CGPoint(x: p0.x, y: p0.y))
                    while u < end { u = min(end, u + 1.0 / 240); let p = flight.pos(u); path.addLine(to: CGPoint(x: p.x, y: p.y)) }
                    ctx.setLineCap(.round); ctx.setLineJoin(.round)
                    for (width, r, g, b, a) in [(16.0, 1.0, 0.15, 0.1, 0.18), (8.0, 1.0, 0.2, 0.12, 0.45), (3.5, 1.0, 0.92, 0.85, 1.0)] {
                        ctx.addPath(path)
                        ctx.setLineWidth(width * scale)
                        ctx.setStrokeColor(red: r, green: g, blue: b, alpha: a)
                        ctx.strokePath()
                    }
                }
                if !debugPoints.isEmpty {
                    ctx.setFillColor(red: 0.1, green: 1, blue: 0.3, alpha: 0.9)
                    for p in debugPoints where p.t <= fr.time {
                        ctx.fillEllipse(in: CGRect(x: p.x - 2 * scale, y: p.y - 2 * scale, width: 4 * scale, height: 4 * scale))
                    }
                }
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
