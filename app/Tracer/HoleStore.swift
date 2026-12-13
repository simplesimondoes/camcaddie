import AVFoundation
import CamTraceKit
import Foundation
import Observation

/// A shot kept for the hole video: traced, or a clip that went in without a line.
struct KeptShot: Codable, Identifiable {
    var id = UUID()
    /// Name of the clip inside the hole folder. The folder's path changes between launches, so only the name is kept.
    var file: String
    var analysis: TraceAnalysis
    var shot: Int
    var club: String
    var toPin: Int?
    /// How far it went, in the video's unit. Missing in holes saved before it could be entered.
    var shotLength: Int?
    /// The part of the kept clip that goes into the video, in seconds. Missing in holes saved before trimming existed.
    var start: Double?
    var end: Double?
    /// Who hit it: a partner's id, or nil for the phone's owner.
    var player: UUID?
    /// Not a golf shot: the walk to the green, a reaction, a view. It takes no shot number,
    /// counts for nobody's score and has no line; `club` holds its caption, if any.
    var extra: Bool?
    /// Marked as one of the day's best, to go into the highlights.
    var starred: Bool?

    var isClip: Bool { extra == true }
    var isStarred: Bool { starred == true }

    var range: ClosedRange<Double> {
        let whole = shotRange(analysis)
        let from = start ?? whole.lowerBound
        return from...max(from + 0.5, end ?? whole.upperBound)
    }

    var seconds: Double { range.upperBound - range.lowerBound }
}

/// The shots filmed on the current hole, kept on disk so a hole survives the app
/// being closed between shots.
@MainActor
@Observable
final class HoleStore {
    private(set) var shots: [KeptShot] = []

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("hole", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var index: URL { folder.appendingPathComponent("hole.json") }

    init() {
        guard let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([KeptShot].self, from: data) else { return }
        shots = saved.compactMap { shot in
            var shot = shot
            let clip = Self.folder.appendingPathComponent(shot.file)
            guard FileManager.default.fileExists(atPath: clip.path) else { return nil }
            shot.analysis.input = clip
            return shot
        }
    }

    /// The number of the next shot `player` hits on this hole. Each player counts their own.
    func nextShot(for player: UUID?) -> Int { strokes(for: player) + 1 }

    /// How many shots `player` has on this hole so far, going by the last one filmed.
    func strokes(for player: UUID?) -> Int { shots.last { $0.player == player && !$0.isClip }?.shot ?? 0 }

    func has(_ player: UUID) -> Bool { shots.contains { $0.player == player && !$0.isClip } }

    /// Only golf shots: what the score and the shot numbers go by.
    var golfShots: [KeptShot] { shots.filter { !$0.isClip } }

    /// What a kept shot's card says.
    func facts(_ id: UUID) -> ShotFacts? {
        shots.first { $0.id == id }.map { ShotFacts(player: $0.player, shot: $0.shot, club: $0.club, toPin: $0.toPin, shotLength: $0.shotLength) }
    }

    /// Changes a kept shot's player, number, club or distances.
    func update(_ id: UUID, to facts: ShotFacts) {
        guard let index = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[index].player = facts.player
        shots[index].shot = facts.shot ?? shots[index].shot
        // A putt has no flight to draw: its line goes off when the putter is chosen, and can be put back.
        if facts.club == "Putter", shots[index].club != "Putter", shots[index].analysis.traced { shots[index].analysis.lineHidden = true }
        shots[index].club = facts.club
        shots[index].toPin = facts.toPin
        shots[index].shotLength = facts.shotLength
        save()
    }

    /// The number a kept shot takes when it is given to `player`: one after their others.
    func number(for player: UUID?, moving id: UUID) -> Int {
        (shots.last { $0.player == player && $0.id != id && !$0.isClip }?.shot ?? 0) + 1
    }

    /// Seconds kept either side of the shot when a long clip has to be cut down to be stored.
    private static let margin = 15.0
    /// A clip up to this long is kept whole, so its trim can be moved anywhere later.
    private static let wholeUpTo = 60.0

    /// Keeps the shot for the hole video and notes which shot it was. The clip is stored whole
    /// unless it is a long one, so the trim is only ever a choice of what to show and can be
    /// changed from the hole. A long clip is cut down, with a wide margin either side.
    func keep(_ analysis: TraceAnalysis, range: ClosedRange<Double>, details: ShotDetails, whole: Bool = false) async throws {
        let id = UUID().uuidString
        var name = id + ".mov"
        var kept = analysis
        var shown = range
        do {
            // A clip added in a batch has not been looked at yet: if the strike found is the wrong
            // one, the real shot is somewhere else in the clip, so all of it is kept.
            let length = (try? await AVURLAsset(url: analysis.input).load(.duration).seconds) ?? 0
            if whole || length <= Self.wholeUpTo { throw CancellationError() }
            // Never less than the automatic cut, so a trim made too tight can be undone from the hole.
            // A clip with no trace has no automatic cut: what was chosen is kept, with the margin.
            let usual = analysis.traced ? shotRange(analysis) : range
            let from = min(range.lowerBound, usual.lowerBound) - Self.margin, to = max(range.upperBound, usual.upperBound) + Self.margin
            let cut = try await trimClip(analysis, keeping: from...to, to: Self.folder.appendingPathComponent(name))
            kept = cut.analysis
            shown = (range.lowerBound - cut.shift)...(range.upperBound - cut.shift)
            try? FileManager.default.removeItem(at: analysis.input)
        } catch {
            // A clip that cannot be cut is kept whole.
            name = id + "." + (analysis.input.pathExtension.isEmpty ? "mov" : analysis.input.pathExtension)
            let clip = Self.folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: clip)
            try FileManager.default.moveItem(at: analysis.input, to: clip)
            kept.input = clip
        }
        let number = details.overlay.shot ?? nextShot(for: details.playing)
        shots.append(KeptShot(file: name, analysis: kept, shot: number, club: details.overlay.club, toPin: details.overlay.toPin, shotLength: details.overlay.shotLength,
                              start: shown.lowerBound, end: shown.upperBound, player: details.partner(details.playing)?.id))
        save()
        // Ready for the next one: the number moves on, the club and distances no longer apply.
        var next = details.overlay
        next.shot = number + 1
        next.club = ""
        next.toPin = nil
        next.shotLength = nil
        details.overlay = next
    }

    /// Puts a clip that is not a golf shot into the hole, after the shots so far. It is kept
    /// whole and shown whole until it is trimmed.
    func keepClip(_ analysis: TraceAnalysis) async throws {
        let seconds = (try? await AVURLAsset(url: analysis.input).load(.duration).seconds) ?? 0
        let name = UUID().uuidString + "." + (analysis.input.pathExtension.isEmpty ? "mov" : analysis.input.pathExtension)
        let clip = Self.folder.appendingPathComponent(name)
        try FileManager.default.moveItem(at: analysis.input, to: clip)
        var kept = analysis
        kept.input = clip
        let length = max(0.5, seconds.isFinite ? seconds : 0)
        shots.append(KeptShot(file: name, analysis: kept, shot: 0, club: "", start: 0, end: length, extra: true))
        save()
    }

    /// A clip's caption, shown on it in the video. Empty for none.
    func caption(_ shot: KeptShot, _ text: String) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        shots[index].club = text.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    func star(_ shot: KeptShot, _ on: Bool) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        shots[index].starred = on ? true : nil
        save()
    }

    /// Puts the line on a kept shot, or takes it off. Only a traced shot has one to show.
    func showLine(_ shot: KeptShot, _ on: Bool) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }), shots[index].analysis.traced else { return }
        shots[index].analysis.lineHidden = on ? nil : true
        save()
    }

    /// Shows the landing spot enlarged in the video as the ball comes down, or stops showing it.
    func zoomLanding(_ shot: KeptShot, _ on: Bool) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        shots[index].analysis.landingZoom = on ? true : nil
        save()
    }

    /// Puts a line drawn by hand on a kept shot, and moves the cut to sit around it.
    func redraw(_ shot: KeptShot, as analysis: TraceAnalysis, length: Double) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        var analysis = analysis
        analysis.landingZoom = shots[index].analysis.landingZoom
        shots[index].analysis = analysis
        let around = shotRange(analysis)
        let from = min(around.lowerBound, max(0, length - 0.5))
        shots[index].start = from
        shots[index].end = max(from + 0.5, min(around.upperBound, length))
        save()
    }

    /// Swaps a kept shot's clip for another one. The shot keeps its place, number, club and distances.
    func replace(_ shot: KeptShot, with analysis: TraceAnalysis) throws {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        let name = UUID().uuidString + "." + (analysis.input.pathExtension.isEmpty ? "mov" : analysis.input.pathExtension)
        let clip = Self.folder.appendingPathComponent(name)
        try FileManager.default.moveItem(at: analysis.input, to: clip)
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(shots[index].file))
        var kept = analysis
        kept.input = clip
        if shots[index].club == "Putter", kept.traced { kept.lineHidden = true }
        let around = shotRange(kept)
        shots[index].file = name
        shots[index].analysis = kept
        shots[index].start = around.lowerBound
        shots[index].end = around.upperBound
        save()
    }

    /// Changes which part of a kept shot goes into the video.
    func trim(_ shot: KeptShot, to range: ClosedRange<Double>) {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return }
        shots[index].start = range.lowerBound
        shots[index].end = range.upperBound
        save()
    }

    /// Puts shots in a different order. Each player's shot numbers stay where they were, so
    /// a player's clip moved above their others becomes their first shot; club and distance
    /// travel with the clip.
    func move(from source: IndexSet, to destination: Int) {
        var numbers: [UUID?: [Int]] = [:]
        for shot in shots where !shot.isClip { numbers[shot.player, default: []].append(shot.shot) }
        var order = shots
        let moving = source.map { order[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { order.remove(at: index) }
        order.insert(contentsOf: moving, at: destination - before)
        var used: [UUID?: Int] = [:]
        for index in order.indices where !order[index].isClip {
            let who = order[index].player, nth = used[who, default: 0]
            if let number = numbers[who]?[nth] { order[index].shot = number }
            used[who] = nth + 1
        }
        shots = order
        save()
    }

    func remove(_ shot: KeptShot) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(shot.file))
        shots.removeAll { $0.id == shot.id }
        save()
    }

    func clear() {
        for shot in shots { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(shot.file)) }
        shots = []
        save()
    }

    /// The shots as the film maker wants them, each with the hole's details, its own
    /// shot card, and the name, score and line colour of whoever hit it.
    func filmShots(details: ShotDetails) -> [FilmShot] {
        shots.map { kept in
            var overlay = details.overlay(for: kept.player)
            if kept.isClip {
                // The hole's bar stays, so the video reads as one; the card carries the caption, or nothing.
                overlay.shot = nil
                overlay.club = kept.club
                overlay.toPin = nil
                overlay.shotLength = nil
                overlay.countUp = nil
                return FilmShot(analysis: kept.analysis, range: kept.range, overlay: overlay, colour: details.colour(kept.player))
            }
            overlay.shot = kept.shot
            overlay.club = kept.club
            overlay.toPin = kept.toPin
            overlay.shotLength = kept.shotLength
            return FilmShot(analysis: kept.analysis, range: kept.range, overlay: overlay, colour: details.colour(kept.player))
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(shots) { try? data.write(to: Self.index, options: .atomic) }
    }
}

extension ShotOverlay {
    /// "+2", "E" or "−1".
    static func scoreText(_ score: Int) -> String {
        score == 0 ? "E" : score > 0 ? "+\(score)" : "\u{2212}\(-score)"
    }

    /// The card that closes the hole video, for a hole that took `strokes`.
    func endCard(strokes: Int) -> FilmEndCard {
        var card = FilmEndCard()
        var heading: [String] = []
        if let hole { heading.append("Hole \(hole)") }
        if let par { heading.append("Par \(par)") }
        card.heading = heading.joined(separator: " \u{00B7} ")
        let count = strokes == 1 ? "1 shot" : "\(strokes) shots"
        if let par {
            card.title = holeResultName(strokes: strokes, par: par)
            card.detail = count
            if let score = scoreToPar {
                var total = Self.scoreText(score + strokes - par)
                if let played = through.map({ $0 + 1 }) ?? hole { total += " through \(played)" }
                card.total = total
            }
        } else {
            card.title = count
        }
        card.watermark = watermark
        return card
    }

    /// The details as they stand on the next tee, after a hole that took `strokes`.
    func advanced(strokes: Int) -> ShotOverlay {
        var next = self
        if let par, let score = scoreToPar { next.scoreToPar = score + strokes - par }
        if let through { next.through = min(18, through + 1) }
        if let hole { next.hole = hole < 18 ? hole + 1 : hole }
        next.par = nil
        next.holeLength = nil
        next.shot = 1
        next.club = ""
        next.toPin = nil
        next.shotLength = nil
        return next
    }
}
