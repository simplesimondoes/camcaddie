import CamTraceKit
import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var model = TraceModel()
    @State private var details = ShotDetails()
    @State private var hole = HoleStore()
    @State private var picks: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var marking: MarkRequest?
    @State private var drawing: DrawRequest?
    @State private var rounds = RoundStore()
    @State private var tab = AppTab.film
    @State private var choosing = false
    @State private var reel = ReelStore()
    @State private var access = Access()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.colorScheme) private var scheme

    /// The start screen is always on forest, and the bar under it with it.
    private var onHero: Bool { tab == .film && hole.shots.isEmpty && details.overlay.hole == nil }

    @ViewBuilder private var film: some View {
        if onHero {
            start
        } else {
            HoleView(hole: hole, details: details, rounds: rounds, reel: reel) {
                tab = .round
            } sources: {
                sources(record: details.isGroup
                    ? "Record \(details.label(details.playing)), shot \(hole.nextShot(for: details.playing))"
                    : "Record shot \(hole.nextShot(for: details.playing))")
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        ZStack {
            Sonna.paper.ignoresSafeArea()
            switch model.phase {
            case .idle:
                VStack(spacing: 0) {
                    Group {
                        switch tab {
                        case .film: film
                        case .round:
                            RoundLinkView(rounds: rounds, details: details, reel: reel, midHole: !hole.shots.isEmpty, embedded: true,
                                          picked: { tab = .film }, players: { choosing = true },
                                          playersSummary: details.playersSummary(round: rounds.round))
                            .frame(maxWidth: Sonna.readable)
                        case .videos:
                            ReelView(reel: reel, round: rounds.round, details: details, embedded: true)
                                .frame(maxWidth: Sonna.readable)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    TabBar(tab: $tab)
                }
                .environment(\.colorScheme, onHero ? .dark : scheme)
                .sheet(isPresented: $choosing) { PlayersView(details: details, hole: hole, round: rounds.round, made: reel.films.count) }
            case .working(let status): working(status)
            case .done(let analysis):
                ResultView(analysis: analysis, details: details, hole: hole, note: model.lineNote, markMissed: $model.markMissed) {
                    marking = MarkRequest(clip: analysis.input, start: analysis.traced ? analysis.impactSeconds : model.mark)
                } draw: {
                    drawing = DrawRequest(clip: analysis.input, width: analysis.width, height: analysis.height,
                                          start: analysis.traced ? analysis.impactSeconds : model.mark,
                                          colour: details.colour(details.playing))
                } again: {
                    model.reset()
                }
            case .failed(let message): failed(message)
            }
        }
        .tint(Sonna.ink)
        .environment(access)
        .onChange(of: reel.roundID, initial: true) { access.round = reel.roundID }
        .onChange(of: access.unlocked, initial: true) { details.allow(access.unlocked) }
        .onChange(of: picks) { _, items in
            guard let item = items.first else { return }
            picks = []
            if items.count > 1 {
                // A whole hole at once: each clip is traced and goes straight in, in the order picked.
                model.traceAll(count: items.count) { index in
                    try? await items[index].loadTransferable(type: PickedClip.self)?.url
                } keep: { analysis in
                    (try? await hole.keep(analysis, range: shotRange(analysis), details: details, whole: true)) != nil
                }
                return
            }
            model.loading()
            Task {
                if let clip = try? await item.loadTransferable(type: PickedClip.self) {
                    model.trace(clip.url)
                } else {
                    model.phase = .failed("That clip could not be loaded from your library.")
                }
            }
        }
        .alert("Clips added", isPresented: Binding(get: { model.batchSummary != nil && !isWorking }, set: { if !$0 { model.batchSummary = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.batchSummary ?? "")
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
        .fullScreenCover(item: $drawing) { request in
            DrawLineView(request: request) { line in
                drawing = nil
                model.useDrawn(line)
            } cancel: {
                drawing = nil
            }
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

    private var isWorking: Bool {
        if case .working = model.phase { true } else { false }
    }

    /// Shows the link sheet and reads the round a pass stands for.
    private func take(_ pass: RoundPass) {
        tab = .round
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
                tab = .round
            }
        }
    }

    /// The first thing anyone sees: a traced shot playing, with the ways in under it.
    /// Always on forest, like the graphics the app writes on a video.
    private var start: some View {
        GeometryReader { geo in
            // The open iPhone Duo and other wide windows: the clip keeps its own shape on
            // the left and the ways in stand beside it, rather than a sky stretched across.
            // A phone held upright is about half as wide as it is tall; the closed Duo is wider
            // than that, and filling its width would push the golfer down behind the buttons.
            if geo.size.width > geo.size.height {
                wideStart
            } else if geo.size.width > geo.size.height * 0.6 {
                squareStart
            } else {
                tallStart
            }
        }
    }

    private var wideStart: some View {
        HStack(spacing: 32) {
            HeroClip()
                .aspectRatio(720.0 / 1280.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.vertical, 16)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                ways
            }
            .frame(maxWidth: 440)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Sonna.paper.ignoresSafeArea())
    }

    /// Between the two: the clip whole as a card, with the ways in under it.
    private var squareStart: some View {
        VStack(spacing: 16) {
            HeroClip()
                .aspectRatio(720.0 / 1280.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ways
                .frame(maxWidth: Sonna.readable)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
    }

    private var tallStart: some View {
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
                        .init(color: Sonna.paper.opacity(0.12), location: 0.3),
                        .init(color: Sonna.paper.opacity(0.45), location: 0.6),
                        .init(color: Sonna.paper.opacity(0.82), location: 0.85),
                        .init(color: Sonna.paper, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: 170)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                // Ends just under the clip's own shot card, where the buttons begin.
                .padding(.bottom, 234)
                .ignoresSafeArea(edges: .top)

            ways
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }

    /// The link to Sonna Golf, then the buttons that bring a clip in.
    private var ways: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rounds.round == nil {
                Button { connect() } label: {
                    HStack(spacing: 6) {
                        Text("Scoring in Sonna Golf? Connect your round")
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Sonna.signal)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            } else {
                Text("Film from behind, keep the phone still and leave the sound on.")
                    .sonnaBody()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
            }
            PhotosPicker(selection: $picks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .videos, preferredItemEncoding: .current) {
                Label("Play a hole: add all its clips", systemImage: "square.stack.fill")
            }
            .buttonStyle(SonnaButtonStyle(variant: .signal))
            .padding(.bottom, 8)
            sources(record: "Record a shot")
        }
    }

    /// The three ways a clip gets in: the camera, the photo library, a file.
    private func sources(record: String) -> some View {
        VStack(spacing: 8) {
            Button { showCamera = true } label: {
                Label(record, systemImage: "video.fill")
            }
            .buttonStyle(SonnaButtonStyle())
            HStack(spacing: 8) {
                PhotosPicker(selection: $picks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .videos, preferredItemEncoding: .current) {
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
                Text(model.batching ? "Each clip takes a few seconds. They go into the hole in the order you picked them." : "This takes a few seconds for a short clip.")
                    .sonnaBody()
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 4)
            Spacer()
            if model.batching {
                Button("Stop here") { model.stopBatch() }
                    .buttonStyle(SonnaButtonStyle(variant: .soft))
            }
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

enum AppTab: CaseIterable {
    case film, round, videos

    var title: String {
        switch self {
        case .film: "Film"
        case .round: "Round"
        case .videos: "Videos"
        }
    }

    var symbol: String {
        switch self {
        case .film: "video"
        case .round: "flag"
        case .videos: "film.stack"
        }
    }
}

/// The bar along the bottom, in the shape of Sonna Golf's: paper, a hairline on top,
/// ink for the tab you are on.
struct TabBar: View {
    @Binding var tab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Sonna.line).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { item in
                    let on = item == tab
                    Button { tab = item } label: {
                        VStack(spacing: 4) {
                            Image(systemName: on ? item.symbol + ".fill" : item.symbol)
                                .font(.system(size: 20, weight: on ? .semibold : .regular))
                                .frame(height: 24)
                            Text(item.title)
                                .font(.system(size: 11, weight: on ? .bold : .medium))
                        }
                        .foregroundStyle(on ? Sonna.ink : Sonna.inkMute)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 8)
        }
        .background(Sonna.paper.ignoresSafeArea(edges: [.bottom, .horizontal]))
    }
}
