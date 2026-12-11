import Foundation
import Observation
import RevenueCat

/// What the player has paid for: Tracer Pro, a subscription, or a Round Pass, one payment
/// that opens up a single round. Purchases go through Apple, by way of RevenueCat; nobody
/// signs in, so they belong to the Apple ID.
///
/// Free: shots and hole videos, with the Sonna Tracer mark, and a round video to watch here.
/// Pro, or the round's pass: saving the round video, the looks, and the mark turned off.
@MainActor
@Observable
final class Access {
    /// The RevenueCat app keys. They are public by design: they can only read what the
    /// player bought and start Apple's purchase sheet. The Test Store key is for the
    /// simulator and debug builds only; RevenueCat refuses it in a release build.
    private static let testStoreKey = "test_rzlZUFaSUKmlodXLKyZrMFAhCbd"
    private static let appStoreKey = "appl_OYIykgSABToDoAeBKAoLNdsNGGc"
    static let entitlement = "pro"
    static let roundPass = "round_pass"
    private static let passesKey = "roundPasses"

    private(set) var isPro = false
    /// The rounds opened with a Round Pass, by `ReelStore.roundID`. Kept on the phone: a
    /// pass is spent on the round it was bought for.
    private(set) var passes: Set<String>
    /// The round being filmed now, so a pass bought for it counts.
    var round = ""
    private(set) var offering: Offering?
    /// Whether the yearly plan's free week is still open to this Apple ID.
    private(set) var trialOpen = true
    private(set) var ready = false

    var unlocked: Bool { isPro || passes.contains(round) }
    var hasPass: Bool { !isPro && passes.contains(round) }

    init() {
        passes = Set(UserDefaults.standard.stringArray(forKey: Self.passesKey) ?? [])
        #if DEBUG
        let key = Self.testStoreKey
        #else
        let key = Self.appStoreKey
        #endif
        guard !key.isEmpty else { return }
        Purchases.logLevel = .warn
        Purchases.configure(withAPIKey: key)
        ready = true
        Task { await watch() }
        Task { await load() }
    }

    private func watch() async {
        for await info in Purchases.shared.customerInfoStream { take(info) }
    }

    private func take(_ info: CustomerInfo) {
        isPro = info.entitlements[Self.entitlement]?.isActive == true
    }

    /// The plans on sale, with Apple's prices in the player's own currency.
    func load() async {
        guard ready else { return }
        offering = try? await Purchases.shared.offerings().current
        if let yearly = offering?.annual?.storeProduct {
            let status = await Purchases.shared.checkTrialOrIntroDiscountEligibility(product: yearly)
            trialOpen = status != .ineligible
        }
        if let info = try? await Purchases.shared.customerInfo() { take(info) }
    }

    enum Outcome { case bought, cancelled, failed(String) }

    func buy(_ package: Package) async -> Outcome {
        guard ready else { return .failed("Purchases are not available yet.") }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return .cancelled }
            take(result.customerInfo)
            if package.identifier == Self.roundPass, !round.isEmpty {
                passes.insert(round)
                UserDefaults.standard.set(Array(passes), forKey: Self.passesKey)
            }
            return .bought
        } catch let error as ErrorCode where error == .purchaseCancelledError {
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Brings back Tracer Pro on a new phone, or after the app was deleted. A Round Pass
    /// is not restored: it was spent on its round.
    func restore() async -> Bool {
        guard ready, let info = try? await Purchases.shared.restorePurchases() else { return false }
        take(info)
        return isPro
    }
}
