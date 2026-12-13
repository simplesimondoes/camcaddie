import CamTraceKit
import Observation
import SwiftUI

/// The hole, score and shot details written over a shared clip. Kept between
/// shots, so playing a hole means changing a number or two, not typing it all again.
@MainActor
@Observable
final class ShotDetails {
    private static let key = "shotOverlay"
    private static let partnersKey = "partners"
    private static let outKey = "ownerOut"

    var overlay: ShotOverlay {
        didSet {
            guard let data = try? JSONEncoder().encode(overlay), let text = String(data: data, encoding: .utf8) else { return }
            UserDefaults.standard.set(text, forKey: Self.key)
        }
    }

    /// The other players in the video, if it is a group's. See `Players.swift`.
    var partners: [Partner] {
        didSet {
            if let data = try? JSONEncoder().encode(partners) { UserDefaults.standard.set(data, forKey: Self.partnersKey) }
        }
    }

    /// Set when the phone's owner filmed someone else and is not in the video. It only
    /// counts while there is a partner to show instead: see `ownerOut`.
    var sitsOut: Bool {
        didSet { UserDefaults.standard.set(sitsOut, forKey: Self.outKey) }
    }

    /// Who hits the next shot: a partner's id, or nil for the phone's owner.
    var playing: UUID?

    /// Whether the player wants the Sonna Tracer logo. Only Pro, or the round's pass,
    /// lets it go: see `allow`.
    var showMark: Bool {
        didSet {
            UserDefaults.standard.set(showMark, forKey: Self.markKey)
            allow(allowed)
        }
    }
    private static let markKey = "showMark"

    /// True with Tracer Pro or this round's pass: the looks and the logo are the player's to change.
    private(set) var allowed = false

    /// Applies what the player has paid for to the next video: without it, the logo stays
    /// on and the colours stay natural.
    func allow(_ ok: Bool) {
        allowed = ok
        let mark = !ok || showMark ? Brand.name : ""
        if overlay.watermark != mark { overlay.watermark = mark }
        if !ok, overlay.look != nil { overlay.look = nil }
    }

    init() {
        var saved = ShotOverlay()
        if let text = UserDefaults.standard.string(forKey: Self.key), let data = text.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(ShotOverlay.self, from: data) {
            saved = decoded
        } else {
            saved.unit = Locale.current.measurementSystem == .metric ? "m" : "yd"
        }
        saved.watermark = Brand.name
        overlay = saved
        partners = UserDefaults.standard.data(forKey: Self.partnersKey).flatMap { try? JSONDecoder().decode([Partner].self, from: $0) } ?? []
        sitsOut = UserDefaults.standard.bool(forKey: Self.outKey)
        showMark = UserDefaults.standard.object(forKey: Self.markKey) as? Bool ?? true
        playing = lead
    }

    /// One line for the result screen, such as "Hole 7 · Shot 2 · 8 iron".
    var summary: String {
        var parts: [String] = []
        if let hole = overlay.hole { parts.append("Hole \(hole)") }
        if let shot = overlay.shot { parts.append("Shot \(shot)") }
        if !overlay.club.isEmpty { parts.append(overlay.club) }
        if parts.isEmpty, !overlay.course.isEmpty { parts.append(overlay.course) }
        return parts.isEmpty ? "Add" : parts.joined(separator: " \u{00B7} ")
    }

    func clear() {
        var empty = ShotOverlay()
        empty.unit = overlay.unit
        empty.watermark = Brand.name
        overlay = empty
        allow(allowed)
    }
}

struct DetailsView: View {
    @Bindable var details: ShotDetails
    /// The round linked from Sonna Golf, which knows the par and length of each hole.
    var round: SonnaRound?
    /// The link to Sonna Golf, offered first: a linked round fills in the course, the hole and the score.
    var rounds: RoundStore?
    /// True while shots are already filmed on the current hole, which keeps its number.
    var midHole = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var web
    @State private var selling = false
    /// Where the course and score come from. Opens on Sonna Golf once a round is linked
    /// or the account connected, and on typing it in before then.
    @State private var source: Source?

    enum Source: String, CaseIterable, Identifiable {
        case manual = "Type it in", sonnaGolf = "Sonna Golf"
        var id: Self { self }
    }

    private var shown: Source {
        if rounds == nil { return .manual }
        return source ?? ((rounds?.round != nil || rounds?.isConnected == true) ? .sonnaGolf : .manual)
    }

    var body: some View {
        NavigationStack {
            Form {
                if rounds != nil {
                    Section {
                        Picker("Course and score from", selection: Binding(get: { shown }, set: { source = $0 })) {
                            ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text(shown == .manual
                             ? "Type the course, hole and score for the card on the video."
                             : "Scoring in Sonna Golf? The course, hole, par, length and score come from your round.")
                    }
                }
                if shown == .sonnaGolf, let rounds {
                    sonnaGolf(rounds)
                    if rounds.round != nil {
                        Section("Hole") { NumberRow(label: "Hole", value: $details.overlay.hole, range: 1...18) }
                    }
                }
                if shown == .manual {
                Section("Hole") {
                    TextField("Course name", text: $details.overlay.course)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    NumberRow(label: "Hole", value: $details.overlay.hole, range: 1...18)
                    HStack(spacing: 16) {
                        Text("Par")
                        Picker("Par", selection: $details.overlay.par) {
                            Text("Off").tag(Int?.none)
                            ForEach(3...5, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                        }
                        .pickerStyle(.segmented)
                    }
                    NumberRow(label: "Length", value: $details.overlay.holeLength, range: 1...999)
                    HStack(spacing: 16) {
                        Text("Distances")
                        Picker("Distances", selection: $details.overlay.unit) {
                            Text("Yards").tag("yd")
                            Text("Metres").tag("m")
                        }
                        .pickerStyle(.segmented)
                    }
                }
                Section {
                    if !details.ownerOut {
                        TextField("Your name or initials", text: Binding(
                            get: { details.overlay.initials },
                            set: { details.overlay.initials = String($0.prefix(24)) }))
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                    }
                    Toggle("Show score", isOn: Binding(
                        get: { details.overlay.scoreToPar != nil },
                        set: { details.overlay.scoreToPar = $0 ? 0 : nil }))
                    if !details.ownerOut, let score = details.overlay.scoreToPar {
                        Stepper(value: Binding(get: { score }, set: { details.overlay.scoreToPar = $0 }), in: -30...60) {
                            HStack {
                                Text("Against par")
                                Spacer()
                                Text(score == 0 ? "E" : score > 0 ? "+\(score)" : "\u{2212}\(-score)")
                                    .fontWeight(.bold).monospacedDigit()
                            }
                        }
                    }
                    NumberRow(label: "Holes played", value: $details.overlay.through, range: 0...18)
                } header: {
                    Text("Score")
                } footer: {
                    if details.ownerOut { Text("You are not in this video. Names and scores are set under Players.") }
                }
                }
                Section("This shot") {
                    NumberRow(label: "Shot number", value: $details.overlay.shot, range: 1...20)
                    Picker("Club", selection: $details.overlay.club) {
                        Text("Off").tag("")
                        ForEach(ShotFacts.clubs, id: \.self) { Text($0).tag($0) }
                    }
                    NumberRow(label: "Shot length", value: $details.overlay.shotLength, range: 1...999)
                    Toggle("Count the length up as the ball flies", isOn: Binding(
                        get: { details.overlay.countUp ?? true },
                        set: { details.overlay.countUp = $0 }))
                        .tint(Sonna.switchOn)
                    NumberRow(label: "Distance to pin", value: $details.overlay.toPin, range: 1...999)
                }
                Section {
                    Picker("Look", selection: Binding(
                        get: { VideoLook(named: details.overlay.look) },
                        set: { look in
                            guard look == .natural || details.allowed else { selling = true; return }
                            details.overlay.look = look == .natural ? nil : look.rawValue
                        })) {
                        ForEach(VideoLook.allCases) { look in
                            Text(look == .natural || details.allowed ? look.title : "\(look.title) (Pro)").tag(look)
                        }
                    }
                    Toggle(isOn: Binding(
                        get: { !details.allowed || details.showMark },
                        set: { on in
                            guard details.allowed else { selling = true; return }
                            details.showMark = on
                        })) {
                        Text(details.allowed ? "Sonna Tracer logo" : "Sonna Tracer logo (Pro to turn off)")
                    }
                    .tint(Sonna.switchOn)
                } header: {
                    Text("Look")
                } footer: {
                    Text("Colours apply to the whole video when it is made. The preview stays natural.")
                }
                Section {
                    Button("Clear everything", role: .destructive) { details.clear() }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: details.overlay.hole) { card() }
            .onChange(of: details.overlay.unit) { card() }
            .tint(Sonna.ink)
            .navigationTitle("Course and hole")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $selling) { PaywallView(reason: .look) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold) }
            }
        }
    }
}

extension DetailsView {
    /// Linked: the round, and the hole it says is next. Connected: the player's other
    /// rounds to pick from. Neither: the way to connect.
    @ViewBuilder
    private func sonnaGolf(_ rounds: RoundStore) -> some View {
        Section {
            if let linked = rounds.round {
                VStack(alignment: .leading, spacing: 2) {
                    Text(!linked.event.isEmpty ? linked.event : !linked.course.isEmpty ? linked.course : "Your round").fontWeight(.bold)
                    Text(RoundLinkView.score(linked)).font(.sonna(15)).foregroundStyle(Sonna.inkMute)
                }
                if let next = linked.nextHole, details.overlay.hole != next, !midHole {
                    Button {
                        details.pick(hole: next, from: linked)
                    } label: {
                        Label("Use hole \(next), the next to play", systemImage: "flag")
                    }
                }
                Button {
                    let before = rounds.round
                    Task { if let fresh = await rounds.refresh() { details.take(fresh, .refreshed, midHole: midHole, replacing: before) } }
                } label: {
                    Label(rounds.busy ? "Reading the round" : "Update the score", systemImage: "arrow.clockwise")
                }
                .disabled(rounds.busy)
                Button("Unlink this round", role: .destructive) {
                    if details.overlay.initials == linked.initials { details.overlay.initials = "" }
                    rounds.unlink()
                }
            } else if !rounds.isConnected {
                Button { connect(rounds) } label: {
                    Label(rounds.busy ? "Reading the round" : "Connect to Sonna Golf", systemImage: "link")
                        .fontWeight(.bold)
                }
                .disabled(rounds.busy)
            }
            if let problem = rounds.problem {
                Text(problem).font(.sonna(13)).foregroundStyle(Sonna.inkMute)
            }
        } header: {
            Text("From Sonna Golf")
        } footer: {
            Text(rounds.round != nil
                 ? "Pick any hole below to change it. Its par and length come from the round."
                 : rounds.isConnected
                 ? "Pick the round to put on the video."
                 : "Scoring in Sonna Golf? Connect once and the course, hole, par, length and your score are filled in for you.")
        }
        if rounds.isConnected && !midHole {
            Section {
                ForEach(rounds.myRounds) { mine in
                    Button {
                        let before = rounds.round
                        Task {
                            if let linked = await rounds.link(mine) {
                                details.take(linked, .linked, midHole: midHole, replacing: before)
                                if let next = linked.nextHole { details.pick(hole: next, from: linked) }
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mine.title).foregroundStyle(Sonna.ink)
                                Text(mine.detail).font(.sonna(13)).foregroundStyle(Sonna.inkMute)
                            }
                            Spacer()
                            if mine.live == true {
                                Text("Live").font(.sonna(12, .heavy)).foregroundStyle(Sonna.signalInk)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Sonna.signal, in: Capsule())
                            }
                        }
                    }
                    .disabled(rounds.busy)
                }
                if rounds.myRounds.isEmpty {
                    Text("No rounds yet. Start one in Sonna Golf and it shows up here.").foregroundStyle(Sonna.inkMute)
                }
                Button("Disconnect from Sonna Golf", role: .destructive) { rounds.disconnect() }
            } header: {
                Text("Your rounds")
            }
            .task { await rounds.loadMyRounds() }
        }
    }

    private func connect(_ rounds: RoundStore) {
        Task { await rounds.connectAndSuggest(with: web, details: details, midHole: midHole) }
    }

    /// A different hole or unit: take that hole's par and length from the linked round.
    private func card() {
        guard let round = rounds?.round ?? round else { return }
        details.take(round, .card, midHole: true)
    }
}

/// A whole number that may be left empty, in which case it is not shown on the clip.
private struct NumberRow: View {
    let label: String
    @Binding var value: Int?
    let range: ClosedRange<Int>

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("Off", text: Binding(
                get: { value.map(String.init) ?? "" },
                set: { text in
                    let digits = text.filter(\.isNumber)
                    value = Int(digits).map { min(max($0, range.lowerBound), range.upperBound) }
                }))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .fontWeight(.semibold)
                .frame(maxWidth: 120)
        }
    }
}
