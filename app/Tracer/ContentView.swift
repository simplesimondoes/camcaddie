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
    /// Which of the three places is open. A trace started from the Round tab goes into the
    /// hole; from anywhere else it is a shot of its own. Switching never loses anything.
    @State private var tab = AppTab.trace
    /// The pages open in the Round tab.
    @State private var roundPath: [RoundPage] = []
    @State private var highlights = HighlightStore()
    @State private var clipPicks: [PhotosPickerItem] = []
    /// How tall the cards stand on the Trace tab, so the clip ends where they begin.
    @State private var cardsHeight: CGFloat = 230
    @State private var addingClips = false
    @State private var choosing = false
    @State private var showCourse = false
    @State private var reel = ReelStore()
    @State private var library = LibraryStore()
    @State private var access = Access()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var web

    enum AppTab: Hashable { case trace, round, videos }

    /// Opens the hole being filmed, from anywhere.
    private func openHole() {
        tab = .round
        roundPath = [.hole]
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            // The start screen is always on deep blue.
            start
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.colorScheme, .dark)
                .toolbarBackground(Sonna.deep, for: .tabBar)
                .toolbarColorScheme(.dark, for: .tabBar)
                .tabItem { Label("Trace", systemImage: "scope") }
                .tag(AppTab.trace)
            NavigationStack(path: $roundPath) {
                RoundHub(hole: hole, details: details, rounds: rounds, reel: reel, highlights: highlights, roundLine: roundLine) {
                    if rounds.round == nil { connect() } else { showCourse = true }
                } open: { roundPath.append($0) }
                .navigationDestination(for: RoundPage.self) { page in
                    switch page {
                    case .hole:
                        HoleView(hole: hole, details: details, rounds: rounds, reel: reel, library: library, highlights: highlights) {
                            nextShot
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Sonna.paper.ignoresSafeArea())
                    case .reel:
                        ReelView(reel: reel, round: rounds.round, details: details, library: library, embedded: true)
                    case .highlights:
                        HighlightsView(highlights: highlights, hole: hole, details: details, library: library)
                    }
                }
            }
            .tint(Sonna.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Sonna.paper.ignoresSafeArea())
            .tabItem { Label("Round", systemImage: "flag.fill") }
            .badge(hole.shots.count)
            .tag(AppTab.round)
            LibraryView(library: library, reel: reel, round: rounds.round, details: details, docked: true)
                .tabItem { Label("Videos", systemImage: "film.stack") }
                .tag(AppTab.videos)
        }
        .tint(Sonna.signalText)
    }

    /// On the hole screen: the next shot, from the library first, as on the start screen.
    private var nextShot: some View {
        VStack(spacing: 8) {
            PhotosPicker(selection: $picks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .videos, preferredItemEncoding: .current) {
                Label(details.isGroup
                      ? "Add \(details.label(details.playing)), shot \(hole.nextShot(for: details.playing))"
                      : hole.shots.isEmpty ? "Add the first shot" : "Add the next shot", systemImage: "plus")
            }
            .buttonStyle(SonnaButtonStyle(variant: .signal))
            HStack(spacing: 8) {
                Button { showCamera = true } label: { Label("Record", systemImage: "video.fill") }
                    .buttonStyle(SonnaButtonStyle(variant: .soft))
                // Anything that is not a golf shot: the walk to the green, a reaction, the view.
                PhotosPicker(selection: $clipPicks, maxSelectionCount: 6, selectionBehavior: .ordered, matching: .videos, preferredItemEncoding: .current) {
                    if addingClips {
                        HStack(spacing: 8) { ProgressView(); Text("Adding") }
                    } else {
                        Label("Add a clip", systemImage: "film")
                    }
                }
                .buttonStyle(SonnaButtonStyle(variant: .soft))
                .disabled(addingClips)
                Button { showFiles = true } label: {
                    Image(systemName: "folder").font(.sonna(17, .semibold))
                }
                .buttonStyle(SonnaButtonStyle(variant: .soft))
                .frame(width: 64)
                .accessibilityLabel("Trace a shot from Files")
            }
        }
        .onChange(of: clipPicks) { _, items in
            guard !items.isEmpty else { return }
            clipPicks = []
            addingClips = true
            Task {
                for item in items {
                    guard let clip = try? await item.loadTransferable(type: PickedClip.self) else { continue }
                    if let analysis = try? await untracedClip(input: clip.url) {
                        if (try? await hole.keepClip(analysis)) == nil { try? FileManager.default.removeItem(at: clip.url) }
                    } else {
                        try? FileManager.default.removeItem(at: clip.url)
                    }
                }
                addingClips = false
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        ZStack {
            tabs
                .accessibilityHidden(!isIdle)
                .sheet(isPresented: $choosing) { PlayersView(details: details, hole: hole, round: rounds.round, made: reel.films.count) }
                .sheet(isPresented: $showCourse) { DetailsView(details: details, round: rounds.round, rounds: rounds, midHole: !hole.shots.isEmpty) }
            if !isIdle {
                // Tracing covers the tabs. Close or Save puts you back where you started.
                ZStack {
                    Sonna.paper.ignoresSafeArea()
                    switch model.phase {
                    case .idle: EmptyView()
                    case .working(let status): working(status)
                    case .done(let analysis):
                        ResultView(analysis: analysis, details: details, hole: hole, rounds: rounds, library: library, highlights: highlights, note: model.lineNote, markMissed: $model.markMissed, forHole: tab == .round) {
                            marking = MarkRequest(clip: analysis.input, start: analysis.traced ? analysis.impactSeconds : model.mark)
                        } draw: {
                            drawing = DrawRequest(clip: analysis.input, width: analysis.width, height: analysis.height,
                                                  start: analysis.traced ? analysis.impactSeconds : model.mark,
                                                  colour: details.colour(details.playing))
                        } again: {
                            model.reset()
                        } kept: {
                            openHole()
                            model.reset()
                        }
                    case .failed(let message): failed(message)
                    }
                }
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
                openHole()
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
                    // Cancelled while it loaded: nothing to trace.
                    guard isWorking else { try? FileManager.default.removeItem(at: clip.url); return }
                    model.trace(clip.url)
                } else {
                    guard isWorking else { return }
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
            if let key = SonnaConnect.key(in: link) {
                Task {
                    await rounds.connect(key: key)
                    await rounds.useSuggested(details: details, midHole: !hole.shots.isEmpty, replacing: rounds.round)
                    showCourse = true
                }
                return
            }
            guard let pass = RoundPass(link: link) else { return }
            take(pass)
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from Sonna Golf, where a score may just have been entered.
            if phase == .active, rounds.isConnected { Task { await rounds.loadMyRounds() } }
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

    private var isIdle: Bool {
        if case .idle = model.phase { true } else { false }
    }

    private var isWorking: Bool {
        if case .working = model.phase { true } else { false }
    }

    /// Shows the link sheet and reads the round a pass stands for.
    private func take(_ pass: RoundPass) {
        showCourse = true
        let before = rounds.round
        Task {
            if let round = await rounds.link(pass) {
                details.take(round, .linked, midHole: !hole.shots.isEmpty, replacing: before)
            }
        }
    }

    /// Connects to Sonna Golf from the start screen, then shows what it filled in.
    private func connect() {
        Task {
            await rounds.connectAndSuggest(with: web, details: details, midHole: !hole.shots.isEmpty)
            if rounds.isConnected || rounds.problem != nil { showCourse = true }
        }
    }

    /// The first thing anyone sees: a traced shot playing, with the ways in under it.
    /// Always on deep blue, like the graphics the app writes on a video.
    private var start: some View {
        GeometryReader { geo in
            // The open iPhone Duo and other wide windows: the clip keeps its own shape on
            // the left and the ways in stand beside it, rather than a sky stretched across.
            // A phone held upright is about half as wide as it is tall; the closed Duo is wider
            // than that, and filling its width would push the golfer down behind the buttons.
            if geo.size.width > geo.size.height {
                wideStart
            } else if geo.size.width > geo.size.height * 0.6 || heroShows(in: geo) < 0.62 {
                squareStart
            } else {
                tallStart
            }
        }
    }

    /// How much of the clip, from the top, the tall layout would show above the cards. It
    /// fills the width, so a wider screen (the closed iPhone Duo, with its tab bar at the
    /// side) scales it up and the cards cover the golfer, leaving only sky.
    private func heroShows(in geo: GeometryProxy) -> CGFloat {
        let clip = geo.size.width * 1280.0 / 720.0
        let room = geo.size.height + geo.safeAreaInsets.top - cardsHeight
        return clip > 0 ? room / clip : 1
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
                    // A long, light fade: the clip still shows behind the round line, and the
                    // blue is only solid where the cards begin.
                    LinearGradient(stops: [
                        .init(color: Sonna.paper.opacity(0), location: 0),
                        .init(color: Sonna.paper.opacity(0.06), location: 0.35),
                        .init(color: Sonna.paper.opacity(0.3), location: 0.65),
                        .init(color: Sonna.paper.opacity(0.75), location: 0.88),
                        .init(color: Sonna.paper, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: 150)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                // Ends where the cards begin.
                .padding(.bottom, cardsHeight)
                .ignoresSafeArea(edges: .top)

            ways
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }

    /// The round linked from Sonna Golf, or the way to link one; the hole in progress, if
    /// there is one; then Trace, the one thing a first-time player needs.
    private var ways: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { if rounds.round == nil { connect() } else { showCourse = true } } label: {
                HStack(spacing: 6) {
                    Image(systemName: rounds.round == nil ? "link" : "flag.fill").font(.sonna(12, .bold))
                    Text(roundLine).lineLimit(1)
                    Image(systemName: "chevron.right").font(.sonna(11, .bold))
                }
                .font(.sonna(14, .semibold))
                .foregroundStyle(Sonna.signal)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            VStack(spacing: 8) {
                if !hole.shots.isEmpty {
                    Button { openHole() } label: {
                        HubCard(icon: "flag.fill",
                                title: details.overlay.hole.map { "Hole \($0) in progress" } ?? "A hole in progress",
                                detail: hole.shots.count == 1 ? "1 shot so far. Add the next one." : "\(hole.shots.count) shots so far. Add the next one.",
                                highlighted: true, compact: true)
                    }
                    .buttonStyle(.plain)
                }
                // Three ways to the same tracer, told apart by where the clip is.
                PhotosPicker(selection: $picks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .videos, preferredItemEncoding: .current) {
                    HubCard(icon: "photo.on.rectangle", title: "From your photos",
                            detail: "A swing you filmed with the Camera. Pick several for a whole hole.",
                            highlighted: hole.shots.isEmpty, compact: true)
                }
                .buttonStyle(.plain)
                Button { showCamera = true } label: {
                    HubCard(icon: "video.fill", title: "Record a shot",
                            detail: "Film the swing now, phone held still behind the ball.", compact: true)
                }
                .buttonStyle(.plain)
                Button { showFiles = true } label: {
                    HubCard(icon: "folder", title: "From Files",
                            detail: "A clip from AirDrop, a drive or another camera.", compact: true)
                }
                .buttonStyle(.plain)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardsHeight = $0 + 12 }
        }
    }

    /// "Saturday Roll Up · hole 7", or the offer to link a round.
    private var roundLine: String {
        guard let round = rounds.round else { return "Scoring in Sonna Golf? Connect your round" }
        let name = !round.event.isEmpty ? round.event : !round.course.isEmpty ? round.course : "Your round"
        return details.overlay.hole.map { "\(name) \u{00B7} hole \($0)" } ?? name
    }

    private func working(_ status: String) -> some View {
        VStack(spacing: 0) {
            // Always a way out. A batch has its own: Stop here keeps what is already in.
            if !model.batching {
                HStack {
                    Button { model.reset() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark").font(.sonna(14, .bold))
                            Text("Cancel")
                        }
                        .font(.sonna(15, .bold))
                        .foregroundStyle(Sonna.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
            Spacer()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(Sonna.ink)
                Text(status)
                    .font(.sonna(18, .bold))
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
                .font(.sonna(18, .bold))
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
