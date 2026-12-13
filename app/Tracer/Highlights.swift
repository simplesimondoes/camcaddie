import AVFoundation
import CamTraceKit
import Foundation
import Observation
import SwiftUI

/// A starred shot, kept for the highlights: its own copy of the clip, the part shown, and
/// the cards it had when it was starred, so it still reads right after its hole is over.
struct Highlight: Codable, Identifiable {
    var id = UUID()
    /// The hole shot it was taken from, so starring the same shot twice keeps one copy.
    var source: UUID?
    var file: String
    var analysis: TraceAnalysis
    var start: Double
    var end: Double
    var overlay: ShotOverlay?
    var colour: Int
    var title: String
    var detail: String
    var made: Date

    var range: ClosedRange<Double> { start...max(start + 0.5, end) }
    var seconds: Double { range.upperBound - range.lowerBound }
    var film: FilmShot { FilmShot(analysis: analysis, range: range, overlay: overlay, colour: colour) }

    /// The same clip in the shape the hole's rows and trim screen take.
    var asKept: KeptShot {
        KeptShot(file: file, analysis: analysis, shot: overlay?.shot ?? 0, club: title, start: start, end: end, extra: overlay?.shot == nil ? true : nil)
    }
}

/// The best shots of the day, from single shots and holes alike, ready to be joined into
/// one short video: the one that actually gets posted.
@MainActor
@Observable
final class HighlightStore {
    private(set) var items: [Highlight] = []

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("highlights", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var index: URL { folder.appendingPathComponent("highlights.json") }

    init() {
        guard let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([Highlight].self, from: data) else { return }
        items = saved.compactMap { item in
            var item = item
            let clip = Self.folder.appendingPathComponent(item.file)
            guard FileManager.default.fileExists(atPath: clip.path) else { return nil }
            item.analysis.input = clip
            return item
        }
    }

    var seconds: Double { items.reduce(0) { $0 + $1.seconds } }

    func has(source: UUID) -> Bool { items.contains { $0.source == source } }

    /// Keeps a copy of the shot's clip. A long clip is cut down to the part shown, with a
    /// little either side so the trim can still move.
    func keep(_ film: FilmShot, title: String, detail: String, source: UUID? = nil) async {
        if let source, let old = items.first(where: { $0.source == source }) { remove(old) }
        let base = UUID().uuidString
        var analysis = film.analysis, range = film.range
        let length = (try? await AVURLAsset(url: analysis.input).load(.duration).seconds) ?? 0
        var name = base + "." + (analysis.input.pathExtension.isEmpty ? "mov" : analysis.input.pathExtension)
        if length > 30, let cut = try? await trimClip(analysis, keeping: max(0, range.lowerBound - 2)...min(length, range.upperBound + 2),
                                                       to: Self.folder.appendingPathComponent(base + ".mov")) {
            name = base + ".mov"
            analysis = cut.analysis
            range = (range.lowerBound - cut.shift)...(range.upperBound - cut.shift)
        } else {
            let copy = Self.folder.appendingPathComponent(name)
            guard (try? FileManager.default.copyItem(at: analysis.input, to: copy)) != nil else { return }
            analysis.input = copy
        }
        items.append(Highlight(source: source, file: name, analysis: analysis, start: range.lowerBound, end: range.upperBound,
                               overlay: film.overlay, colour: film.colour, title: title, detail: detail, made: Date()))
        save()
    }

    func remove(_ item: Highlight) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(item.file))
        items.removeAll { $0.id == item.id }
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func trim(_ id: UUID, to range: ClosedRange<Double>, line: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].start = range.lowerBound
        items[index].end = range.upperBound
        if items[index].analysis.traced { items[index].analysis.lineHidden = line ? nil : true }
        save()
    }

    func clear() {
        for item in items { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(item.file)) }
        items = []
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: Self.index, options: .atomic) }
    }
}

extension HighlightStore {
    /// Copies the starred shots of a hole that is about to be cleared, with their cards as
    /// they are now. The cards are read at once; the copying finishes when the task does.
    @discardableResult
    func take(from hole: HoleStore, details: ShotDetails) -> Task<Void, Never> {
        let place = details.overlay.hole.map { "Hole \($0)" } ?? details.overlay.course
        let starred = zip(hole.shots, hole.filmShots(details: details)).filter { $0.0.isStarred }.map { shot, film in
            (film, shot.club.isEmpty ? (shot.isClip ? "Clip" : "Shot \(shot.shot)") : shot.club, shot.id)
        }
        return Task {
            for (film, title, id) in starred { await keep(film, title: title, detail: place, source: id) }
        }
    }
}

/// The highlights: every starred shot in order, to trim, reorder and join into one video.
struct HighlightsView: View {
    let highlights: HighlightStore
    let hole: HoleStore
    let details: ShotDetails
    let library: LibraryStore
    @Environment(Access.self) private var access
    @State private var trimming: Highlight?
    @State private var progress: Double?
    @State private var made: URL?
    @State private var shared: SharedClip?
    @State private var watching: SharedClip?
    @State private var selling: PaywallView.Reason?
    @State private var failed = false
    @State private var clearing = false

    /// Starred shots of the hole still being filmed: they join the highlights when it is finished.
    private var pending: [(KeptShot, FilmShot)] {
        Array(zip(hole.shots, hole.filmShots(details: details))).filter { $0.0.isStarred && !highlights.has(source: $0.0.id) }
    }

    private var total: Double { highlights.seconds + pending.reduce(0) { $0 + $1.0.seconds } }
    private var count: Int { highlights.items.count + pending.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(count == 0 ? "No highlights yet" : count == 1 ? "1 shot, \(Self.clock(total))" : "\(count) shots, \(Self.clock(total))").sonnaDisplay()
                .padding(.top, 4)
            Text(count == 0
                 ? "Tap the star on a shot you are proud of, on its own or in a hole. They gather here for one short video, made for Reels and TikTok."
                 : "Hold a shot and drag it to change the order. Keep it short: the best few land hardest.")
                .sonnaBody()
                .padding(.top, 10)

            List {
                Rectangle().fill(Sonna.line).frame(height: 1)
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                ForEach(highlights.items) { item in
                    row(item.asKept, title: item.title, detail: item.detail, colour: item.colour) {
                        Button { trimming = item } label: { icon("scissors") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Trim \(item.title)")
                        Button { highlights.remove(item); made = nil } label: { icon("star.slash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Take \(item.title) out of the highlights")
                    }
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                }
                .onMove { highlights.move(from: $0, to: $1); made = nil }
                ForEach(pending, id: \.0.id) { shot, _ in
                    row(shot, title: shot.club.isEmpty ? (shot.isClip ? "Clip" : "Shot \(shot.shot)") : shot.club,
                        detail: (details.overlay.hole.map { "Hole \($0)" } ?? "This hole") + ", still being filmed",
                        colour: details.colour(shot.player)) {
                        Button { hole.star(shot, false); made = nil } label: { icon("star.slash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Take this shot out of the highlights")
                    }
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollBounceBehavior(.basedOnSize)
            .padding(.top, 18)

            if count > 0 {
                if !access.unlocked {
                    Text("Free to make and watch here. Saving or sharing it takes Tracer Pro or a Round Pass.")
                        .font(.sonna(13, .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10)
                }
                if let made {
                    HStack(spacing: 8) {
                        Button { watching = SharedClip(url: made) } label: { Label("Watch", systemImage: "play.fill") }
                            .buttonStyle(SonnaButtonStyle(variant: .soft))
                        Button {
                            if access.unlocked { shared = SharedClip(url: made) } else { selling = .roundVideo }
                        } label: {
                            Label(access.unlocked ? "Share or save" : "Save it", systemImage: access.unlocked ? "square.and.arrow.up" : "lock.open")
                        }
                        .buttonStyle(SonnaButtonStyle(variant: access.unlocked ? .primary : .signal))
                    }
                } else {
                    Button(action: make) {
                        if let progress {
                            HStack(spacing: 10) {
                                ProgressView().tint(Sonna.signalInk)
                                Text("Making the highlights \(Int(progress * 100))%").monospacedDigit()
                            }
                        } else {
                            Label("Make the highlights", systemImage: "sparkles")
                        }
                    }
                    .buttonStyle(SonnaButtonStyle(variant: .signal))
                    .disabled(progress != nil)
                }
                if !highlights.items.isEmpty {
                    Button("Clear the highlights") { clearing = true }
                        .buttonStyle(SonnaButtonStyle(variant: .quiet))
                        .disabled(progress != nil)
                        .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .navigationTitle("Highlights")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $trimming) { item in
            TrimShotView(shot: item.asKept, colour: item.colour) { range, line in
                highlights.trim(item.id, to: range, line: line)
                made = nil
                trimming = nil
            } cancel: {
                trimming = nil
            }
        }
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
        .sheet(item: $selling) { reason in PaywallView(reason: reason) }
        .fullScreenCover(item: $watching) { clip in
            Watch(url: clip.url, locked: !access.unlocked) { selling = .roundVideo }
        }
        .alert("The highlights could not be made", isPresented: $failed) { Button("OK", role: .cancel) {} }
        .confirmationDialog("Clear the highlights?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear \(highlights.items.count == 1 ? "1 shot" : "\(highlights.items.count) shots")", role: .destructive) {
                highlights.clear()
                made = nil
            }
        } message: {
            Text("Highlights videos you already made stay in Videos.")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.sonna(15, .semibold))
            .foregroundStyle(Sonna.inkMute)
            .frame(width: 40, height: 44)
    }

    private func row<Actions: View>(_ shot: KeptShot, title: String, detail: String, colour: Int, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ShotThumbnail(shot: shot, colour: colour)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.sonna(15, .bold)).foregroundStyle(Sonna.ink).lineLimit(1)
                    Text([detail, String(format: "%.1f s", shot.seconds)].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                        .font(.sonna(13, .medium)).foregroundStyle(Sonna.inkMute).lineLimit(2)
                }
                Spacer(minLength: 0)
                actions()
            }
            .padding(.vertical, 8)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func make() {
        let films = highlights.items.map(\.film) + pending.map(\.1)
        guard !films.isEmpty else { return }
        progress = 0
        let url = TraceModel.exportURL("highlights")
        let n = films.count
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportFilm(films, to: url) { done in
                        Task { @MainActor in if progress != nil { progress = max(progress ?? 0, done) } }
                    }
                }.value
                await library.keep(url, kind: .highlights, title: "Highlights", detail: n == 1 ? "1 shot" : "\(n) shots")
                made = url
                if access.unlocked { shared = SharedClip(url: url) } else { watching = SharedClip(url: url) }
            } catch {
                failed = true
            }
            progress = nil
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
