import AVFoundation
import CoreVideo

struct Err: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

/// Sequential frame reader that delivers upright BGRA frames (the track's
/// rotation is applied, so an iPhone portrait clip arrives as portrait).
final class VideoReader {
    let asset: AVURLAsset
    let reader: AVAssetReader
    let videoOutput: AVAssetReaderOutput
    let audioOutput: AVAssetReaderTrackOutput?
    let audioFormat: CMFormatDescription?
    let width: Int
    let height: Int
    let fps: Double
    let duration: Double
    /// Delivered pixels per pixel of the clip: 1 unless the frames were asked for smaller.
    let shrink: Double

    private init(asset: AVURLAsset, reader: AVAssetReader, videoOutput: AVAssetReaderOutput,
                 audioOutput: AVAssetReaderTrackOutput?, audioFormat: CMFormatDescription?,
                 width: Int, height: Int, fps: Double, duration: Double, shrink: Double) {
        self.asset = asset; self.reader = reader; self.videoOutput = videoOutput
        self.audioOutput = audioOutput; self.audioFormat = audioFormat
        self.width = width; self.height = height; self.fps = fps; self.duration = duration
        self.shrink = shrink
    }

    /// With `maxShortSide`, frames of a larger clip arrive scaled down so their short side is that many pixels.
    static func open(_ url: URL, audioPassthrough: Bool = false, from: Double? = nil, length: Double? = nil,
                     maxShortSide: Int? = nil) async throws -> VideoReader {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Err("no video track in \(url.lastPathComponent)")
        }
        let comp = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        // iPhone clips are HDR. Frames are worked on and shared in standard colour, so the
        // decoder is asked to bring them there properly rather than hand over HDR numbers as they are.
        comp.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        comp.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        comp.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        var shrink = 1.0
        if let maxShortSide {
            let full = comp.renderSize
            let small = fittedSize(width: Int(full.width), height: Int(full.height), shortSide: maxShortSide)
            if small.width < Int(full.width), let instruction = comp.instructions.first as? AVVideoCompositionInstruction,
               let layer = instruction.layerInstructions.first {
                // Scaling in the composition lets the decoder's own pipeline do the work.
                var upright = CGAffineTransform.identity, end = CGAffineTransform.identity
                var ramp = CMTimeRange()
                if !layer.getTransformRamp(for: .zero, start: &upright, end: &end, timeRange: &ramp) {
                    upright = try await track.load(.preferredTransform)
                }
                let kx = Double(small.width) / Double(full.width), ky = Double(small.height) / Double(full.height)
                let scaled = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
                scaled.setTransform(upright.concatenating(CGAffineTransform(scaleX: kx, y: ky)), at: .zero)
                let whole = AVMutableVideoCompositionInstruction()
                whole.timeRange = instruction.timeRange
                whole.layerInstructions = [scaled]
                comp.instructions = [whole]
                comp.renderSize = CGSize(width: small.width, height: small.height)
                shrink = kx
            }
        }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderVideoCompositionOutput(
            videoTracks: [track],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.videoComposition = comp
        out.alwaysCopiesSampleData = false
        reader.add(out)

        var audioOut: AVAssetReaderTrackOutput?
        var audioFmt: CMFormatDescription?
        if audioPassthrough, let a = try await asset.loadTracks(withMediaType: .audio).first {
            let o = AVAssetReaderTrackOutput(track: a, outputSettings: nil)
            o.alwaysCopiesSampleData = false
            if reader.canAdd(o) {
                reader.add(o)
                audioOut = o
                audioFmt = try await a.load(.formatDescriptions).first
            }
        }
        let fps = Double(try await track.load(.nominalFrameRate))
        let duration = try await asset.load(.duration).seconds
        if let from {
            // A range that runs past the end of the clip makes the composition reader fail.
            let start = max(0, min(from, duration - 0.1))
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                           duration: CMTime(seconds: max(0.05, min(length ?? 3600, duration - start)), preferredTimescale: 600))
        }
        guard reader.startReading() else { throw reader.error ?? Err("cannot start reading") }
        return VideoReader(asset: asset, reader: reader, videoOutput: out, audioOutput: audioOut,
                           audioFormat: audioFmt, width: Int(comp.renderSize.width),
                           height: Int(comp.renderSize.height), fps: fps > 0 ? fps : 30, duration: duration, shrink: shrink)
    }

    func nextFrame() -> (time: Double, sample: CMSampleBuffer, buffer: CVPixelBuffer)? {
        guard let s = videoOutput.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(s) else { return nil }
        return (CMSampleBufferGetPresentationTimeStamp(s).seconds, s, pb)
    }
}

/// Shared videos are 1080p: about a tenth the size of a 4K original, and what the feeds show anyway.
let exportShortSide = 1080

/// A size no bigger than `shortSide` on its short side, same shape, even numbers.
func fittedSize(width: Int, height: Int, shortSide: Int) -> (width: Int, height: Int) {
    let k = min(1, Double(shortSide) / Double(max(1, min(width, height))))
    func even(_ v: Double) -> Int { max(2, Int((v / 2).rounded()) * 2) }
    return k < 1 ? (even(Double(width) * k), even(Double(height) * k)) : (width, height)
}

/// How a shared video is compressed: HEVC where the device can, H.264 otherwise.
func exportVideoSettings(width: Int, height: Int, fps: Double, for writer: AVAssetWriter) -> [String: Any] {
    let pixels = Double(width * height)
    // Said out loud, so every player shows the colours the same way.
    let colours: [String: Any] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]
    let hevc: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: colours,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(max(4_000_000, pixels * (fps > 40 ? 5 : 3.5)))],
    ]
    if writer.canApply(outputSettings: hevc, forMediaType: .video) { return hevc }
    return [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: colours,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(max(6_000_000, pixels * (fps > 40 ? 7.5 : 5.5)))],
    ]
}

/// Luma plane (B + 2G + R) / 4 from a BGRA buffer.
func lumaPlane(_ pb: CVPixelBuffer) -> [UInt8] {
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
    let stride = CVPixelBufferGetBytesPerRow(pb)
    let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
    var out = [UInt8](repeating: 0, count: w * h)
    out.withUnsafeMutableBufferPointer { o in
        for y in 0..<h {
            let row = base + y * stride
            let dst = o.baseAddress! + y * w
            for x in 0..<w {
                let p = row + x * 4
                dst[x] = UInt8((UInt16(p[0]) + 2 * UInt16(p[1]) + UInt16(p[2])) >> 2)
            }
        }
    }
    return out
}

/// Luma plane box-averaged down by an integer factor. 4K phone footage is analysed
/// at about 1080p: the ball is still several pixels wide, grass texture and sensor
/// noise average out, and everything runs faster.
func lumaPlane(_ pb: CVPixelBuffer, factor: Int) -> [UInt8] {
    if factor <= 1 { return lumaPlane(pb) }
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let w = CVPixelBufferGetWidth(pb) / factor, h = CVPixelBufferGetHeight(pb) / factor
    let stride = CVPixelBufferGetBytesPerRow(pb)
    let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
    var out = [UInt8](repeating: 0, count: w * h)
    let div = UInt32(factor * factor * 4)
    out.withUnsafeMutableBufferPointer { o in
        for y in 0..<h {
            for x in 0..<w {
                var acc: UInt32 = 0
                for dy in 0..<factor {
                    let row = base + (y * factor + dy) * stride + x * factor * 4
                    for dx in 0..<factor {
                        let q = row + dx * 4
                        acc += UInt32(q[0]) + 2 * UInt32(q[1]) + UInt32(q[2])
                    }
                }
                o[y * w + x] = UInt8(acc / div)
            }
        }
    }
    return out
}
