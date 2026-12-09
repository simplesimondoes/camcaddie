import AVFoundation
import CamTraceKit
import Observation
import SwiftUI

/// A finished hole video, kept so the holes of a round can be joined into one film.
struct HoleFilm: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Which hole it shows, when the video said.
    var hole: Int?
    /// Name of the video inside the round folder. The folder's path changes between launches.
    var file: String
    var seconds: Double
    var made: Date
}

/// The hole videos made so far, on disk, so a round can be put together over an
/// evening rather than in one sitting.
@MainActor
@Observable
final class ReelStore {
    private(set) var films: [HoleFilm] = []

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("round", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var index: URL { folder.appendingPathComponent("round.json") }

    init() {
        guard let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([HoleFilm].self, from: data) else { return }
        films = saved.filter { FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.file).path) }
    }

    func url(_ film: HoleFilm) -> URL { Self.folder.appendingPathComponent(film.file) }

    func has(hole: Int) -> Bool { films.contains { $0.hole == hole } }

    /// "3 holes", as a row's value.
    var summary: String { films.count == 1 ? "1 hole" : "\(films.count) holes" }

    /// Keeps a copy of a hole video. A hole has one video: making it again replaces the
    /// earlier one, found by its hole number or, for a video with none, by `earlier`.
    @discardableResult
    func keep(_ video: URL, hole: Int?, replacing earlier: UUID? = nil) async -> UUID? {
        let name = UUID().uuidString + ".mp4"
        let copy = Self.folder.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: video, to: copy) } catch { return nil }
        let seconds = (try? await AVURLAsset(url: copy).load(.duration).seconds) ?? 0
        for old in films where (hole != nil && old.hole == hole) || old.id == earlier {
            try? FileManager.default.removeItem(at: url(old))
        }
        films.removeAll { (hole != nil && $0.hole == hole) || $0.id == earlier }
        let film = HoleFilm(hole: hole, file: name, seconds: seconds.isFinite ? seconds : 0, made: Date())
        films.append(film)
        save()
        return film.id
    }

    func remove(_ film: HoleFilm) {
        try? FileManager.default.removeItem(at: url(film))
        films.removeAll { $0.id == film.id }
        save()
    }

    func clear() {
        for film in films { try? FileManager.default.removeItem(at: url(film)) }
        films = []
        save()
    }

    /// The holes in the order they were played: the linked round's, which may start on
    /// the tenth, or else by number. Videos with no hole number go last, oldest first.
    func ordered(by round: SonnaRound?) -> [HoleFilm] {
        let order = round?.order.map(\.number) ?? []
        func place(_ film: HoleFilm) -> (Int, Int, Date) {
            guard let hole = film.hole else { return (2, 0, film.made) }
            if let at = order.firstIndex(of: hole) { return (0, at, film.made) }
            return (1, hole, film.made)
        }
        return films.sorted { place($0) < place($1) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(films) { try? data.write(to: Self.index, options: .atomic) }
    }
}

/// The round video: the hole videos kept so far, and the button that joins them.
struct ReelView: View {
    let reel: ReelStore
    var round: SonnaRound?
    let details: ShotDetails
    /// True on the Videos tab, where there is nothing to close.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var joining = false
    @State private var made: URL?
    @State private var shared: SharedClip?
    @State private var failed = false
    @State private var clearing = false

    private var films: [HoleFilm] { reel.ordered(by: round) }

    /// The round's scorecard, which closes the video when a round with scores is linked.
    private var scorecard: RoundCard? { round.flatMap { details.roundCard($0) } }

    private var length: String {
        let seconds = Int((films.reduce(0) { $0 + $1.seconds } + (scorecard?.seconds ?? 0)).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Round video").sonnaLabel()
                Spacer()
                if !embedded {
                    Button("Done") { dismiss() }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.ink)
                        .frame(height: 44)
                        .disabled(joining)
                }
            }
            .frame(minHeight: 44)
            .padding(.top, 12)
            Text(films.isEmpty ? "No holes yet" : films.count == 1 ? "1 hole ready" : "\(films.count) holes ready").sonnaDisplay()
                .padding(.top, 4)
            Text(films.isEmpty
                 ? "Finish a hole and its video is kept here, ready to be joined into one video of the round."
                 : scorecard == nil
                 ? "Every hole video you make is kept here. Join them into one video of the round, \(length) long."
                 : "Every hole video you make is kept here. Join them into one video of the round, \(length) long, closing on the scorecard from Sonna Golf.")
                .sonnaBody()
                .padding(.top, 10)

            ScrollView {
                VStack(spacing: 0) {
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    ForEach(films) { film in row(film) }
                }
                .padding(.top, 22)
            }
            .scrollBounceBehavior(.basedOnSize)

            if !films.isEmpty {
                if let made {
                    Button { shared = SharedClip(url: made) } label: {
                        Label("Share or save", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SonnaButtonStyle())
                } else {
                    Button(action: join) {
                        if joining {
                            HStack(spacing: 10) {
                                ProgressView().tint(Sonna.paper)
                                Text("Joining the holes")
                            }
                        } else {
                            Label("Make the round video", systemImage: "film.stack")
                        }
                    }
                    .buttonStyle(SonnaButtonStyle())
                    .disabled(joining)
                }
                Button("Start a new round") { clearing = true }
                    .buttonStyle(SonnaButtonStyle(variant: .quiet))
                    .disabled(joining)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .interactiveDismissDisabled(joining)
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
        .alert("The round video could not be made", isPresented: $failed) { Button("OK", role: .cancel) {} }
        .confirmationDialog("Remove the hole videos kept here? Videos you have already saved or shared stay where they are.",
                            isPresented: $clearing, titleVisibility: .visible) {
            Button(films.count == 1 ? "Remove 1 hole video" : "Remove \(films.count) hole videos", role: .destructive) {
                reel.clear()
                made = nil
            }
            Button("Keep them", role: .cancel) {}
        }
    }

    private func row(_ film: HoleFilm) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(film.hole.map(String.init) ?? "\u{2013}")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Sonna.signalInk)
                    .frame(width: 28, height: 28)
                    .background(Sonna.signal, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(film.hole.map { "Hole \($0)" } ?? "A hole")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.ink)
                    Text(String(format: "%.0f s", film.seconds))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                }
                Spacer()
                Button {
                    reel.remove(film)
                    made = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Sonna.inkMute)
                        .frame(width: 44, height: 44)
                }
                .disabled(joining)
                .accessibilityLabel(film.hole.map { "Remove hole \($0)" } ?? "Remove this hole")
            }
            .frame(minHeight: 56)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func join() {
        joining = true
        let parts = films.map { reel.url($0) }
        let url = TraceModel.exportURL("round-video")
        let card = scorecard
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try await joinFilms(parts, scorecard: card, to: url) }.value
                made = url
                shared = SharedClip(url: url)
            } catch {
                failed = true
            }
            joining = false
        }
    }
}
