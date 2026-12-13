import AVFoundation
import AVKit
import Observation
import SwiftUI

/// A finished video kept on the phone: a single shot saved on its own, or a round video
/// once it has been made. Hole videos live in `ReelStore`, as the parts of the round.
struct SavedVideo: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case shot, round, highlights }
    var id = UUID()
    var kind: Kind
    var file: String
    var title: String
    var detail: String
    var seconds: Double
    var made: Date
}

/// Shots and round videos the player made, newest first. Kept in Documents, so they
/// survive the app being closed and are only gone when the player removes them.
@MainActor
@Observable
final class LibraryStore {
    private(set) var videos: [SavedVideo] = []

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("library", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var index: URL { folder.appendingPathComponent("library.json") }

    init() {
        guard let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([SavedVideo].self, from: data) else { return }
        videos = saved.filter { FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.file).path) }
    }

    func url(_ video: SavedVideo) -> URL { Self.folder.appendingPathComponent(video.file) }

    /// Keeps a copy of a finished video. The original stays where it is, for the share sheet.
    @discardableResult
    func keep(_ video: URL, kind: SavedVideo.Kind, title: String, detail: String) async -> SavedVideo? {
        let name = UUID().uuidString + "." + (video.pathExtension.isEmpty ? "mp4" : video.pathExtension)
        let copy = Self.folder.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: video, to: copy) } catch { return nil }
        let seconds = (try? await AVURLAsset(url: copy).load(.duration).seconds) ?? 0
        let saved = SavedVideo(kind: kind, file: name, title: title, detail: detail, seconds: seconds.isFinite ? seconds : 0, made: Date())
        videos.insert(saved, at: 0)
        save()
        return saved
    }

    func remove(_ video: SavedVideo) {
        try? FileManager.default.removeItem(at: url(video))
        videos.removeAll { $0.id == video.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(videos) { try? data.write(to: Self.index, options: .atomic) }
    }
}

/// Everything the player has made, in one list: shots, holes and rounds. Tap one to
/// watch it, and share or save it from there.
struct LibraryView: View {
    let library: LibraryStore
    let reel: ReelStore
    let round: SonnaRound?
    let details: ShotDetails
    /// In the tab bar rather than a sheet: nothing to close.
    var docked = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Access.self) private var access
    @State private var filter = Filter.all
    @State private var watching: Watching?
    @State private var making = false
    @State private var selling: PaywallView.Reason?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", shots = "Shots", holes = "Holes", rounds = "Rounds"
        var id: Self { self }
    }

    /// One row of the list, whatever kind of video it is.
    private struct Item: Identifiable {
        let id: String
        let url: URL
        let title: String
        let detail: String
        let made: Date
        let isRound: Bool
        let remove: () -> Void
    }

    private var items: [Item] {
        var all: [Item] = []
        if filter == .all || filter == .holes {
            // Clips added to the round are only parts of the round video, not videos of their own.
            for film in reel.ordered(by: round) where !film.isClip {
                all.append(Item(id: film.id.uuidString, url: reel.url(film),
                                title: film.hole.map { "Hole \($0)" } ?? "A hole",
                                detail: Self.length(film.seconds) + (film.stills.map { $0.count == 1 ? " \u{00B7} 1 shot" : " \u{00B7} \($0.count) shots" } ?? ""),
                                made: film.made, isRound: false) { reel.remove(film) })
            }
        }
        for video in library.videos where filter == .all || (filter == .shots && video.kind == .shot) || (filter == .rounds && video.kind != .shot) {
            all.append(Item(id: video.id.uuidString, url: library.url(video), title: video.title,
                            detail: [video.detail, Self.length(video.seconds)].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "),
                            made: video.made, isRound: video.kind != .shot) { library.remove(video) })
        }
        return all.sorted { $0.made > $1.made }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    ProChip()
                }
                .padding(.top, 8)

                List {
                    if (filter == .all || filter == .rounds), !reel.films.isEmpty {
                        roundMaker
                            .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                    }
                    ForEach(items) { item in
                        Button { watching = Watching(url: item.url, title: item.title, isRound: item.isRound) } label: {
                            row(item)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                        .swipeActions {
                            Button("Remove", role: .destructive) { item.remove() }
                        }
                    }
                    if items.isEmpty && reel.films.isEmpty {
                        empty
                            .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .padding(.top, 12)
            }
            .padding(.horizontal, 20)
            .background(Sonna.paper.ignoresSafeArea())
            .navigationTitle("Videos")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !docked {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold) }
                }
            }
            .navigationDestination(isPresented: $making) {
                ReelView(reel: reel, round: round, details: details, library: library, embedded: true)
            }
            .fullScreenCover(item: $watching) { video in
                Watch(url: video.url, locked: video.isRound && !access.unlocked) { selling = .roundVideo }
            }
            .sheet(item: $selling) { reason in PaywallView(reason: reason) }
        }
        .tint(Sonna.ink)
    }

    /// The holes so far, ready to be joined: free to make and watch, Pro or a pass to keep.
    private var roundMaker: some View {
        Button { making = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(reel.summary + " ready").font(.sonna(17, .bold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.sonna(13, .bold))
                }
                Text(access.unlocked
                     ? "Join them into the round video."
                     : "Join them into the round video and watch it free. Saving it takes Tracer Pro or a Round Pass.")
                    .font(.sonna(14, .medium))
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Sonna.signalInk)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Sonna.signal, in: RoundedRectangle(cornerRadius: 16))
            .padding(.bottom, 12)
        }
        .buttonStyle(.plain)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(filter == .rounds ? "No round videos yet" : filter == .holes ? "No hole videos yet" : "Nothing saved yet").font(.sonna(20, .bold)).foregroundStyle(Sonna.ink)
            Text(filter == .rounds
                 ? "Finish a few holes and join them here into one video of the round."
                 : filter == .holes
                 ? "Add shots to a hole and finish it: the hole video is kept here."
                 : "Some shots deserve a replay. Trace one and save it, and it is kept here to watch and share again.")
                .sonnaBody()
        }
        .padding(.top, 24)
    }

    private func row(_ item: Item) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                VideoThumb(url: item.url)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.sonna(15, .bold)).foregroundStyle(Sonna.ink).lineLimit(1)
                    Text(item.detail).font(.sonna(13, .medium)).foregroundStyle(Sonna.inkMute).lineLimit(1)
                    Text(item.made, format: .dateTime.day().month().hour().minute()).font(.sonna(12, .medium)).foregroundStyle(Sonna.inkMute)
                }
                Spacer()
                if item.isRound && !access.unlocked {
                    Text("Pro to save").font(.sonna(11, .heavy)).foregroundStyle(Sonna.signalInk)
                        .padding(.horizontal, 8).frame(height: 22).background(Sonna.signal, in: Capsule())
                }
                Image(systemName: "play.circle.fill").font(.sonna(26)).foregroundStyle(Sonna.ink)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    static func length(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s < 60 ? "\(s) s" : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct Watching: Identifiable {
    let id = UUID()
    let url: URL
    var title = ""
    var isRound = false
}

/// A first frame of a video, small, for a list.
struct VideoThumb: View {
    let url: URL
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            Sonna.paperSoft
            if let picture { Image(uiImage: picture).resizable().scaledToFill() }
        }
        .frame(width: 54, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: url) {
            let still = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            still.appliesPreferredTrackTransform = true
            still.maximumSize = CGSize(width: 240, height: 240)
            if let frame = try? await still.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image {
                picture = UIImage(cgImage: frame)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The Tracer Pro chip: "Get Pro" to buy it, a tick once it is on.
struct ProChip: View {
    @Environment(Access.self) private var access
    @State private var selling = false

    var body: some View {
        Button { selling = true } label: {
            HStack(spacing: 5) {
                Image(systemName: access.isPro ? "checkmark.seal.fill" : "sparkles")
                Text(access.isPro ? "Pro" : "Get Pro")
            }
            .font(.sonna(13, .heavy))
            .foregroundStyle(Sonna.signalInk)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Sonna.signal, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(access.isPro ? "Tracer Pro is on" : "Get Tracer Pro")
        .sheet(isPresented: $selling) { PaywallView(reason: .browse) }
    }
}

/// A video full screen, with a button to share or save it. A round video without Pro or
/// its pass plays the same, and its button offers them instead.
struct Watch: View {
    let url: URL
    var locked = false
    var unlock: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var shared: SharedClip?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.sonna(16, .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.5), in: Circle())
                }
                .accessibilityLabel("Close")
                Spacer()
                Button {
                    if locked {
                        dismiss()
                        unlock()
                    } else {
                        shared = SharedClip(url: url)
                    }
                } label: {
                    Label(locked ? "Save it" : "Share or save", systemImage: locked ? "lock.open" : "square.and.arrow.up")
                        .font(.sonna(15, .bold))
                        .foregroundStyle(Sonna.signalInk)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Sonna.signal, in: Capsule())
                }
            }
            .padding(16)
        }
        .onAppear {
            let made = AVPlayer(url: url)
            player = made
            made.play()
        }
        .onDisappear { player?.pause() }
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
    }
}
