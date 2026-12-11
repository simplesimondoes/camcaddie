import CamTraceKit
import SwiftUI

/// Someone else in the group being filmed. The phone's owner is not in this list: their
/// initials and score live in the video details, as they did before groups existed.
struct Partner: Codable, Identifiable, Equatable {
    var id = UUID()
    var initials = ""
    /// Score against par so far. Written on the video when scores are switched on in the video details.
    var scoreToPar = 0
    /// Which line colour, 1 to 3. Lime, 0, is the owner's.
    var colour = 1
    /// This player's id in the linked Sonna Golf round, when they were added from it.
    var sonna: String?
}

enum Players {
    /// Stands for the phone's owner where the video needs an id for every player.
    static let me = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    /// Partners at most: a fourball.
    static let most = 3

    static func tint(_ colour: Int) -> Color {
        let c = tracerColours[min(max(colour, 0), tracerColours.count - 1)]
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}

extension ShotDetails {
    /// True while the phone's owner is left out and the video shows only the partners.
    var ownerOut: Bool { sitsOut && !partners.isEmpty }

    /// More than one player in the video: there is a choice of who hits, and the
    /// video names everyone.
    var isGroup: Bool { everyone.count > 1 }

    /// Who hits first: the owner, or the first partner when the owner is left out.
    var lead: UUID? { ownerOut ? partners.first?.id : nil }

    func partner(_ id: UUID?) -> Partner? {
        guard let id else { return nil }
        return partners.first { $0.id == id }
    }

    /// Everyone in the video: the owner first, unless left out, then the partners. A nil id is the owner.
    var everyone: [UUID?] { (ownerOut ? [] : [nil]) + partners.map { Optional($0.id) } }

    /// What a player is called on the video: the name or initials typed for them, or a
    /// stand-in while there is none. The name is only what is shown: whose score it is
    /// goes by the player, not by what they are called.
    func name(_ id: UUID?) -> String {
        func shown(_ typed: String, else standIn: String) -> String {
            let typed = typed.trimmingCharacters(in: .whitespaces)
            return typed.isEmpty ? standIn : typed.count <= 3 ? typed.uppercased() : typed
        }
        if let at = partners.firstIndex(where: { $0.id == id }) { return shown(partners[at].initials, else: "P\(at + 2)") }
        return shown(overlay.initials, else: "P1")
    }

    /// A player's name short enough for a chip or a button: initials stay, a full name gives its first letters.
    func label(_ id: UUID?) -> String { shortName(name(id)) }

    /// A player's line colour. Someone filmed on their own gets the lime line.
    func colour(_ id: UUID?) -> Int { isGroup ? partner(id)?.colour ?? 0 : 0 }

    /// Score against par so far, or nil when scores are not shown.
    func score(_ id: UUID?) -> Int? {
        guard let mine = overlay.scoreToPar else { return nil }
        return partner(id)?.scoreToPar ?? mine
    }

    /// What is written over a shot hit by `player`: the same hole bar, with that
    /// player's name and score, and the whole group underneath.
    func overlay(for player: UUID?) -> ShotOverlay {
        var written = overlay
        guard !partners.isEmpty else { return written }
        if isGroup {
            written.players = everyone.map { id in
                OverlayPlayer(id: id ?? Players.me, initials: name(id), scoreToPar: score(id), colour: colour(id))
            }
        }
        // With the owner left out, a shot with no name on it is the first partner's.
        let hitting = partner(player)?.id ?? lead
        written.playing = hitting ?? Players.me
        written.initials = name(hitting)
        written.scoreToPar = score(hitting)
        return written
    }

    /// Adds a partner in the first line colour nobody has yet.
    @discardableResult
    func addPartner(initials: String = "", scoreToPar: Int = 0, sonna: String? = nil) -> Partner? {
        guard partners.count < Players.most else { return nil }
        let free = (1...Players.most).first { colour in !partners.contains { $0.colour == colour } } ?? 1
        let partner = Partner(initials: initials, scoreToPar: scoreToPar, colour: free, sonna: sonna)
        partners.append(partner)
        return partner
    }

    func remove(_ partner: Partner) {
        partners.removeAll { $0.id == partner.id }
        if partners.isEmpty { sitsOut = false }
        if playing == partner.id || (ownerOut && playing == nil) { playing = lead }
    }

    /// Leaves the owner out of the video, or puts them back.
    func leaveOut(_ out: Bool, on hole: HoleStore) {
        sitsOut = out
        if ownerOut, playing == nil { hit(by: lead, on: hole) }
    }

    /// Says who hits next, and moves the shot card on to that player's next shot.
    /// `keeping` leaves the club and distances alone: the shot is already on screen
    /// and only its owner is being put right.
    func hit(by player: UUID?, on hole: HoleStore, keeping: Bool = false) {
        guard playing != player else { return }
        playing = player
        var next = overlay
        next.shot = hole.nextShot(for: player)
        if !keeping {
            next.club = ""
            next.toPin = nil
            next.shotLength = nil
        }
        overlay = next
    }

    /// The Players row: who is in the video, or how many of the linked round's group could be.
    func playersSummary(round: SonnaRound?) -> String {
        if !partners.isEmpty { return everyone.map(label).joined(separator: ", ") }
        let others = round?.mates?.count ?? 0
        return others == 0 ? "Just you" : "Just you \u{00B7} \(others) more in your group"
    }

    /// The card that closes the hole video. `strokes` is what each player took, the owner under nil.
    func endCard(strokes: [UUID?: Int]) -> FilmEndCard {
        guard isGroup else { return overlay(for: lead).endCard(strokes: strokes[lead] ?? 1) }
        var card = FilmEndCard()
        var heading: [String] = []
        if let hole = overlay.hole { heading.append("Hole \(hole)") }
        if let par = overlay.par { heading.append("Par \(par)") }
        card.heading = heading.joined(separator: " \u{00B7} ")
        card.rows = everyone.map { id in
            let taken = strokes[id] ?? 1
            var total = ""
            if let par = overlay.par, let score = score(id) { total = ShotOverlay.scoreText(score + taken - par) }
            let result = overlay.par.map { holeResultName(strokes: taken, par: $0) } ?? (taken == 1 ? "1 shot" : "\(taken) shots")
            return FilmEndCard.Row(name: name(id), result: result, total: total, colour: colour(id))
        }
        if overlay.par != nil, overlay.scoreToPar != nil, let played = overlay.through.map({ $0 + 1 }) ?? overlay.hole {
            card.total = "Through \(played)"
        }
        card.watermark = overlay.watermark
        return card
    }

    /// The scorecard that closes the round video: the owner, and the partners who were
    /// added from the round. Nil until the round has a score on it.
    func roundCard(_ round: SonnaRound) -> RoundCard? {
        var card = RoundCard()
        card.heading = round.event
        card.course = round.course
        card.holes = round.order.map { RoundCard.Hole(number: $0.number, par: $0.par) }
        if !ownerOut {
            guard !round.strokes.isEmpty else { return nil }
            card.players = [RoundCard.Player(name: name(nil), colour: 0, strokes: round.strokes)]
        }
        for partner in partners {
            guard let mate = round.mates?.first(where: { $0.id == partner.sonna }), !mate.strokes.isEmpty else { continue }
            card.players.append(RoundCard.Player(name: name(partner.id), colour: colour(partner.id), strokes: mate.strokes))
        }
        guard !card.players.isEmpty else { return nil }
        card.watermark = overlay.watermark
        return card
    }

    /// Moves everyone on to the next tee after a hole that took each of them `strokes`.
    func advance(strokes: [UUID?: Int]) {
        if let par = overlay.par {
            for index in partners.indices { partners[index].scoreToPar += (strokes[partners[index].id] ?? par) - par }
        }
        overlay = overlay.advanced(strokes: strokes[nil] ?? overlay.par ?? 1)
        playing = lead
    }

    /// Takes in what the linked round knows: the owner's details, and the score of
    /// every partner who was added from that round.
    func take(_ round: SonnaRound, _ how: RoundTake, midHole: Bool, replacing previous: SonnaRound? = nil) {
        // A hole finished here but not yet entered in Sonna Golf: the figures here are the newer ones.
        let behind = how == .refreshed && (overlay.through ?? 0) > round.holesPlayed
        overlay.take(round, how, midHole: midHole, replacing: previous)
        guard !behind else { return }
        // A hole chosen by hand ahead of the card: nobody's score is known there yet.
        if how == .card, !(overlay.hole.map { round.hole($0) != nil && round.isSettled(before: $0) } ?? false) { return }
        for index in partners.indices {
            guard let id = partners[index].sonna, let mate = round.mates?.first(where: { $0.id == id }) else { continue }
            partners[index].scoreToPar = standing(mate, in: round)
        }
    }

    /// How a round mate stood on the tee of the hole being filmed.
    func standing(_ mate: SonnaRound.Mate, in round: SonnaRound) -> Int {
        guard let hole = overlay.hole, round.hole(hole) != nil else { return round.scoreToPar(mate.strokes) }
        return round.standing(before: hole, strokes: mate.strokes).score
    }

    /// Moves to a hole of the linked round, to film it or to make its video afterwards.
    func pick(hole number: Int, from round: SonnaRound) {
        var next = overlay
        next.hole = number
        next.shot = 1
        next.club = ""
        next.toPin = nil
        next.shotLength = nil
        overlay = next
        playing = lead
        take(round, .card, midHole: false)
    }

    /// What the linked round says each player took on the hole being filmed, the owner
    /// under nil. Empty for a hole not scored yet.
    func taken(in round: SonnaRound?) -> [UUID?: Int] {
        guard let round, let hole = overlay.hole else { return [:] }
        var taken: [UUID?: Int] = [:]
        if let mine = round.strokes[hole] { taken[nil] = mine }
        for partner in partners {
            guard let id = partner.sonna, let shots = round.mates?.first(where: { $0.id == id })?.strokes[hole] else { continue }
            taken[partner.id] = shots
        }
        return taken
    }
}

/// Who is hitting: one chip for each player, in their line colour.
struct PlayerChips: View {
    @Bindable var details: ShotDetails
    let hole: HoleStore
    /// True beside a shot already traced, whose club and distances stay when its player changes.
    var keeping = false

    var body: some View {
        PlayerPicker(details: details, current: details.playing) { details.hit(by: $0, on: hole, keeping: keeping) }
    }
}

/// One chip for each player in the video, one of them chosen.
struct PlayerPicker: View {
    let details: ShotDetails
    let current: UUID?
    let pick: (UUID?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(details.everyone, id: \.self) { id in
                let chosen = current == id
                Button { pick(id) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Players.tint(details.colour(id)))
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Sonna.signalInk.opacity(chosen ? 0.9 : 0), lineWidth: 1.5))
                        Text(details.label(id))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(chosen ? Sonna.signalInk : Sonna.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(chosen ? Sonna.signal : Sonna.paperSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(details.label(id))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

/// The group: who is in the video, in which colour, and how each of them stands.
struct PlayersView: View {
    @Bindable var details: ShotDetails
    let hole: HoleStore
    var round: SonnaRound?
    /// How many hole videos have already been made for the round video.
    var made = 0
    @Environment(\.dismiss) private var dismiss

    /// The other name a player from the linked round could go by: their full name as
    /// Sonna Golf has it, or their initials once the full name is in use.
    private func offer(_ typed: String, full: String?, initials: String) -> String? {
        guard let full, full.count > 3 else { return nil }
        let now = typed.trimmingCharacters(in: .whitespaces)
        if now.caseInsensitiveCompare(full) == .orderedSame { return initials.isEmpty ? nil : initials }
        return full
    }

    private func mate(_ partner: Partner) -> SonnaRound.Mate? {
        guard let id = partner.sonna else { return nil }
        return round?.mates?.first { $0.id == id }
    }

    /// The owner cannot be left out of a hole they already have a shot on.
    private var ownerHasShots: Bool { hole.shots.contains { $0.player == nil } }

    /// Players in the linked round's group who are not in the video yet.
    private var suggestions: [SonnaRound.Mate] {
        (round?.mates ?? []).filter { mate in !details.partners.contains { $0.sonna == mate.id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Players").sonnaLabel()
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 12)
            Text("Who is in\nthe video?").sonnaDisplay()
                .padding(.top, 4)
            Text("Each player gets a line in their own colour, and their score next to yours on the video.")
                .sonnaBody()
                .padding(.top, 10)

            ScrollView {
                VStack(spacing: 0) {
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    row(colour: 0, initials: $details.overlay.initials, prompt: "Your name or initials",
                        offer: offer(details.overlay.initials, full: round?.player, initials: round?.initials ?? ""), dimmed: details.ownerOut) {
                        Text(details.partners.isEmpty ? "You" : details.ownerOut ? "You, left out" : "You, in the video")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Sonna.inkMute)
                        if !details.partners.isEmpty {
                            Toggle("You are in the video", isOn: Binding(
                                get: { !details.ownerOut },
                                set: { details.leaveOut(!$0, on: hole) }))
                                .labelsHidden()
                                .tint(Sonna.switchOn)
                                .disabled(ownerHasShots)
                                .padding(.trailing, 2)
                        }
                    }
                    ForEach($details.partners) { $partner in
                        row(colour: details.colour(partner.id), initials: $partner.initials, prompt: "Name or initials",
                            offer: offer(partner.initials, full: mate(partner)?.name, initials: mate(partner)?.initials ?? "")) {
                            if details.overlay.scoreToPar != nil { score($partner.scoreToPar) }
                            Button { details.remove(partner) } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Sonna.inkMute)
                                    .frame(width: 44, height: 44)
                            }
                            .disabled(hole.has(partner.id))
                            .opacity(hole.has(partner.id) ? 0.3 : 1)
                            .accessibilityLabel("Remove \(details.label(partner.id))")
                        }
                    }
                    if details.ownerOut {
                        note(details.partners.count == 1
                             ? "You filmed it and are left out: the video shows only \(details.name(details.partners[0].id))."
                             : "You filmed it and are left out of the video.")
                    }
                    if ownerHasShots || details.partners.contains(where: { hole.has($0.id) }) {
                        note("A player with shots on this hole stays until the hole is finished.")
                    }
                    if made > 0 {
                        note(made == 1
                             ? "1 hole video is already made. It keeps the names it was made with."
                             : "\(made) hole videos are already made. They keep the names they were made with.")
                    }
                    if !details.partners.isEmpty, details.overlay.scoreToPar == nil {
                        note("Scores are off. Turn on Show score in Video details to write them on the video.")
                    }
                }
                .padding(.top, 22)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)

            if details.partners.count < Players.most {
                ForEach(suggestions.prefix(Players.most - details.partners.count), id: \.id) { mate in
                    Button {
                        details.addPartner(initials: mate.initials, scoreToPar: round.map { details.standing(mate, in: $0) } ?? 0, sonna: mate.id)
                    } label: {
                        Label("Add \(mate.name)", systemImage: "plus")
                    }
                    .buttonStyle(SonnaButtonStyle(variant: .soft))
                    .padding(.top, 8)
                }
                Button { details.addPartner() } label: {
                    Label(suggestions.isEmpty ? "Add a player" : "Add someone else", systemImage: "plus")
                }
                .buttonStyle(SonnaButtonStyle(variant: suggestions.isEmpty ? .primary : .quiet))
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
    }

    private func row<Trailing: View>(colour: Int, initials: Binding<String>, prompt: String, offer: String? = nil, dimmed: Bool = false,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle().fill(Players.tint(colour)).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Sonna.ink.opacity(0.15), lineWidth: 1))
                    .opacity(dimmed ? 0.45 : 1)
                TextField(prompt, text: Binding(
                    get: { initials.wrappedValue },
                    set: { initials.wrappedValue = String($0.prefix(24)) }))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .opacity(dimmed ? 0.45 : 1)
                trailing()
            }
            .frame(minHeight: 56)
            if let offer {
                // The name as Sonna Golf has it, one tap away, and the initials back again.
                Button { initials.wrappedValue = offer } label: {
                    Text("Use \(offer)")
                        .font(.system(size: 13, weight: .semibold))
                        .underline()
                        .foregroundStyle(Sonna.inkSoft)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .padding(.leading, 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -12)
                .padding(.bottom, 4)
            }
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    /// A partner's score against par, a tap at a time.
    private func score(_ value: Binding<Int>) -> some View {
        HStack(spacing: 2) {
            nudge("minus", value, by: -1)
            Text(ShotOverlay.scoreText(value.wrappedValue))
                .font(.system(size: 17, weight: .bold)).monospacedDigit()
                .foregroundStyle(Sonna.ink)
                .frame(minWidth: 40)
            nudge("plus", value, by: 1)
        }
    }

    private func nudge(_ symbol: String, _ value: Binding<Int>, by change: Int) -> some View {
        Button { value.wrappedValue = min(60, max(-30, value.wrappedValue + change)) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .frame(width: 36, height: 36)
                .background(Sonna.paperSoft, in: Circle())
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(change > 0 ? "One over" : "One under")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Sonna.inkMute)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
    }
}
