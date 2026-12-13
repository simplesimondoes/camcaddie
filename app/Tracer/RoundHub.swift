import SwiftUI

/// The pages the Round tab opens.
enum RoundPage: Hashable { case hole, reel, highlights }

/// The Round tab: everything a day of golf builds up, one tap from each. The hole being
/// filmed, the round video its finished holes join into, and the highlights.
struct RoundHub: View {
    let hole: HoleStore
    let details: ShotDetails
    let rounds: RoundStore
    let reel: ReelStore
    let highlights: HighlightStore
    /// "Saturday Roll Up · hole 7", or the offer to connect.
    let roundLine: String
    let course: () -> Void
    let open: (RoundPage) -> Void

    private var title: String {
        guard let round = rounds.round else { return "Today\u{2019}s round" }
        return !round.event.isEmpty ? round.event : !round.course.isEmpty ? round.course : "Your round"
    }

    /// Under the title: the round's state in Sonna Golf, or the offer to connect one.
    private var linkLine: String {
        guard rounds.round != nil else { return roundLine }
        return details.overlay.hole.map { "Scored in Sonna Golf \u{00B7} on hole \($0)" } ?? "Scored in Sonna Golf"
    }

    private var holeDetail: String {
        guard !hole.shots.isEmpty else { return "Add each shot as you play it, and clips between. Finish it for one video with the score." }
        let shots = hole.golfShots.count, clips = hole.shots.count - shots
        var parts = [shots == 1 ? "1 shot" : "\(shots) shots"]
        if clips > 0 { parts.append(clips == 1 ? "1 clip" : "\(clips) clips") }
        return parts.joined(separator: ", ") + ". Add the next one, or finish it."
    }

    private var reelDetail: String {
        guard !reel.films.isEmpty else { return "Finished holes gather here. Trim them, add clips of your own, and join them into one video." }
        return "\(reel.summary), \(HighlightsView.clock(reel.films.reduce(0) { $0 + $1.shown })). Trim, reorder, add clips."
    }

    private var highlightCount: Int { highlights.items.count + hole.shots.filter { $0.isStarred && !highlights.has(source: $0.id) }.count }

    private var highlightDetail: String {
        guard highlightCount > 0 else { return "Star your best shots, single or in a hole, for one short video to post." }
        return highlightCount == 1 ? "1 starred shot, ready to make into a video." : "\(highlightCount) starred shots, ready to make into one video."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Round").sonnaLabel()
                    .padding(.top, 8)
                Text(title).sonnaDisplay()
                    .lineLimit(2)
                    .padding(.top, 6)
                Button(action: course) {
                    HStack(spacing: 6) {
                        Image(systemName: rounds.round == nil ? "link" : "flag.fill").font(.sonna(12, .bold))
                        Text(linkLine).lineLimit(1)
                        Image(systemName: "chevron.right").font(.sonna(11, .bold))
                    }
                    .font(.sonna(14, .semibold))
                    .foregroundStyle(Sonna.signalText)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)

                VStack(spacing: 10) {
                    card(icon: "flag.fill",
                         title: hole.shots.isEmpty ? "Film a hole" : (details.overlay.hole.map { "Hole \($0) in progress" } ?? "A hole in progress"),
                         detail: holeDetail, highlighted: !hole.shots.isEmpty) { open(.hole) }
                    card(icon: "film.stack", title: "Round video", detail: reelDetail) { open(.reel) }
                    card(icon: "star.fill", title: "Highlights", detail: highlightDetail) { open(.highlights) }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .frame(maxWidth: Sonna.readable, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Sonna.paper.ignoresSafeArea())
        .navigationTitle("Round")
        .toolbar(.hidden, for: .navigationBar)
    }

    private func card(icon: String, title: String, detail: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { HubCard(icon: icon, title: title, detail: detail, highlighted: highlighted) }
            .buttonStyle(.plain)
    }
}

/// One way in, as the Round and Trace tabs show them: an icon, what it is, and one line on
/// what it is for, so the choices read apart at a glance.
struct HubCard: View {
    let icon: String
    let title: String
    let detail: String
    var highlighted = false
    /// The Trace tab's shorter cards, with room left for the clip above them.
    var compact = false

    var body: some View {
        HStack(alignment: compact ? .center : .top, spacing: 14) {
            Image(systemName: icon)
                .font(.sonna(compact ? 15 : 16, .semibold))
                .foregroundStyle(Sonna.signalInk)
                .frame(width: compact ? 36 : 38, height: compact ? 36 : 38)
                .background(Sonna.signal, in: Circle())
            VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                Text(title).font(.sonna(compact ? 16 : 17, .bold)).foregroundStyle(Sonna.ink)
                Text(detail).font(.sonna(compact ? 13 : 14, .medium)).foregroundStyle(Sonna.inkMute)
                    .lineLimit(compact ? 2 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.sonna(13, .bold)).foregroundStyle(Sonna.inkMute)
                .padding(.top, compact ? 0 : 12)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, compact ? 11 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Sonna.paperSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Sonna.signal, lineWidth: highlighted ? 2 : 0))
        .contentShape(Rectangle())
    }
}
