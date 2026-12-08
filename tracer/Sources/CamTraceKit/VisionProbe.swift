import AVFoundation
import Vision

struct VisionTrajectory: Codable {
    var start: Double
    var end: Double
    var confidence: Double
    var points: [TrackPoint]  // t is unused (0); pixels, origin top-left
}

/// Runs Apple's built-in trajectory detector over the clip, for comparison with
/// our own tracker. Same framework as on iPhone, so results carry over.
func visionTrajectories(url: URL, from: Double, to: Double) async throws -> [VisionTrajectory] {
    let src = try await VideoReader.open(url)
    let request = VNDetectTrajectoriesRequest(frameAnalysisSpacing: .zero, trajectoryLength: 6, completionHandler: nil)
    request.objectMinimumNormalizedRadius = 0
    request.objectMaximumNormalizedRadius = 0.03
    var found: [UUID: VisionTrajectory] = [:]
    while let fr = src.nextFrame() {
        if fr.time < from { continue }
        if fr.time > to { break }
        let handler = VNImageRequestHandler(cmSampleBuffer: fr.sample, orientation: .up, options: [:])
        try handler.perform([request])
        for obs in request.results ?? [] {
            let pts = obs.detectedPoints.map {
                TrackPoint(t: 0, x: Double($0.x) * Double(src.width), y: (1 - Double($0.y)) * Double(src.height))
            }
            found[obs.uuid] = VisionTrajectory(start: obs.timeRange.start.seconds, end: obs.timeRange.end.seconds,
                                               confidence: Double(obs.confidence), points: pts)
        }
    }
    return found.values.sorted { $0.start < $1.start }
}
