import AuthenticationServices
import SwiftUI

/// "Connect to Sonna Golf": the player signs in to Sonna Golf in a browser sheet, sees
/// their rounds there and picks one. Sonna Golf answers with the same link its scoring
/// page hands over, so nothing about the player's account is kept in this app.
enum SonnaConnect {
    enum Outcome {
        case picked(RoundPass)
        /// The player closed the sheet without picking.
        case closed
        case failed
    }

    static let scheme = "sonnatracer"

    static func pick(with session: WebAuthenticationSession) async -> Outcome {
        do {
            let back = try await session.authenticate(using: Brand.connect, callbackURLScheme: scheme)
            guard let pass = RoundPass(link: back) else { return .failed }
            return .picked(pass)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return .closed
        } catch {
            return .failed
        }
    }

    static let problem = "Sonna Golf could not be opened. Check your connection and try again."
}
