import Accelerate
import Foundation

/// A colour treatment for a whole video. `natural` leaves the picture as the camera made it.
public enum VideoLook: String, CaseIterable, Sendable, Identifiable {
    case natural, vivid, golden, mono

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .natural: "Natural"
        case .vivid: "Vivid"
        case .golden: "Golden hour"
        case .mono: "Black and white"
        }
    }

    /// The look named in a video's details. Anything unknown is natural.
    public init(named name: String?) { self = name.flatMap(VideoLook.init(rawValue:)) ?? .natural }
}

/// Applies a look to frames in place: a colour mix, then a contrast curve.
struct LookPainter {
    private var matrix: [Int16]
    private var curve: [UInt8]

    /// Nil for the natural look, which has nothing to do.
    init?(_ look: VideoLook) {
        // How strong the colours are, how much the middle tones are pulled apart,
        // and how much of each of blue, green and red is kept.
        let colour: Double, contrast: Double, keep: [Double]
        switch look {
        case .natural: return nil
        case .vivid: colour = 1.22; contrast = 0.35; keep = [1, 1, 1]
        case .golden: colour = 1.1; contrast = 0.2; keep = [0.92, 1.01, 1.06]
        case .mono: colour = 0; contrast = 0.3; keep = [1, 1, 1]
        }
        // Frames are blue, green, red, alpha. Each result is a mix of the three colours going in.
        let weight = [0.0722, 0.7152, 0.2126]
        var m = [Int16](repeating: 0, count: 16)
        for from in 0..<3 {
            for to in 0..<3 {
                let part = weight[from] * (1 - colour) + (from == to ? colour : 0)
                m[from * 4 + to] = Int16((256 * keep[to] * part).rounded())
            }
        }
        m[15] = 256
        matrix = m
        curve = (0..<256).map { n in
            let x = Double(n) / 255
            let y = x + contrast * (x * x * (3 - 2 * x) - x)
            return UInt8(max(0, min(255, (y * 255).rounded())))
        }
    }

    func paint(_ base: UnsafeMutableRawPointer, width: Int, height: Int, stride: Int) {
        var frame = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
        vImageMatrixMultiply_ARGB8888(&frame, &frame, matrix, 256, nil, nil, vImage_Flags(kvImageNoFlags))
        curve.withUnsafeBufferPointer { table in
            _ = vImageTableLookUp_ARGB8888(&frame, &frame, table.baseAddress, table.baseAddress, table.baseAddress, nil, vImage_Flags(kvImageNoFlags))
        }
    }
}
