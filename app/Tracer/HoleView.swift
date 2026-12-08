import AVFoundation
import CamTraceKit
import SwiftUI

/// The hole in progress: the shots kept so far, a way to film the next one, and
/// the button that turns them into one video.
struct HoleView<Sources: View>: View {
    let hole: HoleStore
    @Bindable var details: ShotDetails
    let rounds: RoundStore
    /// Opens the linked Sonna Golf round.
    let link: () -> Void
    @ViewBuilder let sources: () -> Sources
    @State private var editing = false
    @State private var finishing = false
    @State private var trimming: KeptShot?

    private var title: String {
        details.overlay.hole.map { "Hole \($0)" } ?? "This hole"
    }

    private var subtitle: String {
        var parts: [String] = []
        if let par = details.overlay.par { parts.append("Par \(par)") }
        if !details.overlay.course.isEmpty { parts.append(details.overlay.course) }
        let count = hole.shots.isEmpty ? "No shots filmed yet" : hole.shots.count == 1 ? "1 shot filmed" : "\(hole.shots.count) shots filmed"
        return (parts + [count]).joined(separator: " \u{00B7} ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Hole video").sonnaLabel()
                .padding(.top, 24)
            Text(title).sonnaDisplay()
                .padding(.top, 10)
            Text(subtitle).sonnaBody()
                .padding(.top, 8)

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
                    SonnaRow(label: "Video details", value: details.summary, opens: true)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                Button(action: link) {
                    SonnaRow(label: "Sonna Golf round", value: rounds.round.map(RoundLinkView.score) ?? "Not linked", opens: true)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Sonna.paper)
                if hole.shots.count > 1 {
                    Text("Hold a shot and drag it to change the order.")
                        .font(.system(size: 13, weight: .medium))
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

            sources()
            if !hole.shots.isEmpty {
                Button { finishing = true } label: {
                    Label("Finish the hole", systemImage: "flag.fill")
                }
                .buttonStyle(SonnaButtonStyle(variant: .signal))
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .sheet(isPresented: $editing) { DetailsView(details: details, round: rounds.round) }
        .sheet(isPresented: $finishing) {
            FinishHoleView(hole: hole, details: details, rounds: rounds) { finishing = false }
        }
        .sheet(item: $trimming) { shot in
            TrimShotView(shot: shot) { range in
                hole.trim(shot, to: range)
                trimming = nil
            } cancel: {
                trimming = nil
            }
        }
    }

    private func row(_ shot: KeptShot) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { trimming = shot } label: {
                    HStack(spacing: 14) {
                        ShotThumbnail(shot: shot)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shot.club.isEmpty ? "Shot \(shot.shot)" : shot.club)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Sonna.ink)
                            Text(caption(shot))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Sonna.inkMute)
                        }
                        Spacer()
                        Image(systemName: "scissors")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Sonna.inkMute)
                            .frame(width: 44, height: 44)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trim shot \(shot.shot)")
                Button {
                    hole.remove(shot)
                    details.overlay.shot = hole.nextShot
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Sonna.inkMute)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove shot \(shot.shot)")
            }
            .padding(.vertical, 8)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func caption(_ shot: KeptShot) -> String {
        var parts = [String(format: "%.1f s", shot.seconds)]
        if let pin = shot.toPin { parts.append("\(pin) \(details.overlay.unit) to pin") }
        if !shot.analysis.fullFlight { parts.append("line to last sighting") }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// A small picture of a kept shot with its line drawn on and its number in the corner,
/// so shots can be told apart at a glance.
struct ShotThumbnail: View {
    let shot: KeptShot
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
                context.stroke(path, with: .color(Color(hex: 0xCCFA3D)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            Text("\(shot.shot)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Sonna.signalInk)
                .frame(width: 18, height: 18)
                .background(Sonna.signal, in: Circle())
                .padding(3)
        }
        .frame(width: box.width, height: box.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: shot.file) { picture = await Self.frame(of: shot) }
    }

    /// The frame a little after the strike: the player mid-swing, the ball on its way.
    private static func frame(of shot: KeptShot) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: shot.analysis.input))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        // iPhone clips are HDR; the small picture is shown in standard colour like the replay.
        if #available(iOS 18.0, *) { generator.dynamicRangePolicy = .forceSDR }
        let time = min(shot.analysis.impactSeconds + 0.7, shot.analysis.lineEnd)
        return try? await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600)).image
    }
}

/// Asks what the hole took, then makes the video and hands it to the share sheet.
struct FinishHoleView: View {
    let hole: HoleStore
    @Bindable var details: ShotDetails
    let rounds: RoundStore
    let close: () -> Void
    @State private var strokes = 0
    @State private var progress: Double?
    @State private var made: URL?
    @State private var shared: SharedClip?
    @State private var failed = false

    private var card: FilmEndCard { details.overlay.endCard(strokes: strokes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Finish the hole").sonnaLabel()
                .padding(.top, 28)
            Text("How many shots\ndid it take?").sonnaDisplay()
                .padding(.top, 10)

            HStack(spacing: 0) {
                step("minus", by: -1)
                Spacer()
                VStack(spacing: 4) {
                    Text("\(strokes)")
                        .font(.system(size: 72, weight: .heavy)).monospacedDigit()
                        .foregroundStyle(Sonna.ink)
                        .contentTransition(.numericText())
                    Text(details.overlay.par == nil ? "Set the par to name the score" : card.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(details.overlay.par == nil ? Sonna.inkMute : Sonna.ink)
                    if !card.total.isEmpty {
                        Text(card.total).sonnaLabel()
                    }
                }
                Spacer()
                step("plus", by: 1)
            }
            .padding(.top, 28)

            HStack(spacing: 16) {
                Text("Par").font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkMute)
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
                Button { if let made { shared = SharedClip(url: made) } } label: {
                    Label("Share or save", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SonnaButtonStyle())
                Button {
                    let played = details.overlay.hole
                    var next = details.overlay.advanced(strokes: strokes)
                    if let round = rounds.round {
                        // The linked round knows which hole follows, and its par and length.
                        if let played, let following = round.hole(after: played) { next.hole = following }
                        next.take(round, .card, midHole: false)
                    }
                    details.overlay = next
                    hole.clear()
                    close()
                    if rounds.isLinked {
                        // The hole may already be scored in Sonna Golf, whose figures then count.
                        Task {
                            if let fresh = await rounds.refresh() { details.overlay.take(fresh, .refreshed, midHole: !hole.shots.isEmpty) }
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
        .onAppear { if strokes == 0 { strokes = max(1, hole.shots.last?.shot ?? hole.shots.count) } }
        .sheet(item: $shared) { clip in ActivityView(url: clip.url) }
        .alert("The video could not be made", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func step(_ symbol: String, by change: Int) -> some View {
        Button {
            withAnimation(.snappy) { strokes = min(20, max(1, strokes + change)) }
            made = nil
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .frame(width: 64, height: 64)
                .background(Sonna.paperSoft, in: Circle())
        }
        .disabled(progress != nil)
        .accessibilityLabel(change > 0 ? "One more shot" : "One shot fewer")
    }

    private func make() {
        progress = 0
        let shots = hole.filmShots(details: details.overlay), card = card
        let url = TraceModel.exportURL("hole-video")
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await exportFilm(shots, endCard: card, to: url) { done in
                        Task { @MainActor in if progress != nil { progress = max(progress ?? 0, done) } }
                    }
                }.value
                made = url
                shared = SharedClip(url: url)
            } catch {
                failed = true
            }
            progress = nil
        }
    }
}

/// Changes which part of a shot already in the hole goes into the video.
struct TrimShotView: View {
    let shot: KeptShot
    let done: (ClosedRange<Double>) -> Void
    let cancel: () -> Void
    @State private var replay: ReplayPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Trim shot \(shot.shot)").sonnaLabel()
                Spacer()
                Button("Cancel", action: cancel)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 12)

            ZStack {
                if let replay {
                    PlayerLayerView(player: replay.player)
                    TracerOverlay(analysis: shot.analysis, player: replay.player)
                    if !replay.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 28, weight: .bold))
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
                TrimControl(replay: replay, window: replay.trimWindow(shot.analysis), strike: shot.analysis.impactSeconds)
                    .padding(.top, 12)
                Button {
                    replay.stop()
                    done(replay.range)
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
        .onAppear { if replay == nil { replay = ReplayPlayer(analysis: shot.analysis, range: shot.range) } }
        .onDisappear { replay?.stop() }
    }
}
