import AuthenticationServices
import SwiftUI

/// "Connect to Sonna Golf": the player signs in to Sonna Golf once, in a browser sheet,
/// and Sonna Golf hands back a read-only key that lists their own rounds. Nothing else
/// about the account is kept in this app, and the key can be ended from either side.
/// A Sonna Golf page that does not yet hand out keys answers with a single round instead.
enum SonnaConnect {
    enum Outcome {
        case connected(String)
        case picked(RoundPass)
        /// The player closed the sheet without picking.
        case closed
        case failed
    }

    static let scheme = "sonnatracer"

    static func pick(with session: WebAuthenticationSession) async -> Outcome {
        do {
            var page = URLComponents(url: Brand.connect, resolvingAgainstBaseURL: false)!
            page.queryItems = (page.queryItems ?? []) + [URLQueryItem(name: "keep", value: "1")]
            let back = try await session.authenticate(using: page.url!, callbackURLScheme: scheme)
            if let key = key(in: back) { return .connected(key) }
            guard let pass = RoundPass(link: back) else { return .failed }
            return .picked(pass)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return .closed
        } catch {
            return .failed
        }
    }

    /// The key in `sonnatracer://connect?key=…`: 64 hex characters, nothing else.
    static func key(in link: URL) -> String? {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "connect",
              let key = parts.queryItems?.first(where: { $0.name == "key" })?.value,
              key.count == 64, key.allSatisfy({ $0.isHexDigit }) else { return nil }
        return key.lowercased()
    }

    static let problem = "Sonna Golf could not be opened. Check your connection and try again."
}

extension RoundStore {
    /// Connects to Sonna Golf, or picks a round there, and puts the round being played
    /// on the video: the one live now, at the next hole to play. Another can be picked after.
    func connectAndSuggest(with web: WebAuthenticationSession, details: ShotDetails, midHole: Bool) async {
        problem = nil
        let before = round
        switch await SonnaConnect.pick(with: web) {
        case .connected(let key):
            await connect(key: key)
            await useSuggested(details: details, midHole: midHole, replacing: before)
        case .picked(let pass):
            if let linked = await link(pass) { details.take(linked, .linked, midHole: midHole, replacing: before) }
        case .closed: break
        case .failed: problem = SonnaConnect.problem
        }
    }

    /// Links the round Sonna Golf says is being played, unless one is linked already.
    func useSuggested(details: ShotDetails, midHole: Bool, replacing before: SonnaRound?) async {
        guard round == nil, let mine = suggested, mine.live == true, let linked = await link(mine) else { return }
        details.take(linked, .linked, midHole: midHole, replacing: before)
        if !midHole, let next = linked.nextHole { details.pick(hole: next, from: linked) }
    }
}
