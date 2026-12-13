import AVFoundation
import CamTraceKit
import PhotosUI
import SwiftUI

/// The hole in progress: the shots kept so far, a way to film the next one, and
/// the button that turns them into one video.
struct HoleView<Sources: View>: View {
    let hole: HoleStore
    @Bindable var details: ShotDetails
    let rounds: RoundStore
    let reel: ReelStore
    let library: LibraryStore
    let highlights: HighlightStore
    @ViewBuilder let sources: () -> Sources
    @State private var clearing = false
    /// The clip whose caption is being typed, and the text so far.
    @State private var captioning: KeptShot?
    @State private var captionText = ""
    @State private var editing = false
    @State private var finishing = false
    @State private var choosing = false
    @State private var reeling = false
    @State private var trimming: KeptShot?
    @State private var describing: KeptShot?
    @State private var redrawing: KeptShot?
    /// The shot whose clip is being swapped for another from the library.
    @State private var replacing: KeptShot?
    @State private var picking = false
    @State private var picked: PhotosPickerItem?
    @State private var swapping: UUID?
    @State private var swapFailed = false
    /// A single shot being made into its own video, and that video once it is ready.
    @State private var exporting: UUID?
    @State private var exportProgress = 0.0
    @State private var shotVideo: SharedClip?
    @State private var shotFailed = false

    private var title: String {
        details.overlay.hole.map { "Hole \($0)" } ?? "This hole"
    }

    private var subtitle: String {
        var parts: [String] = []
        if let par = details.overlay.par { parts.append("Par \(par)") }
        if !details.overlay.course.isEmpty { parts.append(details.overlay.course) }
        let shots = hole.golfShots.count, clips = hole.shots.count - shots
        var count = hole.shots.isEmpty ? "No shots filmed yet" : shots == 1 ? "1 shot filmed" : "\(shots) shots filmed"
        if clips > 0 { count += clips == 1 ? ", 1 clip" : ", \(clips) clips" }
        return (parts + [count]).joined(separator: " \u{00B7} ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).sonnaDisplay()
                .padding(.top, 4)
            Text(subtitle).sonnaBody()
                .padding(.top, 8)
            if hole.shots.isEmpty {
                Text("Add each shot as you play the hole. Finish it to get one video with the score on the end.")
                    .sonnaBody()
                    .padding(.top, 14)
            }

            // A list, so a shot can be held and dragged to another place in the order.
            List {
                Rectangle().fill(Sonna.line).frame(height: 1)
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                ForEach(hole.shots) { shot in
                    row(shot)
                        .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                }
                .onMove { from, to in
                    hole.move(from: from, to: to)
                }
                Button { editing = true } label: {
                    SonnaRow(label: "Course and hole", value: rounds.round.map(RoundLinkView.score) ?? details.holeSummary, opens: true)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                Button { choosing = true } label: {
                    SonnaRow(label: "Players", value: details.playersSummary(round: rounds.round), opens: true)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                if !reel.films.isEmpty {
                    Button { reeling = true } label: {
                        SonnaRow(label: "Round video", value: reel.summary, opens: true)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                }
                if hole.shots.count > 1 {
                    Text("Hold a shot and drag it to change the order.")
                        .font(.sonna(13, .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .padding(.top, 12)
                        .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollBounceBehavior(.basedOnSize)
            .padding(.top, 22)

            if details.isGroup {
                PlayerChips(details: details, hole: hole)
                    .padding(.bottom, 8)
            }
            sources()
            if !hole.shots.isEmpty {
                Button { finishing = true } label: {
                    Label("Finish the hole", systemImage: "flag.fill")
                }
                .buttonStyle(SonnaButtonStyle(variant: .primary))
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .navigationTitle("Hole video")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !hole.shots.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") { clearing = true }
                        .accessibilityLabel("Clear the hole")
                }
            }
        }
        .alert("Caption", isPresented: Binding(get: { captioning != nil }, set: { if !$0 { captioning = nil } })) {
            TextField("The walk up 18", text: $captionText)
            Button("Save") { if let clip = captioning { hole.caption(clip, captionText) }; captioning = nil }
            Button("Cancel", role: .cancel) { captioning = nil }
        } message: {
            Text("Shown on the clip in the video. Leave it empty for none.")
        }
        .confirmationDialog("Clear this hole?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear \(hole.shots.count == 1 ? "1 clip" : "\(hole.shots.count) clips")", role: .destructive) {
                let starred = highlights.take(from: hole, details: details)
                Task {
                    await starred.value
                    hole.clear()
                    details.overlay.shot = hole.nextShot(for: details.playing)
                }
            }
        } message: {
            Text("Everything comes out of this hole video. Starred shots stay in your highlights, and videos you already saved stay in Videos.")
        }
        .sheet(isPresented: $editing) { DetailsView(details: details, round: rounds.round, rounds: rounds, midHole: !hole.shots.isEmpty) }
        .sheet(isPresented: $choosing) { PlayersView(details: details, hole: hole, round: rounds.round, made: reel.films.count) }
        .sheet(isPresented: $finishing) {
            FinishHoleView(hole: hole, details: details, rounds: rounds, reel: reel, highlights: highlights) { finishing = false }
        }
        .sheet(isPresented: $reeling) { ReelView(reel: reel, round: rounds.round, details: details, library: library) }
        .sheet(item: $describing) { shot in
            ShotView(facts: Binding(
                get: { hole.facts(shot.id) ?? ShotFacts(player: shot.player, shot: shot.shot, club: shot.club, toPin: shot.toPin, shotLength: shot.shotLength) },
                set: { facts in
                    hole.update(shot.id, to: facts)
                    // The next shot's number follows whatever this one became.
                    details.overlay.shot = hole.nextShot(for: details.playing)
                }), details: details) { player in
                hole.number(for: details.partner(player)?.id, moving: shot.id)
            }
        }
        .fullScreenCover(item: $redrawing) { shot in
            DrawLineView(request: DrawRequest(clip: shot.analysis.input, width: shot.analysis.width, height: shot.analysis.height,
                                              start: shot.analysis.traced ? shot.analysis.impactSeconds : nil,
                                              colour: details.colour(shot.player))) { line in
                redrawing = nil
                Task {
                    guard let drawn = try? await drawnClip(input: shot.analysis.input, line: line) else { return }
                    let length = (try? await AVURLAsset(url: shot.analysis.input).load(.duration).seconds) ?? drawn.lineEnd + 2
                    hole.redraw(shot, as: drawn, length: length)
                }
            } cancel: {
                redrawing = nil
            }
        }
        .photosPicker(isPresented: $picking, selection: $picked, matching: .videos, preferredItemEncoding: .current)
        .onChange(of: picked) { _, item in
            guard let item, let shot = replacing else { return }
            picked = nil
            replacing = nil
            swapping = shot.id
            Task {
                defer { swapping = nil }
                guard let url = try? await item.loadTransferable(type: PickedClip.self)?.url else { swapFailed = true; return }
                let work = Task.detached(priority: .userInitiated) { try await analyzeClip(input: url, camera: nil, near: nil) }
                var analysis = try? await work.value
                if analysis == nil { analysis = try? await untracedClip(input: url) }
                guard let analysis, (try? hole.replace(shot, with: analysis)) != nil else {
                    try? FileManager.default.removeItem(at: url)
                    swapFailed = true
                    return
                }
            }
        }
        .alert("That clip could not be used", isPresented: $swapFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The shot still has the clip it had before.")
        }
        .sheet(item: $shotVideo) { clip in ActivityView(url: clip.url) }
        .alert("That shot could not be made into a video", isPresented: $shotFailed) { Button("OK", role: .cancel) {} }
        .sheet(item: $trimming) { shot in
            TrimShotView(shot: shot, colour: details.colour(shot.player)) { range, line in
                hole.trim(shot, to: range)
                hole.showLine(shot, line)
                trimming = nil
            } cancel: {
                trimming = nil
            }
        }
    }

    private func row(_ shot: KeptShot) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    if shot.isClip { captionText = shot.club; captioning = shot } else { describing = shot }
                } label: {
                    HStack(spacing: 14) {
                        ShotThumbnail(shot: shot, colour: details.colour(shot.player))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shot.club.isEmpty ? (shot.isClip ? "Clip" : "Shot \(shot.shot)") : shot.club)
                                .font(.sonna(15, .bold))
                                .foregroundStyle(Sonna.ink)
                            Text(caption(shot))
                                .font(.sonna(13, .medium))
                                .foregroundStyle(Sonna.inkMute)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(shot.isClip ? "Clip caption" : "Shot \(shot.shot) details")
                .accessibilityHint(shot.isClip ? "Type what shows on the clip" : "Choose the player, the club and the distance")
                Button { hole.star(shot, !shot.isStarred) } label: {
                    Image(systemName: shot.isStarred ? "star.fill" : "star")
                        .font(.sonna(15, .semibold))
                        .foregroundStyle(shot.isStarred ? Sonna.signalText : Sonna.inkMute)
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(shot.isStarred ? "In the highlights" : "Add to the highlights")
                .accessibilityAddTraits(shot.isStarred ? .isSelected : [])
                Button { trimming = shot } label: {
                    Image(systemName: "scissors")
                        .font(.sonna(15, .semibold))
                        .foregroundStyle(Sonna.inkMute)
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Trim shot \(shot.shot)")
                Menu {
                    if !shot.isClip {
                        Button { redrawing = shot } label: {
                            Label("Draw the line", systemImage: "pencil.and.outline")
                        }
                    }
                    Button {
                        exportShot(shot)
                    } label: {
                        Label("Save or share this shot", systemImage: "square.and.arrow.up")
                    }
                    .disabled(exporting != nil)
                    if shot.analysis.traced {
                        Button {
                            hole.showLine(shot, !shot.analysis.hasLine)
                        } label: {
                            Label(shot.analysis.hasLine ? "Turn the line off" : "Turn the line on",
                                  systemImage: shot.analysis.hasLine ? "eye.slash" : "eye")
                        }
                    }
                    if shot.analysis.hasLine {
                        let zooming = shot.analysis.landingZoom == true
                        Button {
                            hole.zoomLanding(shot, !zooming)
                        } label: {
                            Label(zooming ? "Landing zoom off" : "Zoom on the landing",
                                  systemImage: zooming ? "minus.magnifyingglass" : "plus.magnifyingglass")
                        }
                    }
                    Button {
                        replacing = shot
                        picking = true
                    } label: {
                        Label("Replace the clip", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        hole.remove(shot)
                        details.overlay.shot = hole.nextShot(for: details.playing)
                    } label: {
                        Label("Remove the shot", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.sonna(17, .bold))
                        .foregroundStyle(Sonna.ink)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(shot.isClip ? "More for this clip: save or share it, replace it, remove" : "More for shot \(shot.shot): draw the line, save or share it, line on or off, replace the clip, remove")
            }
            .padding(.vertical, 8)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    /// Makes one shot, with its line and cards, into a video of its own, then offers to save or share it.
    private func exportShot(_ shot: KeptShot) {
        let films = hole.filmShots(details: details)
        guard exporting == nil, let index = hole.shots.firstIndex(where: { $0.id == shot.id }), films.indices.contains(index) else { return }
        let film = films[index]
        exporting = shot.id
        exportProgress = 0
        let url = TraceModel.exportURL("shot-\(shot.shot)")
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportFilm([film], to: url) { done in
                        Task { @MainActor in exportProgress = max(exportProgress, done) }
                    }
                }.value
                await library.keep(url, kind: .shot, title: shot.club.isEmpty ? "Shot \(shot.shot)" : shot.club,
                                   detail: details.overlay.hole.map { "Hole \($0)" } ?? details.overlay.course)
                shotVideo = SharedClip(url: url)
            } catch {
                shotFailed = true
            }
            exporting = nil
        }
    }

    private func caption(_ shot: KeptShot) -> String {
        var parts = [String(format: "%.1f s", shot.seconds)]
        if shot.isClip {
            if swapping == shot.id { return "Swapping the clip\u{2026}" }
            if exporting == shot.id { return "Making the video \(Int(exportProgress * 100))%" }
            return (parts + ["not a shot", shot.club.isEmpty ? "tap to add a caption" : nil].compactMap { $0 }).joined(separator: " \u{00B7} ")
        }
        // Said early: a long caption is cut short at the end.
        if swapping == shot.id { return "Swapping the clip\u{2026}" }
        if exporting == shot.id { return "Making the video \(Int(exportProgress * 100))%" }
        if !shot.analysis.hasLine { parts.append(shot.analysis.traced ? "line off" : "no line") }
        if details.isGroup { parts.insert(details.label(shot.player) + (shot.club.isEmpty ? "" : ", shot \(shot.shot)"), at: 0) }
        if let far = shot.shotLength { parts.append("\(far) \(details.overlay.unit)") }
        if let pin = shot.toPin { parts.append("\(pin) \(details.overlay.unit) to pin") }
        if shot.club.isEmpty, shot.shotLength == nil, shot.toPin == nil { parts.append("tap to add club") }
        if shot.analysis.hasLine, !shot.analysis.fullFlight { parts.append("part line") }
        if shot.analysis.hasLine, shot.analysis.landingZoom == true { parts.append("landing zoom") }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// A small picture of a kept shot with its line drawn on and its number in the corner,
/// so shots can be told apart at a glance.
struct ShotThumbnail: View {
    let shot: KeptShot
    /// Which line colour: the player's.
    var colour = 0
    @State private var picture: CGImage?

    private let box = CGSize(width: 44, height: 58)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Sonna.paperSoft
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
                    .frame(width: box.width, height: box.height)
                    .clipped()
            }
            Canvas { context, size in
                let analysis = shot.analysis
                let points = analysis.line(at: analysis.lineEnd)
                guard points.count > 1, analysis.width > 0, analysis.height > 0 else { return }
                // The picture fills the box, so the line is placed the same way.
                let k = max(size.width / CGFloat(analysis.width), size.height / CGFloat(analysis.height))
                let dx = (size.width - CGFloat(analysis.width) * k) / 2, dy = (size.height - CGFloat(analysis.height) * k) / 2
                var path = Path()
                path.move(to: CGPoint(x: points[0].x * k + dx, y: points[0].y * k + dy))
                for p in points.dropFirst() { path.addLine(to: CGPoint(x: p.x * k + dx, y: p.y * k + dy)) }
                context.stroke(path, with: .color(Players.tint(colour)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            Group {
                if shot.isClip {
                    Image(systemName: "film").font(.sonna(9, .bold))
                        .foregroundStyle(Sonna.ink)
                        .frame(width: 18, height: 18)
                        .background(.white, in: Circle())
                } else if shot.shot > 0 {
                    Text("\(shot.shot)")
                        .font(.sonna(11, .bold))
                        .foregroundStyle(Sonna.signalInk)
                        .frame(width: 18, height: 18)
                        .background(Players.tint(colour), in: Circle())
                }
            }
            .padding(3)
        }
        .frame(width: box.width, height: box.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: shot.file) { picture = await Self.frame(of: shot) }
    }

    /// The frame a little after the strike: the player mid-swing, the ball on its way.
    /// With no strike to go by, the middle of the part that is shown.
    private static func frame(of shot: KeptShot) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: shot.analysis.input))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        // iPhone clips are HDR; the small picture is shown in standard colour like the replay.
        if #available(iOS 18.0, *) { generator.dynamicRangePolicy = .forceSDR }
        let time = shot.analysis.traced ? min(shot.analysis.impactSeconds + 0.7, shot.analysis.lineEnd) : (shot.range.lowerBound + shot.range.upperBound) / 2
        return try? await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600)).image
    }
}

/// Asks what the hole took, then makes the video and hands it to the share sheet.
struct FinishHoleView: View {
    let hole: HoleStore
    @Bindable var details: ShotDetails
    let rounds: RoundStore
    let reel: ReelStore
    let highlights: HighlightStore
    let close: () -> Void
    /// The copy of this hole's video kept for the round video, once one is made.
    @State private var kept: UUID?
    /// What each player took, the owner under nil.
    @State private var strokes: [UUID?: Int] = [:]
    /// What the linked round already says each player took here.
    @State private var scored: [UUID?: Int] = [:]
    @State private var progress: Double?
    @State private var made: URL?
    @State private var shared: SharedClip?
    @State private var failed = false

    private var card: FilmEndCard { details.endCard(strokes: strokes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Finish the hole").sonnaLabel()
                .padding(.top, 28)
            if details.isGroup {
                Text("What did\neveryone take?").sonnaDisplay()
                    .padding(.top, 10)
                VStack(spacing: 0) {
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    ForEach(Array(details.everyone.enumerated()), id: \.offset) { index, id in
                        player(id, row: card.rows.indices.contains(index) ? card.rows[index] : nil)
                    }
                }
                .padding(.top, 22)
            } else {
                Text("How many shots\ndid it take?").sonnaDisplay()
                    .padding(.top, 10)

                HStack(spacing: 0) {
                    step("minus", by: -1, for: details.lead)
                    Spacer()
                    VStack(spacing: 4) {
                        Text("\(strokes[details.lead] ?? 1)")
                            .font(.sonna(72, .heavy)).monospacedDigit()
                            .foregroundStyle(Sonna.ink)
                            .contentTransition(.numericText())
                        Text(details.overlay.par == nil ? "Set the par to name the score" : card.title)
                            .font(.sonna(17, .bold))
                            .foregroundStyle(details.overlay.par == nil ? Sonna.inkMute : Sonna.ink)
                        if !card.total.isEmpty {
                            Text(card.total).sonnaLabel()
                        }
                    }
                    Spacer()
                    step("plus", by: 1, for: details.lead)
                }
                .padding(.top, 28)
            }

            if !scored.isEmpty {
                Text("Taken from your Sonna Golf round. Change a number if it is not right.")
                    .font(.sonna(13, .medium))
                    .foregroundStyle(Sonna.inkMute)
                    .frame(maxWidth: .infinity, alignment: details.isGroup ? .leading : .center)
                    .padding(.top, 14)
            }

            HStack(spacing: 16) {
                Text("Par").font(.sonna(15, .medium)).foregroundStyle(Sonna.inkMute)
                Picker("Par", selection: $details.overlay.par) {
                    Text("Off").tag(Int?.none)
                    ForEach(3...5, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                }
                .pickerStyle(.segmented)
            }
            .padding(.top, 28)

            Spacer()

            if made == nil {
                Button(action: make) {
                    if let progress {
                        HStack(spacing: 10) {
                            ProgressView().tint(Sonna.paper)
                            Text("Making the video \(Int(progress * 100))%").monospacedDigit()
                        }
                    } else {
                        Label("Make the video", systemImage: "film")
                    }
                }
                .buttonStyle(SonnaButtonStyle())
                .disabled(progress != nil)
                Button("Back", action: close)
                    .buttonStyle(SonnaButtonStyle(variant: .quiet))
                    .disabled(progress != nil)
                    .padding(.top, 4)
            } else {
                if kept != nil {
                    Text("Kept for the round video: \(reel.summary) so far.")
                        .font(.sonna(13, .medium))
                        .foregroundStyle(Sonna.inkMute)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 10)
                }
                Button { if let made { shared = SharedClip(url: made) } } label: {
                    Label("Share or save", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SonnaButtonStyle())
                Button {
                    // Taken now, with this hole's cards, before the details move on to the next hole.
                    let starred = highlights.take(from: hole, details: details)
                    let played = details.overlay.hole
                    details.advance(strokes: strokes)
                    let before = rounds.round
                    if let round = before {
                        // The linked round knows which hole follows, its par and length, and
                        // how everyone stood there if it has already been played.
                        if let played, let following = round.hole(after: played) { details.overlay.hole = following }
                        details.take(round, .card, midHole: false)
                    }
                    Task {
                        // The starred shots are copied with this hole's cards before it is cleared.
                        await starred.value
                        hole.clear()
                    }
                    close()
                    if rounds.isLinked {
                        // The hole may already be scored in Sonna Golf, whose figures then count.
                        Task {
                            if let fresh = await rounds.refresh() { details.take(fresh, .refreshed, midHole: !hole.shots.isEmpty, replacing: before) }
                        }
                    }
                } label: {
                    Label("Start the next hole", systemImage: "arrow.right")
                }
                .buttonStyle(SonnaButtonStyle(variant: .signal))
                .padding(.top, 8)
                Button("Back to this hole", action: close)
                    .buttonStyle(SonnaButtonStyle(variant: .quiet))
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .interactiveDismissDisabled(progress != nil)
        .onAppear {
            guard strokes.isEmpty else { return }
            // A hole already scored in Sonna Golf needs no counting. Otherwise start from the
            // shots filmed; someone with none on film most likely made par.
            scored = details.taken(in: rounds.round)
            for id in details.everyone {
                let filmed = hole.strokes(for: id)
                strokes[id] = scored[id] ?? (filmed > 0 ? filmed : details.overlay.par ?? 1)
            }
        }
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
        .alert("The video could not be made", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func step(_ symbol: String, by change: Int, for id: UUID?, size: CGFloat = 64) -> some View {
        Button {
            withAnimation(.snappy) { strokes[id] = min(20, max(1, (strokes[id] ?? 1) + change)) }
            made = nil
        } label: {
            Image(systemName: symbol)
                .font(.sonna(size > 50 ? 20 : 14, .bold))
                .foregroundStyle(Sonna.ink)
                .frame(width: size, height: size)
                .background(Sonna.paperSoft, in: Circle())
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(progress != nil)
        .accessibilityLabel(change > 0 ? "One more shot" : "One shot fewer")
    }

    /// One player's line when a group finishes a hole: who, what it was called, and the count to change.
    private func player(_ id: UUID?, row: FilmEndCard.Row?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle().fill(Players.tint(details.colour(id))).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Sonna.ink.opacity(0.15), lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(details.name(id))
                        .font(.sonna(17, .bold))
                        .lineLimit(1)
                        .foregroundStyle(Sonna.ink)
                    if let row {
                        Text(row.total.isEmpty ? row.result : "\(row.result) \u{00B7} \(row.total)")
                            .font(.sonna(13, .medium))
                            .foregroundStyle(Sonna.inkMute)
                    }
                }
                Spacer()
                step("minus", by: -1, for: id, size: 38)
                Text("\(strokes[id] ?? 1)")
                    .font(.sonna(28, .heavy)).monospacedDigit()
                    .foregroundStyle(Sonna.ink)
                    .contentTransition(.numericText())
                    .frame(minWidth: 36)
                step("plus", by: 1, for: id, size: 38)
            }
            .frame(minHeight: 66)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func make() {
        progress = 0
        let shots = hole.filmShots(details: details), card = card
        let url = TraceModel.exportURL("hole-video")
        // A picture of each shot, offered later as the background of the round's scorecard.
        let stills = FileManager.default.temporaryDirectory.appendingPathComponent("stills-\(UUID().uuidString)", isDirectory: true)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportFilm(shots, endCard: card, to: url, stills: stills) { done in
                        Task { @MainActor in if progress != nil { progress = max(progress ?? 0, done) } }
                    }
                }.value
                // Kept before it is shown, so the round video has it even if this one is never shared.
                kept = await reel.keep(url, hole: details.overlay.hole, replacing: kept, stills: stills) ?? kept
                made = url
                shared = SharedClip(url: url)
            } catch {
                failed = true
            }
            progress = nil
        }
    }
}

/// Changes which part of a shot already in the hole goes into the video, and whether its line is drawn.
struct TrimShotView: View {
    let shot: KeptShot
    /// Which line colour: the player's.
    var colour = 0
    /// The part to show, and whether the line is on.
    let done: (ClosedRange<Double>, Bool) -> Void
    let cancel: () -> Void
    @State private var replay: ReplayPlayer?
    @State private var lineOn = true

    private var shown: TraceAnalysis {
        var analysis = shot.analysis
        analysis.lineHidden = lineOn ? nil : true
        return analysis
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(shot.isClip || shot.shot == 0 ? "Trim" : "Trim shot \(shot.shot)").sonnaLabel()
                Spacer()
                Button("Cancel", action: cancel)
                    .font(.sonna(15, .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 12)

            ZStack {
                if let replay {
                    PlayerLayerView(player: replay.player)
                    TracerOverlay(analysis: shown, player: replay.player, colour: colour)
                    if !replay.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.sonna(28, .bold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }
            }
            .aspectRatio(CGFloat(max(1, shot.analysis.width)) / CGFloat(max(1, shot.analysis.height)), contentMode: .fit)
            .background(Sonna.paperSoft)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .onTapGesture { replay?.toggle() }
            .accessibilityLabel("Replay of shot \(shot.shot)")
            .accessibilityAddTraits(.isButton)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let replay {
                TrimControl(replay: replay, window: replay.trimWindow(shot.analysis), strike: shot.analysis.traced && lineOn ? shot.analysis.impactSeconds : nil)
                    .padding(.top, 12)
                if shot.analysis.traced {
                    LineToggle(isOn: $lineOn)
                        .padding(.top, 6)
                }
                Button {
                    replay.stop()
                    done(replay.range, lineOn)
                } label: {
                    Text("Done")
                }
                .buttonStyle(SonnaButtonStyle())
                .padding(.top, 14)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
        .onAppear {
            if replay == nil {
                lineOn = shot.analysis.hasLine
                replay = ReplayPlayer(analysis: shot.analysis, range: shot.range)
            }
        }
        .onDisappear { replay?.stop() }
    }
}

/// The switch that puts the tracer line on a shot or takes it off: for a chip the
/// line adds nothing to, or one it got wrong.
struct LineToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Sonna.line).frame(height: 1)
            Toggle(isOn: $isOn) {
                Text("Tracer line").font(.sonna(15, .medium)).foregroundStyle(Sonna.inkMute)
            }
            .tint(Sonna.switchOn)
            .padding(.trailing, 2)
            .frame(minHeight: 52)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }
}
