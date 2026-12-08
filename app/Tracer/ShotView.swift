import CamTraceKit
import SwiftUI

/// What one shot's card says: who hit it, which shot it was, with what, and how far.
struct ShotFacts: Equatable {
    /// A partner's id, or nil for the phone's owner.
    var player: UUID?
    var shot: Int?
    var club = ""
    var toPin: Int?
    var shotLength: Int?

    static let clubs = ["Driver", "3 wood", "5 wood", "7 wood", "Hybrid", "2 iron", "3 iron", "4 iron", "5 iron", "6 iron",
                        "7 iron", "8 iron", "9 iron", "Pitching wedge", "Gap wedge", "Sand wedge", "Lob wedge", "Putter"]

    /// "7 iron · 285 yd", or nothing while neither club nor distance is set.
    func summary(unit: String) -> String {
        var parts: [String] = []
        if !club.isEmpty { parts.append(club) }
        if let shotLength { parts.append("\(shotLength) \(unit)") }
        if let toPin { parts.append("\(toPin) \(unit) to pin") }
        return parts.joined(separator: " \u{00B7} ")
    }
}

extension ShotDetails {
    /// The shot about to be added, as one value the shot sheet can change.
    var facts: ShotFacts {
        get { ShotFacts(player: playing, shot: overlay.shot, club: overlay.club, toPin: overlay.toPin, shotLength: overlay.shotLength) }
        set {
            let who = partner(newValue.player)?.id
            if playing != who { playing = who }
            var next = overlay
            next.shot = newValue.shot
            next.club = newValue.club
            next.toPin = newValue.toPin
            next.shotLength = newValue.shotLength
            if next != overlay { overlay = next }
        }
    }

    /// The hole only, such as "Hole 7 · Par 4", for a screen that shows the shot on its own row.
    var holeSummary: String {
        var parts: [String] = []
        if let hole = overlay.hole { parts.append("Hole \(hole)") }
        if let par = overlay.par { parts.append("Par \(par)") }
        if parts.isEmpty, !overlay.course.isEmpty { parts.append(overlay.course) }
        return parts.isEmpty ? "Add" : parts.joined(separator: " \u{00B7} ")
    }
}

/// One shot's details: who hit it, the club, and the distances. Used for the shot
/// just traced and for one already in the hole.
struct ShotView: View {
    @Binding var facts: ShotFacts
    let details: ShotDetails
    /// The number the shot takes when it is given to another player.
    let number: (UUID?) -> Int
    @Environment(\.dismiss) private var dismiss

    private var unit: String { details.overlay.unit == "m" ? "m" : "yd" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Shot details").sonnaLabel()
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 12)
            Text(details.partners.isEmpty ? "Shot \(facts.shot ?? 1)" : "\(details.label(facts.player)), shot \(facts.shot ?? 1)").sonnaDisplay()
                .padding(.top, 4)
            Text("Written on the shot's card in the video. Anything left empty is left off.")
                .sonnaBody()
                .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if details.isGroup {
                        heading("Who hit it")
                        PlayerPicker(details: details, current: facts.player) { id in
                            guard facts.player != id else { return }
                            facts.player = id
                            facts.shot = number(id)
                        }
                    }

                    heading("Club")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(ShotFacts.clubs, id: \.self) { club in
                            let chosen = facts.club == club
                            Button { facts.club = chosen ? "" : club } label: {
                                Text(club)
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundStyle(chosen ? Sonna.signalInk : Sonna.ink)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(chosen ? Sonna.signal : Sonna.paperSoft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }

                    heading("Distance")
                    Rectangle().fill(Sonna.line).frame(height: 1)
                    distance("Shot length", $facts.shotLength)
                    distance("To the pin", $facts.toPin)

                    HStack {
                        Text("Shot number").font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkMute)
                        Spacer()
                        nudge("minus", by: -1)
                        Text("\(facts.shot ?? 1)")
                            .font(.system(size: 17, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Sonna.ink)
                            .frame(minWidth: 32)
                        nudge("plus", by: 1)
                    }
                    .frame(minHeight: 56)
                    Rectangle().fill(Sonna.line).frame(height: 1)
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(.horizontal, 20)
        .background(Sonna.paper.ignoresSafeArea())
    }

    private func heading(_ text: String) -> some View {
        Text(text).sonnaLabel()
            .padding(.top, 22)
            .padding(.bottom, 10)
    }

    /// A distance that may be left empty, in the video's unit.
    private func distance(_ label: String, _ value: Binding<Int?>) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkMute)
                Spacer()
                TextField("Off", text: Binding(
                    get: { value.wrappedValue.map(String.init) ?? "" },
                    set: { text in value.wrappedValue = Int(text.filter(\.isNumber).prefix(3)).map { min(max($0, 1), 999) } }))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(maxWidth: 120)
                    .accessibilityLabel(label)
                Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkMute)
            }
            .frame(minHeight: 56)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func nudge(_ symbol: String, by change: Int) -> some View {
        Button { facts.shot = min(20, max(1, (facts.shot ?? 1) + change)) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .frame(width: 36, height: 36)
                .background(Sonna.paperSoft, in: Circle())
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(change > 0 ? "One shot later" : "One shot earlier")
    }
}
