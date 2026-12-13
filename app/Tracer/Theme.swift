import SwiftUI
import UIKit

/// The app's name, written in one place.
enum Brand {
    static let name = "Sonna Tracer"
    /// Sonna Golf's page for picking a round to link. A test build can point it elsewhere.
    static let connect: URL = {
        #if CONNECTLOCAL
        if let other = UserDefaults.standard.string(forKey: "connectPage").flatMap(URL.init(string:)) { return other }
        #endif
        return URL(string: "https://app.sonnagolf.com/tracer/connect")!
    }()
}

/// Sonna Tracer's look: the Sonna family's layout (white canvas, hairlines instead of cards,
/// one filled pill per screen) in Tracer's own blue. Brand colours: deep #142D49, electric
/// #60B9FF, ice #F0F6FF, slate #6484A5. The rules and contrast figures are in
/// brand/brand-guidelines.md; the artwork comes from brand/make-brand.swift.
/// The app is light only (Tracer-Info.plist); the dark values serve the screens that are dark
/// on purpose, such as the Home hero.
enum Sonna {
    /// The widest a column of text and buttons gets, on the open iPhone Duo and other wide windows.
    static let readable: CGFloat = 720
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x142D49)
    static let paperSoft = dynamic(light: 0xF0F6FF, dark: 0x1D3D60)
    static let line = dynamic(light: 0xDCE6F2, dark: 0x2C4E73)
    static let ink = dynamic(light: 0x142D49, dark: 0xF0F6FF)
    static let inkSoft = dynamic(light: 0x2B4566, dark: 0xD3E0EE)
    static let inkMute = dynamic(light: 0x536F8E, dark: 0x9AB0C7)
    /// Electric blue: the one filled action on a screen, with `signalInk` on it.
    static let signal = Color(hex: 0x60B9FF)
    static let signalInk = Color(hex: 0x142D49)
    /// Blue as text or a thin line. Electric blue on its own is too faint on light grounds.
    static let signalText = dynamic(light: 0x1F6FB8, dark: 0x60B9FF)
    /// Borders, disabled things and large type only: too faint for body text.
    static let slate = Color(hex: 0x6484A5)
    /// The deep blue itself, for surfaces that stay dark in any appearance.
    static let deep = Color(hex: 0x142D49)
    /// A switch that is on: ink on white, electric on the dark canvas, where ink would hide the knob.
    static let switchOn = dynamic(light: 0x142D49, dark: 0x60B9FF)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension Font {
    /// Inter Tight, the Sonna typeface, from the fonts bundled in CamTraceKit (registered at
    /// launch). Fixed size, as the system-font sizes it replaces were. Regular is not bundled,
    /// so regular text is set in Medium.
    static func sonna(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let face: String = switch weight {
        case .heavy, .black: "InterTight-ExtraBold"
        case .bold: "InterTight-Bold"
        case .semibold: "InterTight-SemiBold"
        default: "InterTight-Medium"
        }
        return .custom(face, fixedSize: size)
    }
}

extension UIFont {
    static func sonna(_ size: CGFloat, _ face: String = "Bold") -> UIFont {
        UIFont(name: "InterTight-\(face)", size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
}

extension Text {
    /// Page title: heavy and tight, like `.t-display`.
    func sonnaDisplay() -> some View {
        font(.sonna(32, .heavy)).tracking(-0.9).foregroundStyle(Sonna.ink)
    }

    /// Small uppercase label, like `.t-mono-sm`.
    func sonnaLabel() -> some View {
        font(.sonna(12.5, .semibold)).tracking(1).textCase(.uppercase).foregroundStyle(Sonna.inkMute)
    }

    func sonnaBody() -> some View {
        font(.sonna(15, .medium)).foregroundStyle(Sonna.inkSoft)
    }
}

/// `Button2026`: a 52-point pill. Primary is filled ink, signal is the lime accent, soft is a tinted fill, quiet has no fill or border.
struct SonnaButtonStyle: ButtonStyle {
    enum Variant { case primary, signal, soft, quiet }
    var variant: Variant = .primary

    private var fill: Color {
        switch variant {
        case .primary: Sonna.ink
        case .signal: Sonna.signal
        case .soft: Sonna.paperSoft
        case .quiet: .clear
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sonna(15, .bold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(variant == .primary ? Sonna.paper : variant == .signal ? Sonna.signalInk : Sonna.ink)
            .background(fill, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// One hairline-divided row: a label on the left, its value on the right.
struct SonnaRow: View {
    let label: String
    let value: String
    /// True for a row that opens something when tapped.
    var opens = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.sonna(15, .medium)).foregroundStyle(Sonna.inkMute)
                Spacer()
                Text(value).font(.sonna(15, .bold)).foregroundStyle(Sonna.ink).lineLimit(1)
                if opens {
                    Image(systemName: "chevron.right").font(.sonna(12, .bold)).foregroundStyle(Sonna.inkMute)
                }
            }
            .padding(.vertical, 12)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}
