import CamTraceKit
import SwiftUI

/// The round linked from Sonna Golf: what it is, where the player stands, and the
/// way to link one or let it go.
struct RoundLinkView: View {
    let rounds: RoundStore
    @Bindable var details: ShotDetails
    let reel: ReelStore
    /// True while shots are already filmed on the current hole.
    let midHole: Bool
    /// True on the Round tab, where there is nothing to close.
    var embedded = false
    /// Called when a hole is picked, so the tab can move to filming it.
    var picked: () -> Void = {}
    /// Opens the players sheet, on the Round tab.
    var players: (() -> Void)?
    var playersSummary = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var web

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Sonna Golf").sonnaLabel()
                Spacer()
                if !embedded {
                    Button("Done") { dismiss() }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.ink)
                        .frame(height: 44)
                }
            }
            .frame(minHeight: 44)
            .padding(.top, 12)

            if let round = rounds.round {
                linked(round)
            } else {
                unlinked
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Sonna.paper.ignoresSafeArea())
    }

    private func linked(_ round: SonnaRound) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(!round.event.isEmpty ? round.event : !round.course.isEmpty ? round.course : "Your round").sonnaDisplay()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 4)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("The hole, par, length and score come from this round. Pick a hole to film it, or to make its video after the round.")
                        .sonnaBody()
                        .padding(.top, 10)

                    VStack(spacing: 0) {
                        Rectangle().fill(Sonna.line).frame(height: 1)
                        if !round.player.isEmpty { SonnaRow(label: "Player", value: round.player) }
                        if !round.course.isEmpty { SonnaRow(label: "Course", value: round.course) }
                        SonnaRow(label: "Score", value: round.nextHole == nil && round.holesPlayed > 0 ? "\(Self.score(round)), finished" : Self.score(round))
                        TimelineView(.periodic(from: .now, by: 30)) { _ in
                            SonnaRow(label: "Updated", value: Self.age(round.fetched))
                        }
                        playersRow
                    }
                    .padding(.top, 22)

                    holes(round)
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            problem

            Button {
                let before = rounds.round
                Task {
                    if let fresh = await rounds.refresh() { details.take(fresh, .refreshed, midHole: midHole, replacing: before) }
                }
            } label: {
                if rounds.busy {
                    HStack(spacing: 10) {
                        ProgressView().tint(Sonna.paper)
                        Text("Reading the round")
                    }
                } else {
                    Label("Update from Sonna Golf", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(SonnaButtonStyle())
            .disabled(rounds.busy)
            Button("Pick another round") { connect() }
                .buttonStyle(SonnaButtonStyle(variant: .soft))
                .padding(.top, 8)
                .disabled(rounds.busy || midHole)
            Button("Unlink this round") {
                // Initials that came from this round go with it; typed ones stay.
                if details.overlay.initials == round.initials { details.overlay.initials = "" }
                rounds.unlink()
            }
                .buttonStyle(SonnaButtonStyle(variant: .quiet))
                .padding(.top, 4)
        }
    }

    private var unlinked: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Link your round").sonnaDisplay()
                .padding(.top, 4)
            Text("Scoring in Sonna Golf? Connect, pick the round, and the hole, par, length and your score are written on the video without typing them in.")
                .sonnaBody()
                .padding(.top, 10)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                step("1", "Sign in to Sonna Golf")
                step("2", "Pick the round, live or already played")
                step("3", "Film the holes, and the scores follow")
                playersRow
            }
            .padding(.top, 22)

            problem

            Spacer()

            if rounds.busy {
                HStack(spacing: 10) {
                    ProgressView().tint(Sonna.ink)
                    Text("Reading the round").font(.system(size: 15, weight: .bold)).foregroundStyle(Sonna.ink)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                Button("Connect to Sonna Golf") { connect() }
                    .buttonStyle(SonnaButtonStyle(variant: .signal))
                HStack(spacing: 10) {
                    Text("Have a link from Sonna Golf instead?")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Sonna.inkMute)
                    Spacer()
                    PasteButton(payloadType: String.self) { pasted in
                        Task { @MainActor in paste(pasted.first ?? "") }
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonBorderShape(.capsule)
                    .tint(Sonna.paperSoft)
                    .foregroundStyle(Sonna.ink)
                }
                .padding(.top, 14)
            }
        }
    }

    @ViewBuilder private var playersRow: some View {
        if let players {
            Button(action: players) {
                SonnaRow(label: "Players", value: playersSummary, opens: true)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var problem: some View {
        if let problem = rounds.problem {
            Text(problem)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Sonna.ink)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Sonna.paperSoft, in: RoundedRectangle(cornerRadius: 12))
                .padding(.top, 16)
        }
    }

    /// Opens Sonna Golf's round picker, and links the round the player picks there.
    private func connect() {
        rounds.problem = nil
        let before = rounds.round
        Task {
            switch await SonnaConnect.pick(with: web) {
            case .picked(let pass):
                if let round = await rounds.link(pass) { details.take(round, .linked, midHole: midHole, replacing: before) }
            case .closed: break
            case .failed: rounds.problem = SonnaConnect.problem
            }
        }
    }

    private func paste(_ text: String) {
        guard let pass = RoundPass(text: text) else {
            rounds.problem = "That is not a link from Sonna Golf. Copy the link from your round and try again."
            return
        }
        let before = rounds.round
        Task {
            if let round = await rounds.link(pass) { details.take(round, .linked, midHole: midHole, replacing: before) }
        }
    }

    private func step(_ number: String, _ text: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(number)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Sonna.signalInk)
                    .frame(width: 26, height: 26)
                    .background(Sonna.signal, in: Circle())
                Text(text)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Sonna.ink)
                Spacer()
            }
            .padding(.vertical, 14)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    /// "+2 through 6", or that nothing is scored yet.
    static func score(_ round: SonnaRound) -> String {
        let played = round.holesPlayed
        guard played > 0 else { return "No holes scored yet" }
        return "\(ShotOverlay.scoreText(round.scoreToPar)) through \(played)"
    }

    /// The card, hole by hole in the order played. Tapping one moves the video to that
    /// hole, with the score everyone had on its tee.
    private func holes(_ round: SonnaRound) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Holes").sonnaLabel()
                .padding(.top, 26)
                .padding(.bottom, 10)
            Rectangle().fill(Sonna.line).frame(height: 1)
            ForEach(round.order, id: \.number) { card in
                let current = details.overlay.hole == card.number
                Button {
                    // The hole being filmed keeps its shots and their numbers.
                    if !(midHole && current) { details.pick(hole: card.number, from: round) }
                    picked()
                    dismiss()
                } label: {
                    row(card, in: round, current: current)
                }
                .buttonStyle(.plain)
                .disabled(midHole && !current)
                .opacity(midHole && !current ? 0.4 : 1)
                .accessibilityLabel("Hole \(card.number)")
                .accessibilityAddTraits(current ? .isSelected : [])
            }
            if midHole, let filming = details.overlay.hole {
                Text("Finish hole \(filming), or remove its shots, to move to another hole.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Sonna.inkMute)
                    .padding(.top, 12)
            }
        }
        .padding(.bottom, 16)
    }

    private func row(_ card: SonnaRound.Hole, in round: SonnaRound, current: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("\(card.number)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(current ? Sonna.signalInk : Sonna.ink)
                    .frame(width: 28, height: 28)
                    .background(current ? Sonna.signal : Sonna.paperSoft, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.describe(card, unit: details.overlay.unit))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Sonna.ink)
                    if current {
                        Text("On the video now")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Sonna.inkMute)
                    }
                }
                Spacer()
                if reel.has(hole: card.number) {
                    Image(systemName: "film")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Sonna.inkMute)
                        .accessibilityLabel("Video made")
                }
                Text(round.strokes[card.number].map(String.init) ?? (round.noReturn.contains(card.number) ? "NR" : ""))
                    .font(.system(size: 17, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Sonna.ink)
                    .frame(minWidth: 28, alignment: .trailing)
            }
            .frame(minHeight: 48)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
        .contentShape(Rectangle())
    }

    /// "Par 4 · 365 m", as far as the card knows.
    private static func describe(_ card: SonnaRound.Hole, unit: String) -> String {
        var parts: [String] = []
        if let par = card.par { parts.append("Par \(par)") }
        if let metres = card.metres {
            parts.append(unit == "m" ? "\(metres) m" : "\(Int((Double(metres) * 1.0936).rounded())) yd")
        }
        return parts.isEmpty ? "Hole \(card.number)" : parts.joined(separator: " \u{00B7} ")
    }

    private static func age(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago" }
        let hours = minutes / 60
        return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
    }
}
