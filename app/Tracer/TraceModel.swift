import CamTraceKit
import CoreTransferable
import Foundation
import Observation
import UniformTypeIdentifiers

/// A video picked from the photo library, copied somewhere we can read it from.
struct PickedClip: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { clip in
            SentTransferredFile(clip.url)
        } importing: { received in
            PickedClip(url: try TraceModel.importCopy(of: received.file))
        }
    }
}

@MainActor
@Observable
final class TraceModel {
    enum Phase {
        case idle
        case working(String)
        case done(TraceAnalysis)
        case failed(String)
    }

    var phase: Phase = .idle

    /// Copies a clip into the app's temporary folder so it outlives the picker.
    nonisolated static func importCopy(of source: URL) throws -> URL {
        let dir = clipsFolder()
        let copy = dir.appendingPathComponent(UUID().uuidString + "." + (source.pathExtension.isEmpty ? "mov" : source.pathExtension))
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    nonisolated static func clipsFolder() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Traces `clip`. `camera` is set for clips recorded in the app, where the lens and tilt are known.
    func trace(_ clip: URL, camera: KnownCamera? = nil) {
        phase = .working("Finding the shot and following the ball")
        Task {
            do {
                let analysis = try await Task.detached(priority: .userInitiated) {
                    try await analyzeClip(input: clip, camera: camera)
                }.value
                phase = .done(analysis)
            } catch {
                try? FileManager.default.removeItem(at: clip)
                phase = .failed(Self.explain(error))
            }
        }
    }

    func reset() {
        if case .done(let a) = phase { try? FileManager.default.removeItem(at: a.input) }
        phase = .idle
    }

    private static func explain(_ error: Error) -> String {
        let text = "\(error)"
        if text.contains("no ball track") { return "No shot found in this clip. It works best with the camera still, behind the player, and the ball in view." }
        if text.contains("no audio") { return "This clip has no sound. The strike is found by its sound, so the clip needs its audio." }
        if text.contains("too close to the start") { return "The shot is too close to the start of the clip. Leave a second or two before the swing." }
        return "This clip could not be traced. (\(text))"
    }
}
