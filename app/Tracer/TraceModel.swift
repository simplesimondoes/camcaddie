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
        case done(TraceResult)
        case failed(String)
    }

    var phase: Phase = .idle

    /// Copies a clip into the app's temporary folder so it outlives the picker.
    nonisolated static func importCopy(of source: URL) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clips", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let copy = dir.appendingPathComponent(UUID().uuidString + "." + (source.pathExtension.isEmpty ? "mov" : source.pathExtension))
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    func trace(_ clip: URL) {
        phase = .working("Finding the shot and following the ball")
        Task {
            let output = FileManager.default.temporaryDirectory.appendingPathComponent("traced-\(UUID().uuidString).mp4")
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await traceClip(input: clip, output: output)
                }.value
                phase = .done(result)
            } catch {
                phase = .failed(Self.explain(error))
            }
            try? FileManager.default.removeItem(at: clip)
        }
    }

    func reset() {
        if case .done(let r) = phase { try? FileManager.default.removeItem(at: r.output) }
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
