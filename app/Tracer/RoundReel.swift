import AVFoundation
import AVKit
import CamTraceKit
import ImageIO
import Observation
import PhotosUI
import SwiftUI
import UIKit

/// A finished hole video, kept so the holes of a round can be joined into one film.
struct HoleFilm: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Which hole it shows, when the video said.
    var hole: Int?
    /// Name of the video inside the round folder. The folder's path changes between launches.
    var file: String
    var seconds: Double
    var made: Date
    /// One picture of each shot, inside the round folder: the moment after the ball lands,
    /// with its line and no cards. Missing for a video made before stills were kept.
    var stills: [String]?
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
    func keep(_ video: URL, hole: Int?, replacing earlier: UUID? = nil, stills: URL? = nil) async -> UUID? {
        let base = UUID().uuidString
        let name = base + ".mp4"
        let copy = Self.folder.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: video, to: copy) } catch { return nil }
        let seconds = (try? await AVURLAsset(url: copy).load(.duration).seconds) ?? 0
        // The stills the export left, moved in beside the video, in shot order.
        var kept: [String] = []
        if let stills {
            for n in 1...99 {
                let from = stills.appendingPathComponent("shot-\(n).jpg")
                guard FileManager.default.fileExists(atPath: from.path) else { break }
                let still = "\(base)-shot-\(n).jpg"
                if (try? FileManager.default.moveItem(at: from, to: Self.folder.appendingPathComponent(still))) != nil { kept.append(still) }
            }
            try? FileManager.default.removeItem(at: stills)
        }
        for old in films where (hole != nil && old.hole == hole) || old.id == earlier { delete(old) }
        films.removeAll { (hole != nil && $0.hole == hole) || $0.id == earlier }
        let film = HoleFilm(hole: hole, file: name, seconds: seconds.isFinite ? seconds : 0, made: Date(), stills: kept)
        films.append(film)
        save()
        return film.id
    }

    func remove(_ film: HoleFilm) {
        delete(film)
        films.removeAll { $0.id == film.id }
        save()
    }

    func clear() {
        for film in films { delete(film) }
        films = []
        background = nil
        roundID = UUID().uuidString
        save()
    }

    /// Names the round being put together, so a Round Pass bought for it opens this round
    /// and no other. Starting a new round gives a new one.
    private(set) var roundID: String = {
        if let saved = UserDefaults.standard.string(forKey: "roundID") { return saved }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: "roundID")
        return made
    }() {
        didSet { UserDefaults.standard.set(roundID, forKey: "roundID") }
    }

    /// A hole video's file and its stills. A background taken from one of them goes too.
    private func delete(_ film: HoleFilm) {
        try? FileManager.default.removeItem(at: url(film))
        for still in film.stills ?? [] {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(still))
            if background == still { background = nil }
        }
    }

    // MARK: The picture behind the scorecard

    /// A still of a shot, as the background picker offers it.
    struct Still: Identifiable, Hashable {
        var file: String
        var hole: Int?
        var shot: Int
        var id: String { file }
    }

    /// Every still kept, hole by hole in the order played.
    func stills(by round: SonnaRound?) -> [Still] {
        ordered(by: round).flatMap { film in
            (film.stills ?? []).enumerated().map { Still(file: $1, hole: film.hole, shot: $0 + 1) }
        }
    }

    func stillURL(_ file: String) -> URL { Self.folder.appendingPathComponent(file) }

    /// The picture behind the scorecard: a file in the round folder, a shot's still or a
    /// photo the player chose. None means the plain Sonna green.
    private(set) var background: String? = UserDefaults.standard.string(forKey: "roundBackground") {
        didSet {
            UserDefaults.standard.set(background, forKey: "roundBackground")
            if let oldValue, oldValue.hasPrefix("photo-"), oldValue != background {
                try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(oldValue))
            }
        }
    }

    var backgroundURL: URL? {
        guard let background else { return nil }
        let url = Self.folder.appendingPathComponent(background)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var backgroundIsPhoto: Bool { background?.hasPrefix("photo-") == true && backgroundURL != nil }

    func useStill(_ still: Still?) { background = still?.file }

    /// Keeps a photo from the library as the background. Nothing changes if it cannot be read.
    func usePhoto(_ data: Data) {
        guard let picture = UIImage(data: data), let jpeg = picture.jpegData(compressionQuality: 0.88) else { return }
        let name = "photo-\(UUID().uuidString).jpg"
        guard (try? jpeg.write(to: Self.folder.appendingPathComponent(name))) != nil else { return }
        background = name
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
    @Environment(Access.self) private var access
    @State private var joining = false
    @State private var selling: PaywallView.Reason?
    @State private var watching: SharedClip?
    @State private var made: URL?
    @State private var shared: SharedClip?
    @State private var failed = false
    @State private var clearing = false
    @State private var choosingBackground = false
    /// The shape of the round video, from its first hole, so the preview has it too.
    @State private var frameSize = CGSize(width: 1080, height: 1920)
    @State private var preview: UIImage?

    private var films: [HoleFilm] { reel.ordered(by: round) }

    /// The round's scorecard, which closes the video when a round with scores is linked.
    private var scorecard: RoundCard? {
        guard let round, var card = details.roundCard(round) else { return nil }
        card.background = reel.backgroundURL?.path
        return card
    }

    private var length: String {
        let ending = scorecard.map { $0.seconds + ($0.standingsSeconds ?? 3) } ?? 0
        let seconds = Int((films.reduce(0) { $0 + $1.seconds } + ending).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Round video").sonnaLabel()
                Spacer()
                if embedded { proButton }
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
                 : "Every hole video you make is kept here. Join them into one video of the round, \(length) long, closing on the standings and the scorecard from Sonna Golf.")
                .sonnaBody()
                .padding(.top, 10)

            ScrollView {
                VStack(spacing: 0) {
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    ForEach(films) { film in row(film) }
                    if scorecard != nil && !films.isEmpty { ending }
                }
                .padding(.top, 22)
            }
            .scrollBounceBehavior(.basedOnSize)

            if !films.isEmpty {
                if !access.unlocked {
                    Text(made == nil
                         ? "Free to make and watch here. Saving or sharing it takes Tracer Pro or a Round Pass."
                         : "Watch it as often as you like. Saving or sharing it takes Tracer Pro or a Round Pass.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10)
                } else if access.hasPass {
                    Text("This round is unlocked with a Round Pass. Save it as often as you like.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .padding(.vertical, 10)
                }
                if let made {
                    HStack(spacing: 8) {
                        Button { watching = SharedClip(url: made) } label: {
                            Label("Watch", systemImage: "play.fill")
                        }
                        .buttonStyle(SonnaButtonStyle(variant: .soft))
                        Button {
                            if access.unlocked { shared = SharedClip(url: made) } else { selling = .roundVideo }
                        } label: {
                            Label(access.unlocked ? "Share or save" : "Save it", systemImage: access.unlocked ? "square.and.arrow.up" : "lock.open")
                        }
                        .buttonStyle(SonnaButtonStyle(variant: access.unlocked ? .primary : .signal))
                    }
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
        .sheet(item: $selling) { reason in PaywallView(reason: reason) }
        .fullScreenCover(item: $watching) { clip in Watch(url: clip.url) }
        .sheet(isPresented: $choosingBackground) { BackgroundPicker(reel: reel, round: round) }
        .onChange(of: reel.background) { made = nil }
        .task(id: films.first?.id) {
            guard let first = films.first,
                  let track = try? await AVURLAsset(url: reel.url(first)).loadTracks(withMediaType: .video).first,
                  let size = try? await track.load(.naturalSize), size.width > 0, size.height > 0 else { return }
            frameSize = size
        }
        .task(id: previewKey) { await drawPreview() }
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

    /// Tracer Pro: to buy it, or to see that it is on.
    private var proButton: some View {
        Button { selling = .browse } label: {
            HStack(spacing: 5) {
                Image(systemName: access.isPro ? "checkmark.seal.fill" : "sparkles")
                Text("Pro")
            }
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(Sonna.signalInk)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Sonna.signal, in: Capsule())
            .frame(minHeight: 44)
        }
        .accessibilityLabel(access.isPro ? "Tracer Pro is on" : "Tracer Pro")
    }

    /// What the end of the round video looks like, and the button to change its background.
    private var ending: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("End of the video").sonnaLabel()
                .padding(.top, 26)
            HStack(alignment: .center, spacing: 16) {
                let tall: CGFloat = frameSize.height >= frameSize.width ? 168 : 100
                Group {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFill()
                    } else {
                        Color(hex: 0x0A1F16)
                    }
                }
                .frame(width: tall * frameSize.width / frameSize.height, height: tall)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Preview of the standings at the end of the video")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Standings, then the scorecard")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.ink)
                    Text(backgroundSummary)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                    Button { choosingBackground = true } label: {
                        Label("Background", systemImage: "photo")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Sonna.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Sonna.paperSoft, in: Capsule())
                    }
                    .disabled(joining)
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var backgroundSummary: String {
        guard reel.backgroundURL != nil else { return "On Sonna green" }
        if reel.backgroundIsPhoto { return "Over your photo" }
        if let still = reel.stills(by: round).first(where: { $0.file == reel.background }) {
            return still.hole.map { "Over hole \($0), shot \(still.shot)" } ?? "Over shot \(still.shot)"
        }
        return "Over a shot from the round"
    }

    private var previewKey: String {
        "\(reel.background ?? "")|\(Int(frameSize.width))x\(Int(frameSize.height))|\(round?.fetched.timeIntervalSince1970 ?? 0)|\(details.overlay.watermark)"
    }

    private func drawPreview() async {
        guard let card = scorecard else { preview = nil; return }
        // A small copy: the card is laid out by the frame's short side, so it shrinks evenly.
        let k = 480 / max(frameSize.width, frameSize.height)
        let w = Int(frameSize.width * k), h = Int(frameSize.height * k)
        let picture = await Task.detached(priority: .userInitiated) { roundCardImage(card, width: w, height: h, standings: true) }.value
        preview = picture.map { UIImage(cgImage: $0) }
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
                if access.unlocked { shared = SharedClip(url: url) } else { watching = SharedClip(url: url) }
            } catch {
                failed = true
            }
            joining = false
        }
    }
}

/// Chooses the picture behind the standings and the scorecard: a shot from the round,
/// a photo from the library, or none.
struct BackgroundPicker: View {
    let reel: ReelStore
    var round: SonnaRound?
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var loading = false

    var body: some View {
        let stills = reel.stills(by: round)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Scorecard background").sonnaLabel()
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .frame(minHeight: 44)
            .padding(.top, 12)
            Text("Pick a picture").sonnaDisplay().padding(.top, 4)
            Text("It goes behind the standings and the scorecard at the end of the round video, darkened so the scores stay clear.")
                .sonnaBody()
                .padding(.top, 10)

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], alignment: .leading, spacing: 14) {
                    tile(selected: reel.backgroundURL == nil, caption: "Sonna green") {
                        Color(hex: 0x0A1F16)
                    } action: { reel.useStill(nil) }
                    PhotosPicker(selection: $photo, matching: .images) {
                        VStack(spacing: 6) {
                            // A clear box the size of the tile, with the picture laid over it, so a wide photo is cropped rather than widening the tile.
                            Color.clear
                                .frame(height: 150)
                                .frame(maxWidth: .infinity)
                                .overlay {
                                    if reel.backgroundIsPhoto, let url = reel.backgroundURL, let image = thumbnail(url) {
                                        Image(uiImage: image).resizable().scaledToFill()
                                    } else {
                                        ZStack {
                                            Sonna.paperSoft
                                            Image(systemName: loading ? "hourglass" : "photo.on.rectangle")
                                                .font(.system(size: 24, weight: .semibold))
                                                .foregroundStyle(Sonna.inkMute)
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Sonna.signal, lineWidth: reel.backgroundIsPhoto ? 4 : 0))
                            Text(reel.backgroundIsPhoto ? "Your photo" : "Choose a photo")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Sonna.inkMute)
                        }
                    }
                    .accessibilityLabel("Choose a photo")
                    ForEach(stills) { still in
                        tile(selected: reel.background == still.file,
                             caption: still.hole.map { "Hole \($0) \u{00B7} shot \(still.shot)" } ?? "Shot \(still.shot)") {
                            if let image = thumbnail(reel.stillURL(still.file)) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Sonna.paperSoft
                            }
                        } action: { reel.useStill(still) }
                    }
                }
                .padding(.top, 22)
                if stills.isEmpty {
                    Text("Shots from the round show up here as each hole video is made.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .padding(.top, 18)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 20)
        .background(Sonna.paper.ignoresSafeArea())
        .onChange(of: photo) {
            guard let item = photo else { return }
            loading = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { reel.usePhoto(data) }
                loading = false
                photo = nil
            }
        }
    }

    private func tile<Picture: View>(selected: Bool, caption: String, @ViewBuilder picture: () -> Picture, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Color.clear
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .overlay { picture() }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Sonna.signal, lineWidth: selected ? 4 : 0))
                Text(caption)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Sonna.ink : Sonna.inkMute)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(caption)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small copy of a picture on disk, so a grid of stills stays light.
func thumbnail(_ url: URL, size: Int = 360) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: size]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
}

extension PaywallView.Reason: Identifiable {
    var id: Self { self }
}

/// The round video, full screen, to watch before deciding to keep it.
private struct Watch: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .padding(16)
            .accessibilityLabel("Close")
        }
        .onAppear {
            let made = AVPlayer(url: url)
            player = made
            made.play()
        }
        .onDisappear { player?.pause() }
    }
}
