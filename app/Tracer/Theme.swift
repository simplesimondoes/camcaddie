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

/// The Sonna Golf look, taken from the 2026 design tokens in the web app
/// (`src/index.css`): white canvas, forest ink, hairlines instead of cards,
/// one filled pill per screen. Light and dark values match the web app's.
enum Sonna {
    /// The widest a column of text and buttons gets, on the open iPhone Duo and other wide windows.
    static let readable: CGFloat = 720
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x0E2E20)
    static let paperSoft = dynamic(light: 0xF4F6F7, dark: 0x163F2F)
    static let line = dynamic(light: 0xE3E7EA, dark: 0x2A5C44)
    static let ink = dynamic(light: 0x0E1F1A, dark: 0xFAF7EF)
    static let inkSoft = dynamic(light: 0x2C3E36, dark: 0xD6E0D0)
    static let inkMute = dynamic(light: 0x54635B, dark: 0xA5B5A1)
    static let signal = dynamic(light: 0xBBF132, dark: 0xD9FF3A)
    static let signalInk = Color(hex: 0x0A1F16)
    /// A switch that is on: ink on white, lime on the dark canvas, where ink would hide the knob.
    static let switchOn = dynamic(light: 0x0E1F1A, dark: 0x8FC31F)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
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
        font(.system(size: 32, weight: .heavy)).tracking(-0.9).foregroundStyle(Sonna.ink)
    }

    /// Small uppercase label, like `.t-mono-sm`.
    func sonnaLabel() -> some View {
        font(.system(size: 12.5, weight: .semibold)).tracking(1).textCase(.uppercase).foregroundStyle(Sonna.inkMute)
    }

    func sonnaBody() -> some View {
        font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkSoft)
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
            .font(.system(size: 15, weight: .bold))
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
                Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(Sonna.inkMute)
                Spacer()
                Text(value).font(.system(size: 15, weight: .bold)).foregroundStyle(Sonna.ink).lineLimit(1)
                if opens {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Sonna.inkMute)
                }
            }
            .padding(.vertical, 12)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}
