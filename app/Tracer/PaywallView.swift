import RevenueCat
import SwiftUI

/// Tracer Pro and the Round Pass, in Sonna Golf's look: what each opens up, Apple's
/// prices in the player's currency, and the terms Apple asks to be shown.
struct PaywallView: View {
    enum Reason {
        /// Saving or sharing a round video.
        case roundVideo
        /// A colour look, or turning off the logo.
        case look
        /// Opened from the Pro button, to buy or to check.
        case browse
    }

    let reason: Reason
    @Environment(Access.self) private var access
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: String?
    @State private var buying = false
    @State private var problem: String?
    @State private var restored: Bool?

    private static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacy = URL(string: "https://sonnatracer.com/privacy")!

    private var yearly: Package? { access.offering?.annual }
    private var monthly: Package? { access.offering?.monthly }
    private var pass: Package? { access.offering?.package(identifier: Access.roundPass) }
    private var selected: Package? {
        [yearly, monthly, pass].compactMap { $0 }.first { $0.identifier == (chosen ?? yearly?.identifier) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Tracer Pro").sonnaLabel()
                Spacer()
                Button("Close") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Sonna.ink)
                    .frame(height: 44)
            }
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(headline).sonnaDisplay()
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                    Text("Tracing your shots and sharing hole videos stays free, with the Sonna Tracer logo.")
                        .sonnaBody()
                        .padding(.top, 10)

                    VStack(alignment: .leading, spacing: 12) {
                        perk("film.stack", "Save and share whole-round videos, closing on the standings and the scorecard")
                        perk("photo", "Your own photo, or a shot from the round, behind the scorecard")
                        perk("camera.filters", "Vivid, Golden hour and Black and white looks")
                        perk("seal", "Turn off the Sonna Tracer logo")
                    }
                    .padding(.top, 22)

                    if access.isPro {
                        Text("Tracer Pro is on. Thank you.")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Sonna.ink)
                            .padding(.top, 28)
                    } else if access.offering == nil {
                        HStack(spacing: 10) {
                            if access.ready { ProgressView().tint(Sonna.ink) }
                            Text(access.ready ? "Getting prices from the App Store" : "Purchases are not available in this build yet.")
                                .sonnaBody()
                        }
                        .padding(.top, 28)
                        .task { await access.load() }
                    } else {
                        VStack(spacing: 10) {
                            if let yearly { plan(yearly, best: true) }
                            if let monthly { plan(monthly) }
                        }
                        .padding(.top, 26)
                        if let pass, !access.hasPass {
                            Text("Just this round").sonnaLabel().padding(.top, 22)
                            plan(pass).padding(.top, 10)
                        }
                    }
                    terms.padding(.top, 18)
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            if let problem {
                Text(problem)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            if !access.isPro, let selected {
                Button { buy(selected) } label: {
                    if buying { ProgressView().tint(Sonna.signalInk) } else { Text(action(selected)) }
                }
                .buttonStyle(SonnaButtonStyle(variant: .signal))
                .disabled(buying)
                .padding(.top, 10)
            }
            HStack(spacing: 18) {
                Button("Restore purchases") { restore() }
                Link("Terms", destination: Self.terms)
                Link("Privacy", destination: Self.privacy)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Sonna.inkMute)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(Sonna.paper.ignoresSafeArea())
        .tint(Sonna.ink)
        .interactiveDismissDisabled(buying)
        .alert(restored == true ? "Tracer Pro is back" : "Nothing to restore",
               isPresented: Binding(get: { restored != nil }, set: { if !$0 { restored = nil } })) {
            Button("OK") { if restored == true { dismiss() }; restored = nil }
        } message: {
            Text(restored == true
                 ? "Your subscription is on this phone now."
                 : "No Tracer Pro subscription was found for this Apple ID. A Round Pass stays with the round it was bought for.")
        }
    }

    private var headline: String {
        switch reason {
        case .roundVideo: "Keep this round video"
        case .look: "Make it your own"
        case .browse: "Tracer Pro"
        }
    }

    private func perk(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Sonna.signalInk)
                .frame(width: 30, height: 30)
                .background(Sonna.signal, in: Circle())
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Sonna.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
        }
    }

    /// One plan to choose: its price large, and what that price means underneath.
    private func plan(_ package: Package, best: Bool = false) -> some View {
        let on = package.identifier == selected?.identifier
        let product = package.storeProduct
        return Button { chosen = package.identifier } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title(package))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sonna.ink)
                    if best, let saving = saving {
                        Text("Save \(saving)%")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Sonna.signalInk)
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(Sonna.signal, in: Capsule())
                    }
                    Spacer(minLength: 8)
                    Text(price(package))
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(Sonna.ink)
                        .monospacedDigit()
                }
                Text(detail(package))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Sonna.inkMute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Sonna.paperSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(on ? Sonna.ink : .clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityLabel("\(title(package)), \(price(package)). \(detail(package))")
        .id(product.productIdentifier)
    }

    private func title(_ package: Package) -> String {
        switch package.packageType {
        case .annual: "Yearly"
        case .monthly: "Monthly"
        default: "Round Pass"
        }
    }

    private func price(_ package: Package) -> String {
        let text = package.storeProduct.localizedPriceString
        switch package.packageType {
        case .annual: return "\(text)/year"
        case .monthly: return "\(text)/month"
        default: return text
        }
    }

    private func detail(_ package: Package) -> String {
        let product = package.storeProduct
        switch package.packageType {
        case .annual:
            let monthly = product.localizedPricePerMonth.map { "Equivalent to \($0)/month." } ?? ""
            if let free = trial(product) { return "\(free) free, then \(product.localizedPriceString) a year. \(monthly)" }
            return monthly
        case .monthly:
            return "Cancel any time in Settings."
        default:
            return "Unlock this round: one payment, no subscription. Save it as often as you like, after any change."
        }
    }

    /// "7 days", when the yearly plan starts with a free trial this Apple ID can still have.
    private func trial(_ product: StoreProduct) -> String? {
        guard access.trialOpen, let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial else { return nil }
        let period = intro.subscriptionPeriod
        switch period.unit {
        case .day: return period.value == 1 ? "1 day" : "\(period.value) days"
        case .week: return "\(period.value * 7) days"
        case .month: return period.value == 1 ? "1 month" : "\(period.value) months"
        case .year: return period.value == 1 ? "1 year" : "\(period.value) years"
        @unknown default: return nil
        }
    }

    /// How much less the yearly plan costs than twelve months, rounded down.
    private var saving: Int? {
        guard let year = yearly?.storeProduct.price, let month = monthly?.storeProduct.price, month > 0 else { return nil }
        let ratio = NSDecimalNumber(decimal: year / (month * 12)).doubleValue
        let percent = Int((1 - ratio) * 100)
        return percent > 0 ? percent : nil
    }

    private func action(_ package: Package) -> String {
        switch package.packageType {
        case .annual: trial(package.storeProduct).map { "Start \($0) free" } ?? "Subscribe yearly"
        case .monthly: "Subscribe monthly"
        default: "Unlock this round for \(package.storeProduct.localizedPriceString)"
        }
    }

    /// What Apple asks a subscription screen to say, in plain words.
    private var terms: some View {
        Text("Subscriptions renew automatically and are charged to your Apple ID. A free trial turns into the yearly plan at its price unless you cancel at least 24 hours before it ends. Manage or cancel any time in Settings, under your Apple ID, then Subscriptions.")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Sonna.inkMute)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func buy(_ package: Package) {
        problem = nil
        buying = true
        Task {
            switch await access.buy(package) {
            case .bought: dismiss()
            case .cancelled: break
            case .failed(let message): problem = message
            }
            buying = false
        }
    }

    private func restore() {
        problem = nil
        Task { restored = await access.restore() }
    }
}
