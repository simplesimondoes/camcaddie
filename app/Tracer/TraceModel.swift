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
    /// The clip being worked on. Kept after a failed trace, so the strike can be marked by hand.
    private(set) var clip: URL?
    /// Where the strike was last marked by hand, if it was.
    private(set) var mark: Double?
    @ObservationIgnored private var camera: KnownCamera?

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

    /// Where a finished video is written. Only the latest one is kept: each is a few hundred megabytes.
    nonisolated static func exportURL(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(name)-\(Int(Date().timeIntervalSince1970)).mp4")
    }

    /// Clears clips and finished videos an earlier launch left behind. Shots kept for a hole live in Documents.
    nonisolated static func sweepTemporary() {
        let files = FileManager.default, tmp = files.temporaryDirectory
        try? files.removeItem(at: tmp.appendingPathComponent("clips"))
        try? files.removeItem(at: tmp.appendingPathComponent("exports"))
        for file in (try? files.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "mp4" {
            try? files.removeItem(at: file)
        }
    }

    /// Traces `clip`. `camera` is set for clips recorded in the app, where the lens and tilt are known.
    /// With `near`, the strike is looked for around that time in the clip instead of by its sound alone.
    func trace(_ clip: URL, camera: KnownCamera? = nil, near: Double? = nil) {
        self.clip = clip
        self.camera = camera
        mark = near
        phase = .working(near == nil ? "Finding the shot and following the ball" : "Following the ball from your mark")
        Task {
            do {
                let analysis = try await Task.detached(priority: .userInitiated) {
                    try await analyzeClip(input: clip, camera: camera, near: near)
                }.value
                phase = .done(analysis)
            } catch {
                phase = .failed(Self.explain(error, marked: near != nil))
            }
        }
    }

    /// Traces the same clip again, from a strike marked by hand.
    func retrace(near time: Double) {
        guard let clip else { return }
        trace(clip, camera: camera, near: time)
    }

    func reset() {
        // A clip added to a hole has been moved by now, and there is nothing left to remove.
        if let clip { try? FileManager.default.removeItem(at: clip) }
        clip = nil
        camera = nil
        mark = nil
        phase = .idle
    }

    private static func explain(_ error: Error, marked: Bool) -> String {
        let text = "\(error)"
        if marked, text.contains("no ball track") || text.contains("could not fit") {
            return "No ball was found leaving from that moment. Try the frame where the club meets the ball."
        }
        if text.contains("no ball track") { return "No shot found in this clip. It works best with the camera still, behind the player, and the ball in view." }
        if text.contains("no audio") { return "This clip has no sound. The strike is found by its sound, so the clip needs its audio." }
        if text.contains("too close to the start") { return "The shot is too close to the start of the clip. Leave a second or two before the swing." }
        return "This clip could not be traced. (\(text))"
    }
}
