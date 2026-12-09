import CamTraceKit
import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var model = TraceModel()
    @State private var details = ShotDetails()
    @State private var hole = HoleStore()
    @State private var pick: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var editing = false
    @State private var marking: MarkRequest?
    @State private var rounds = RoundStore()
    @State private var linking = false
    @State private var choosing = false
    @State private var reel = ReelStore()
    @State private var reeling = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var web

    var body: some View {
        @Bindable var model = model
        ZStack {
            Sonna.paper.ignoresSafeArea()
            switch model.phase {
            case .idle:
                if hole.shots.isEmpty && details.overlay.hole == nil {
                    start
                } else {
                    HoleView(hole: hole, details: details, rounds: rounds, reel: reel) {
                        linking = true
                    } sources: {
                        sources(record: details.isGroup
                            ? "Record \(details.label(details.playing)), shot \(hole.nextShot(for: details.playing))"
                            : "Record shot \(hole.nextShot(for: details.playing))")
                    }
                }
            case .working(let status): working(status)
            case .done(let analysis):
                ResultView(analysis: analysis, details: details, hole: hole, note: model.lineNote, markMissed: $model.markMissed) {
                    marking = MarkRequest(clip: analysis.input, start: analysis.traced ? analysis.impactSeconds : model.mark)
                } again: {
                    model.reset()
                }
            case .failed(let message): failed(message)
            }
        }
        .tint(Sonna.ink)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            model.loading()
            Task {
                if let clip = try? await item.loadTransferable(type: PickedClip.self) {
                    model.trace(clip.url)
                } else {
                    model.phase = .failed("That clip could not be loaded from your library.")
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            RecordView { url, camera in model.trace(url, camera: camera) }
        }
        .fullScreenCover(item: $marking) { request in
            MarkStrikeView(request: request) { time in
                marking = nil
                model.retrace(near: time)
            } cancel: {
                marking = nil
            }
        }
        .sheet(isPresented: $linking) {
            RoundLinkView(rounds: rounds, details: details, reel: reel, midHole: !hole.shots.isEmpty)
        }
        .onOpenURL { link in
            // Sonna Golf hands a round over by opening sonnatracer://round?token=…
            guard let pass = RoundPass(link: link) else { return }
            take(pass)
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from Sonna Golf, where a score may just have been entered.
            guard phase == .active, rounds.isLinked, let last = rounds.round?.fetched, Date().timeIntervalSince(last) > 60 else { return }
            let before = rounds.round
            Task {
                if let round = await rounds.refresh() { details.take(round, .refreshed, midHole: !hole.shots.isEmpty, replacing: before) }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let copy = try? TraceModel.importCopy(of: url) {
                model.trace(copy)
            } else {
                model.phase = .failed("That file could not be opened.")
            }
        }
    }

    /// Shows the link sheet and reads the round a pass stands for.
    private func take(_ pass: RoundPass) {
        linking = true
        let before = rounds.round
        Task {
            if let round = await rounds.link(pass) {
                details.take(round, .linked, midHole: !hole.shots.isEmpty, replacing: before)
            }
        }
    }

    /// Straight to Sonna Golf's round picker from the start screen.
    private func connect() {
        rounds.problem = nil
        Task {
            switch await SonnaConnect.pick(with: web) {
            case .picked(let pass): take(pass)
            case .closed: break
            case .failed:
                rounds.problem = SonnaConnect.problem
                linking = true
            }
        }
    }

    /// The first thing anyone sees: a traced shot playing, and the ways in under it.
    /// Always on forest, like the graphics the app writes on a video.
    private var start: some View {
        ZStack(alignment: .bottom) {
            Sonna.paper.ignoresSafeArea()
            HeroClip()
                .overlay(alignment: .top) {
                    // Keeps the clock and battery readable over a bright sky.
                    LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(stops: [
                        .init(color: Sonna.paper.opacity(0), location: 0),
                        .init(color: Sonna.paper.opacity(0.8), location: 0.45),
                        .init(color: Sonna.paper, location: 0.72),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: 320)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.bottom, 250)
                .ignoresSafeArea(edges: .top)

            VStack(alignment: .leading, spacing: 0) {
                Text(Brand.name).sonnaLabel()
                Text("Trace the shot.\nPost the hole.").sonnaDisplay()
                    .padding(.top, 8)
                Text("Film from behind, keep the phone still and leave the sound on. The ball's flight is drawn on for you.")
                    .sonnaBody()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                VStack(spacing: 0) {
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    Button { if rounds.round != nil { linking = true } else { connect() } } label: {
                        SonnaRow(label: "Sonna Golf", value: rounds.round.map { $0.event.isEmpty ? "Linked" : $0.event } ?? "Connect", opens: true)
                    }
                    .buttonStyle(.plain)
                    Button { choosing = true } label: {
                        SonnaRow(label: "Players", value: details.playersSummary(round: rounds.round), opens: true)
                    }
                    .buttonStyle(.plain)
                    Button { editing = true } label: {
                        SonnaRow(label: "Video details", value: details.summary, opens: true)
                    }
                    .buttonStyle(.plain)
                    if !reel.films.isEmpty {
                        Button { reeling = true } label: {
                            SonnaRow(label: "Round video", value: reel.summary, opens: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 16)

                sources(record: "Record a shot")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $editing) { DetailsView(details: details, round: rounds.round) }
        .sheet(isPresented: $choosing) { PlayersView(details: details, hole: hole, round: rounds.round, made: reel.films.count) }
        .sheet(isPresented: $reeling) { ReelView(reel: reel, round: rounds.round, details: details) }
    }

    /// The three ways a clip gets in: the camera, the photo library, a file.
    private func sources(record: String) -> some View {
        VStack(spacing: 8) {
            Button { showCamera = true } label: {
                Label(record, systemImage: "video.fill")
            }
            .buttonStyle(SonnaButtonStyle())
            HStack(spacing: 8) {
                PhotosPicker(selection: $pick, matching: .videos, preferredItemEncoding: .current) {
                    Text("From Photos")
                }
                .buttonStyle(SonnaButtonStyle(variant: .soft))
                Button { showFiles = true } label: {
                    Text("From Files")
                }
                .buttonStyle(SonnaButtonStyle(variant: .soft))
            }
        }
    }

    private func working(_ status: String) -> some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(Sonna.ink)
                Text(status)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .multilineTextAlignment(.center)
                Text("This takes a few seconds for a short clip.").sonnaBody()
            }
            .padding(.horizontal, 4)
            Spacer()
            // A putt or a chip has no flight to find, and the player knows it: no need to wait.
            if model.canSkip {
                Text("A putt or a chip? It goes in without a line, with the same hole, score and shot card.")
                    .sonnaBody()
                    .multilineTextAlignment(.center)
                Button("Skip the line") { model.skipLine() }
                    .buttonStyle(SonnaButtonStyle(variant: .soft))
                    .padding(.top, 12)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    /// Only for a clip that cannot be read at all. A clip with no flight in it is not a
    /// failure: it goes to the result screen without a line.
    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("Clip not opened").sonnaLabel()
            Text(message)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .padding(.top, 10)
            Spacer()
            Button("Try another clip") { model.reset() }
                .buttonStyle(SonnaButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}
