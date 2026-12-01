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

    private init(asset: AVURLAsset, reader: AVAssetReader, videoOutput: AVAssetReaderOutput,
                 audioOutput: AVAssetReaderTrackOutput?, audioFormat: CMFormatDescription?,
                 width: Int, height: Int, fps: Double, duration: Double) {
        self.asset = asset; self.reader = reader; self.videoOutput = videoOutput
        self.audioOutput = audioOutput; self.audioFormat = audioFormat
        self.width = width; self.height = height; self.fps = fps; self.duration = duration
    }

    static func open(_ url: URL, audioPassthrough: Bool = false) async throws -> VideoReader {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Err("no video track in \(url.lastPathComponent)")
        }
        let comp = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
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
        guard reader.startReading() else { throw reader.error ?? Err("cannot start reading") }
        return VideoReader(asset: asset, reader: reader, videoOutput: out, audioOutput: audioOut,
                           audioFormat: audioFmt, width: Int(comp.renderSize.width),
                           height: Int(comp.renderSize.height), fps: fps > 0 ? fps : 30, duration: duration)
    }

    func nextFrame() -> (time: Double, sample: CMSampleBuffer, buffer: CVPixelBuffer)? {
        guard let s = videoOutput.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(s) else { return nil }
        return (CMSampleBufferGetPresentationTimeStamp(s).seconds, s, pb)
    }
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
