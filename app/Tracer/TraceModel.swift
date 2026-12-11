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
    /// The clip being worked on.
    private(set) var clip: URL?
    /// Where the strike was last marked by hand, if it was.
    private(set) var mark: Double?
    /// Why the clip on screen has no line, when one was looked for and not found.
    private(set) var lineNote: String?
    /// Set when a strike marked by hand found no ball either. Shown once, then cleared.
    var markMissed = false
    /// True while a clip is being loaded or looked at for the first time, when the
    /// line can still be skipped: the player knows a putt when they have filmed one.
    private(set) var canSkip = false
    /// True while several clips are going into the hole one after another.
    private(set) var batching = false
    /// What a finished batch added, said once on the hole screen.
    var batchSummary: String?
    @ObservationIgnored private var camera: KnownCamera?
    /// The trace in hand. The engine works on one clip at a time, so the next waits for it.
    @ObservationIgnored private var job: Task<TraceAnalysis, Error>?
    /// Counts traces started, so one that was skipped or replaced is ignored when it ends.
    @ObservationIgnored private var run = 0
    /// Set when the line is skipped before the clip has finished loading.
    @ObservationIgnored private var skipped = false
    /// What was on screen before the strike was marked by hand, to go back to if that finds nothing.
    @ObservationIgnored private var shown: TraceAnalysis?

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
    ///
    /// A clip with no flight in it is not a failure: a putt or a chip goes in without a line and
    /// still gets the hole, the score and the shot card. Only a clip that cannot be read fails.
    func trace(_ clip: URL, camera: KnownCamera? = nil, near: Double? = nil) {
        self.clip = clip
        self.camera = camera
        mark = near
        if near == nil { shown = nil }
        if skipped { useUntraced(); return }
        canSkip = near == nil
        phase = .working(near == nil ? "Finding the shot and following the ball" : "Following the ball from your mark")
        run += 1
        let mine = run, earlier = job
        let work = Task.detached(priority: .userInitiated) {
            _ = await earlier?.result
            try Task.checkCancellation()
            return try await analyzeClip(input: clip, camera: camera, near: near)
        }
        job = work
        Task {
            let result = await work.result
            guard mine == run else { return }
            canSkip = false
            switch result {
            case .success(let analysis):
                lineNote = nil
                shown = analysis
                phase = .done(analysis)
            case .failure(let error):
                if near != nil { markMissed = true }
                if near != nil, let shown {
                    phase = .done(shown)
                } else {
                    await addUntraced(note: near == nil ? Self.explain(error) : lineNote)
                }
            }
        }
    }

    /// Takes several clips for one hole: each is loaded, traced and handed to `keep`, in order.
    /// A clip with no flight found goes in without a line, to be drawn by hand or left as a putt.
    func traceAll(count: Int, clip: @escaping (Int) async -> URL?, keep: @escaping (TraceAnalysis) async -> Bool) {
        run += 1
        job?.cancel()
        let mine = run
        self.clip = nil
        canSkip = false
        batching = true
        batchSummary = nil
        phase = .working("Shot 1 of \(count): loading the clip")
        Task {
            var added = 0, lines = 0
            for index in 0..<count {
                guard mine == run else { return }
                phase = .working("Shot \(index + 1) of \(count): loading the clip")
                guard let url = await clip(index) else { continue }
                guard mine == run else { try? FileManager.default.removeItem(at: url); return }
                phase = .working("Shot \(index + 1) of \(count): finding the shot and following the ball")
                let work = Task.detached(priority: .userInitiated) { try await analyzeClip(input: url, camera: nil, near: nil) }
                var analysis = try? await work.value
                if analysis == nil { analysis = try? await untracedClip(input: url) }
                guard mine == run, let analysis else { try? FileManager.default.removeItem(at: url); if mine == run { continue } else { return } }
                if await keep(analysis) {
                    added += 1
                    if analysis.hasLine { lines += 1 }
                }
            }
            guard mine == run else { return }
            batching = false
            let clips = added == 1 ? "1 clip" : "\(added) clips"
            if added == 0 {
                batchSummary = "None of those clips could be opened."
            } else if lines == added {
                batchSummary = "\(clips) added, each with a line. Check each line, then tap a shot to add its club and distance."
            } else {
                let found = lines == 1 ? "1 has a line" : "\(lines) have a line"
                batchSummary = "\(clips) added, \(found). For a full shot with no line, tap its pencil to draw one. Putts and chips are fine as they are."
            }
            phase = .idle
        }
    }

    /// Stops a batch where it is. Clips already added stay in the hole.
    func stopBatch() {
        run += 1
        job?.cancel()
        batching = false
        phase = .idle
    }

    /// Called when a clip starts loading from the photo library, before there is a file to trace.
    func loading() {
        skipped = false
        lineNote = nil
        canSkip = true
        phase = .working("Loading the clip")
    }

    /// Leaves the line off the clip being loaded or looked at, without waiting for the trace.
    func skipLine() {
        canSkip = false
        guard clip != nil else {
            // Still loading: it goes straight in once it has.
            skipped = true
            return
        }
        run += 1
        job?.cancel()
        useUntraced()
    }

    /// Traces the same clip again, from a strike marked by hand.
    func retrace(near time: Double) {
        guard let clip else { return }
        trace(clip, camera: camera, near: time)
    }

    /// Puts a line drawn by hand on the clip, in place of whatever the trace found.
    func useDrawn(_ line: DrawnLine) {
        guard let clip else { return }
        run += 1
        job?.cancel()
        canSkip = false
        markMissed = false
        mark = line.strike
        phase = .working("Putting your line on the clip")
        let mine = run
        Task {
            do {
                let analysis = try await drawnClip(input: clip, line: line)
                guard mine == run else { return }
                lineNote = nil
                shown = analysis
                phase = .done(analysis)
            } catch {
                guard mine == run else { return }
                phase = .failed("This clip could not be opened.")
            }
        }
    }

    /// Takes the clip as it is, with no line: a putt, a chip, or a shot the ball could not be
    /// followed in. It still gets the hole, the score and the shot card.
    func useUntraced() {
        skipped = false
        canSkip = false
        phase = .working("Getting the clip ready")
        Task { await addUntraced(note: nil) }
    }

    private func addUntraced(note: String?) async {
        guard let clip else { return }
        let mine = run
        do {
            let analysis = try await untracedClip(input: clip)
            guard mine == run else { return }
            lineNote = note
            shown = analysis
            phase = .done(analysis)
        } catch {
            guard mine == run else { return }
            phase = .failed("This clip could not be opened.")
        }
    }

    func reset() {
        run += 1
        job?.cancel()
        // A clip added to a hole has been moved by now, and there is nothing left to remove.
        if let clip { try? FileManager.default.removeItem(at: clip) }
        clip = nil
        camera = nil
        mark = nil
        lineNote = nil
        markMissed = false
        canSkip = false
        skipped = false
        batching = false
        shown = nil
        phase = .idle
    }

    /// Why a clip that was looked at has no line, said beside the offer to mark the strike by hand.
    private static func explain(_ error: Error) -> String {
        let text = "\(error)"
        if text.contains("no audio") { return "This clip has no sound, and the strike is found by its sound." }
        if text.contains("too close to the start") { return "The shot is too close to the start of the clip to follow. A second or two before the swing is enough." }
        return "No ball flight was found in this clip."
    }
}
