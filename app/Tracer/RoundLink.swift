import CamTraceKit
import Foundation
import Observation
import Security

/// What Sonna Golf hands over to link a round: a token and, when it is known, which
/// round. For an event round the token is the player's scoring token, the same one the
/// Sonna Golf watch app uses. A Quick Play round has no such token, so Sonna Golf issues
/// one that reads that round and nothing else.
struct RoundPass: Codable, Equatable {
    var token: String
    var round: String?
    /// True for a Quick Play round. Missing in a pass saved before those could be linked.
    var quick: Bool?

    /// Reads a pass out of `sonnatracer://round?token=…&round=…`, or out of a Sonna Golf
    /// web link that carries the token. Anything else is not a pass.
    init?(link: URL) {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
        let scheme = parts.scheme?.lowercased() ?? "", host = parts.host?.lowercased() ?? ""
        let web = scheme == "https" && ["sonnagolf.com", "caddielive.golf"].contains { host == $0 || host.hasSuffix("." + $0) }
        guard scheme == "sonnatracer" || web else { return nil }
        let items = parts.queryItems ?? []
        guard let token = items.first(where: { $0.name == "token" })?.value,
              (20...200).contains(token.count),
              token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        self.token = token
        var round = items.first { $0.name == "round" }?.value
        if round == nil {
            // Sonna Golf's own links carry the round in the path: …/rounds/<id>/group-score
            let path = link.pathComponents
            if let at = path.firstIndex(of: "rounds"), at + 1 < path.count { round = path[at + 1] }
        }
        self.round = round.flatMap { UUID(uuidString: $0) }?.uuidString.lowercased()
        if items.first(where: { $0.name == "kind" })?.value == "quick" { quick = true }
    }

    /// Finds a pass in pasted text, which may be a link with words around it.
    init?(text: String) {
        for word in text.split(whereSeparator: \.isWhitespace) {
            if let link = URL(string: String(word)), let pass = RoundPass(link: link) {
                self = pass
                return
            }
        }
        return nil
    }
}

/// A round being played in Sonna Golf, as far as the tracer needs it: the card and
/// what the player has scored so far.
struct SonnaRound: Codable, Equatable {
    struct Hole: Codable, Equatable {
        var number: Int
        var par: Int?
        /// Length from the player's tee in metres. Sonna Golf does not know it for every course.
        var metres: Int?
    }

    var event: String
    var course: String
    var player: String
    var startingHole: Int
    var holes: [Hole]
    /// Strokes taken on each hole scored so far.
    var strokes: [Int: Int]
    /// Holes given up on: played, but with no number to count.
    var noReturn: [Int]
    var fetched: Date
    /// The others in this player's group. Missing in a round saved before groups could be filmed.
    var mates: [Mate]?

    /// Another player in the group, as far as a video needs them.
    struct Mate: Codable, Equatable {
        var id: String
        var name: String
        var strokes: [Int: Int]

        var initials: String {
            String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
        }
    }

    /// The holes in the order this player meets them, which starts on the tenth in a shotgun start.
    var order: [Hole] {
        let sorted = holes.sorted { $0.number < $1.number }
        guard let first = sorted.firstIndex(where: { $0.number == startingHole }) else { return sorted }
        return Array(sorted[first...] + sorted[..<first])
    }

    func hole(_ number: Int) -> Hole? { holes.first { $0.number == number } }

    func isPlayed(_ number: Int) -> Bool { strokes[number] != nil || noReturn.contains(number) }

    /// The holes this player meets before `number`.
    private func holes(before number: Int) -> [Hole] {
        let order = order
        guard let at = order.firstIndex(where: { $0.number == number }) else { return order }
        return Array(order[..<at])
    }

    /// True when every hole before `number` is scored, so the card says exactly how
    /// the player stood on its tee.
    func isSettled(before number: Int) -> Bool { holes(before: number).allSatisfy { isPlayed($0.number) } }

    /// The score against par on the tee of `number`, and how many holes were behind
    /// the player by then. Give a round mate's strokes for their score, not this player's.
    func standing(before number: Int, strokes other: [Int: Int]? = nil) -> (score: Int, through: Int) {
        let earlier = holes(before: number)
        let taken = other ?? strokes
        let score = earlier.reduce(0) { sum, hole in
            guard let shots = taken[hole.number], let par = hole.par else { return sum }
            return sum + shots - par
        }
        return (score, earlier.filter { other == nil ? isPlayed($0.number) : taken[$0.number] != nil }.count)
    }

    var holesPlayed: Int { holes.filter { isPlayed($0.number) }.count }

    /// Strokes against par over the holes scored so far.
    var scoreToPar: Int { scoreToPar(strokes) }

    /// The same sum for anyone's strokes on this card.
    func scoreToPar(_ strokes: [Int: Int]) -> Int {
        holes.reduce(0) { sum, hole in
            guard let taken = strokes[hole.number], let par = hole.par else { return sum }
            return sum + taken - par
        }
    }

    /// The first hole not scored yet, or nil once the round is finished.
    var nextHole: Int? { order.first { !isPlayed($0.number) }?.number }

    /// The hole played after `number`.
    func hole(after number: Int) -> Int? {
        let order = order
        guard let at = order.firstIndex(where: { $0.number == number }), at + 1 < order.count else { return nil }
        return order[at + 1].number
    }

    var initials: String {
        String(player.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }
}

enum RoundProblem: Error, Equatable {
    case refused(String)
    case offline
    case server

    var message: String {
        switch self {
        case .refused("invalid_token"): "This link no longer works. Connect to Sonna Golf again and pick the round."
        case .refused: "That round could not be found in Sonna Golf."
        case .offline: "No connection just now. The details you already have stay as they are."
        case .server: "Sonna Golf could not be reached just now. Try again in a moment."
        }
    }
}

/// Reads a round from Sonna Golf. Two plain calls, no account and no session: the
/// token says whose round it is.
struct RoundClient {
    private static let server = URL(string: "https://tyectksiawvduipblbuz.supabase.co")!
    /// The public key the Sonna Golf web app, watch app and TV app all ship. It opens nothing by itself.
    private static let publicKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InR5ZWN0a3NpYXd2ZHVpcGJsYnV6Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcyMjgwMzYsImV4cCI6MjA5MjgwNDAzNn0.vi8hmZaLAx9JVwDhGbgk63UptgLuBAFXhdg2nF7AMT4"

    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
        try await URLSession.shared.data(for: request)
    }

    func round(for pass: RoundPass) async throws -> SonnaRound {
        // The first answer carries hole lengths and the course name. Until the server has it,
        // the one the watch app uses gives everything else. A Quick Play round has one answer.
        let quick = pass.quick == true
        for call in quick ? ["get_tracer_quick_round_state"] : ["get_tracer_round_state", "get_watch_round_state"] {
            var request = URLRequest(url: Self.server.appendingPathComponent("rest/v1/rpc/\(call)"))
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue(Self.publicKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(Self.publicKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = quick
                ? ["p_tracer_token": pass.token]
                : ["p_scoring_token": pass.token, "p_round_id": pass.round ?? NSNull()]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let data: Data, response: URLResponse
            do {
                (data, response) = try await send(request)
            } catch is URLError {
                throw RoundProblem.offline
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { continue }
            guard status == 200, let wire = try? JSONDecoder().decode(Wire.self, from: data) else { throw RoundProblem.server }
            if wire.ok == false { throw RoundProblem.refused(wire.error ?? "") }
            guard let round = wire.round else { throw RoundProblem.server }
            return round
        }
        throw RoundProblem.server
    }

    /// The answer as Sonna Golf sends it.
    private struct Wire: Decodable {
        struct Event: Decodable { var name: String? }
        struct Me: Decodable { var player_id: String }
        struct Hole: Decodable { var hole_number: Int; var par: Int?; var length_m: Int? }
        struct Player: Decodable { var id: String; var first_name: String?; var last_name: String?; var starting_hole: Int? }
        struct Score: Decodable { var player_id: String; var hole_number: Int; var gross_score: Int?; var is_no_return: Bool? }

        var ok: Bool?
        var error: String?
        var event: Event?
        var me: Me?
        var course_name: String?
        var holes: [Hole]?
        var players: [Player]?
        var scores: [Score]?

        var round: SonnaRound? {
            guard let me, let holes else { return nil }
            let player = players?.first { $0.id == me.player_id }
            let mine = (scores ?? []).filter { $0.player_id == me.player_id }
            func taken(by id: String) -> [Int: Int] {
                var strokes: [Int: Int] = [:]
                for score in scores ?? [] where score.player_id == id && score.is_no_return != true {
                    if let taken = score.gross_score, taken > 0 { strokes[score.hole_number] = taken }
                }
                return strokes
            }
            func name(_ player: Player?) -> String {
                [player?.first_name, player?.last_name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            }
            let strokes = taken(by: me.player_id)
            let mates = (players ?? []).filter { $0.id != me.player_id }.map {
                SonnaRound.Mate(id: $0.id, name: name($0), strokes: taken(by: $0.id))
            }.filter { !$0.name.isEmpty }
            return SonnaRound(
                event: event?.name ?? "",
                course: course_name ?? "",
                player: name(player),
                startingHole: player?.starting_hole ?? 1,
                holes: holes.map { SonnaRound.Hole(number: $0.hole_number, par: $0.par.flatMap { $0 > 0 ? $0 : nil }, metres: $0.length_m.flatMap { $0 > 0 ? $0 : nil }) },
                strokes: strokes,
                noReturn: mine.filter { $0.is_no_return == true }.map(\.hole_number),
                fetched: Date(),
                mates: mates)
        }
    }
}

/// The linked round, kept between launches. The token goes in the keychain, since it
/// is what lets a phone score for this player; the card and scores are only a copy.
@MainActor
@Observable
final class RoundStore {
    private(set) var pass: RoundPass?
    private(set) var round: SonnaRound?
    private(set) var busy = false
    var problem: String?

    private static let cache = "linkedRound"
    private let client: RoundClient

    init() {
        var client = RoundClient()
        #if ROUNDSTUB
        // Test builds only: answer from a file named on the command line instead of the server.
        if let path = UserDefaults.standard.string(forKey: "roundStub") {
            client.send = { request in
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
        #endif
        self.client = client
        pass = Keychain.read()
        if pass != nil, let data = UserDefaults.standard.data(forKey: Self.cache) {
            round = try? JSONDecoder().decode(SonnaRound.self, from: data)
        }
    }

    var isLinked: Bool { pass != nil }

    /// Links the round a pass points at. Nothing changes if Sonna Golf does not accept it.
    func link(_ new: RoundPass) async -> SonnaRound? {
        guard let fresh = await fetch(new) else { return nil }
        pass = new
        Keychain.write(new)
        keep(fresh)
        return fresh
    }

    /// Reads the linked round again, so a score entered in Sonna Golf shows up here.
    func refresh() async -> SonnaRound? {
        guard let pass, let fresh = await fetch(pass) else { return nil }
        keep(fresh)
        return fresh
    }

    func unlink() {
        pass = nil
        round = nil
        problem = nil
        Keychain.clear()
        UserDefaults.standard.removeObject(forKey: Self.cache)
    }

    private func fetch(_ pass: RoundPass) async -> SonnaRound? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let fresh = try await client.round(for: pass)
            problem = nil
            return fresh
        } catch let trouble as RoundProblem {
            problem = trouble.message
        } catch {
            problem = RoundProblem.server.message
        }
        return nil
    }

    private func keep(_ fresh: SonnaRound) {
        round = fresh
        if let data = try? JSONEncoder().encode(fresh) { UserDefaults.standard.set(data, forKey: Self.cache) }
    }
}

/// One item in the keychain: the pass for the linked round.
private enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.sonnagolf.tracer.round",
        kSecAttrAccount as String: "pass",
    ]

    static func read() -> RoundPass? {
        var item: CFTypeRef?
        let find = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(find as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(RoundPass.self, from: data)
    }

    static func write(_ pass: RoundPass) {
        guard let data = try? JSONEncoder().encode(pass) else { return }
        SecItemDelete(query as CFDictionary)
        let item = query.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}

/// How much of the linked round is taken into the video details.
enum RoundTake {
    /// Just linked: Sonna Golf's score and hole replace whatever was typed before.
    case linked
    /// Read again: Sonna Golf's score counts unless a hole finished here has not been entered there yet.
    case refreshed
    /// A hole chosen by hand: its par and length, and the score as it stood on its tee
    /// when the card is complete up to there.
    case card
}

extension ShotOverlay {
    /// Fills in what the linked round knows. `midHole` is true while shots are already
    /// filmed on the current hole, so the hole is not changed under them.
    /// `previous` is the round as it was known before this: on a fresh link, initials
    /// the tracer filled in from it give way to the new player's, and typed ones stay;
    /// on a refresh, it tells a hole being played live from one picked off the card.
    ///
    /// The score is always the one the player had on the tee of the hole being filmed,
    /// so a video made after the round reads as it would have on the day.
    mutating func take(_ round: SonnaRound, _ how: RoundTake, midHole: Bool, replacing previous: SonnaRound? = nil) {
        if how != .card {
            let name = round.course.isEmpty ? round.event : round.course
            if !name.isEmpty { course = name }
            if initials.isEmpty || (how == .linked && initials == previous?.initials) {
                initials = round.initials
            } else if how == .linked, let was = previous?.player, !was.isEmpty, initials == was {
                // The full name was in use: a round linked as someone else takes their full name.
                initials = round.player
            }
            let behind = how == .refreshed && (through ?? 0) > round.holesPlayed
            if !behind {
                // A hole that was already scored when it was chosen was picked off the card,
                // and stays. Only the hole being played live moves on with the round.
                let picked = how == .refreshed && hole.map { previous?.isPlayed($0) ?? false } ?? false
                // A round linked once it is over starts at its first hole.
                let next = round.nextHole ?? (how == .linked ? round.order.first?.number : nil)
                if (!midHole || hole == nil) && !picked, let next, next != hole {
                    hole = next
                    if !midHole {
                        shot = 1
                        club = ""
                        toPin = nil
                        shotLength = nil
                    }
                }
                if let hole, round.hole(hole) != nil {
                    (scoreToPar, through) = round.standing(before: hole)
                } else {
                    scoreToPar = round.scoreToPar
                    through = round.holesPlayed
                }
            }
        } else if let hole, round.hole(hole) != nil, round.isSettled(before: hole) {
            (scoreToPar, through) = round.standing(before: hole)
        }
        guard let hole, let card = round.hole(hole) else { return }
        par = card.par
        holeLength = card.metres.map { unit == "m" ? $0 : Int((Double($0) * 1.0936).rounded()) }
    }
}
