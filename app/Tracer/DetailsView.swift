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

    /// Who hits the next shot: a partner's id, or nil for the phone's owner.
    var playing: UUID?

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
    }
}

struct DetailsView: View {
    @Bindable var details: ShotDetails
    /// The round linked from Sonna Golf, which knows the par and length of each hole.
    var round: SonnaRound?
    @Environment(\.dismiss) private var dismiss

    private static let clubs = ["Driver", "3 wood", "5 wood", "7 wood", "Hybrid", "2 iron", "3 iron", "4 iron", "5 iron", "6 iron",
                                "7 iron", "8 iron", "9 iron", "Pitching wedge", "Gap wedge", "Sand wedge", "Lob wedge", "Putter"]

    var body: some View {
        NavigationStack {
            Form {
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
                Section("Score") {
                    TextField("Your initials", text: $details.overlay.initials)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Toggle("Show score", isOn: Binding(
                        get: { details.overlay.scoreToPar != nil },
                        set: { details.overlay.scoreToPar = $0 ? 0 : nil }))
                    if let score = details.overlay.scoreToPar {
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
                }
                Section("This shot") {
                    NumberRow(label: "Shot number", value: $details.overlay.shot, range: 1...20)
                    Picker("Club", selection: $details.overlay.club) {
                        Text("Off").tag("")
                        ForEach(Self.clubs, id: \.self) { Text($0).tag($0) }
                    }
                    NumberRow(label: "Distance to pin", value: $details.overlay.toPin, range: 1...999)
                }
                Section {
                    Button("Clear everything", role: .destructive) { details.clear() }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: details.overlay.hole) { card() }
            .onChange(of: details.overlay.unit) { card() }
            .tint(Sonna.ink)
            .navigationTitle("Video details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold) }
            }
        }
    }
}

extension DetailsView {
    /// A different hole or unit: take that hole's par and length from the linked round.
    private func card() {
        guard let round else { return }
        details.overlay.take(round, .card, midHole: true)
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
