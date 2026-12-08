import CamTraceKit
import SwiftUI

/// The round linked from Sonna Golf: what it is, where the player stands, and the
/// way to link one or let it go.
struct RoundLinkView: View {
    let rounds: RoundStore
    @Bindable var details: ShotDetails
    /// True while shots are already filmed on the current hole.
    let midHole: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Sonna Golf").sonnaLabel()
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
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
            Text(round.event.isEmpty ? "Your round" : round.event).sonnaDisplay()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 4)
            Text("The hole, par, length and your score come from this round. They are written on the video for you.")
                .sonnaBody()
                .padding(.top, 10)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                if !round.player.isEmpty { SonnaRow(label: "Player", value: round.player) }
                if !round.course.isEmpty { SonnaRow(label: "Course", value: round.course) }
                SonnaRow(label: "Score", value: Self.score(round))
                SonnaRow(label: round.nextHole == nil ? "Round" : "Next hole", value: Self.next(round, unit: details.overlay.unit))
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    SonnaRow(label: "Updated", value: Self.age(round.fetched))
                }
            }
            .padding(.top, 22)

            problem

            Spacer()

            Button {
                Task {
                    if let fresh = await rounds.refresh() { details.overlay.take(fresh, .refreshed, midHole: midHole) }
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
            Text("Playing a round in Sonna Golf? Link it, and the hole, par, length and your score are written on the video without typing them in.")
                .sonnaBody()
                .padding(.top, 10)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                step("1", "Open your round in Sonna Golf")
                step("2", "Choose Film with Sonna Tracer")
                step("3", "The round opens here, linked")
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
                Text("Have a link from Sonna Golf instead? Copy it, then paste it here.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Sonna.inkMute)
                    .padding(.bottom, 10)
                PasteButton(payloadType: String.self) { pasted in
                    Task { @MainActor in paste(pasted.first ?? "") }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .tint(Sonna.ink)
                .frame(maxWidth: .infinity)
            }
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

    private func paste(_ text: String) {
        guard let pass = RoundPass(text: text) else {
            rounds.problem = "That is not a link from Sonna Golf. Copy the link from your round and try again."
            return
        }
        let before = rounds.round
        Task {
            if let round = await rounds.link(pass) { details.overlay.take(round, .linked, midHole: midHole, replacing: before) }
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

    /// "Hole 7 · Par 4 · 365 m", or that the round is finished.
    private static func next(_ round: SonnaRound, unit: String) -> String {
        guard let number = round.nextHole else { return "Finished" }
        var parts = ["Hole \(number)"]
        if let card = round.hole(number) {
            if let par = card.par { parts.append("Par \(par)") }
            if let metres = card.metres {
                parts.append(unit == "m" ? "\(metres) m" : "\(Int((Double(metres) * 1.0936).rounded())) yd")
            }
        }
        return parts.joined(separator: " \u{00B7} ")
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
