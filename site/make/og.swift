import AppKit
import CoreText
let a = CommandLine.arguments
let fonts = a[1], poster = a[2], out = a[3]
for f in ["InterTight-ExtraBold", "InterTight-Bold", "InterTight-Medium"] {
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "\(fonts)/\(f).ttf") as CFURL, .process, nil)
}
func hex(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1) }
let W = 1200, H = 630
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
hex(0x0A1F16).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
// A soft lime glow behind the phone.
let glow = NSGradient(colors: [hex(0xBBF132).withAlphaComponent(0.22), hex(0xBBF132).withAlphaComponent(0)])!
glow.draw(fromCenter: NSPoint(x: 960, y: 300), radius: 0, toCenter: NSPoint(x: 960, y: 300), radius: 520, options: [])
// The phone, cut off at the bottom edge like a hand holding it up.
let pw: CGFloat = 330, ph: CGFloat = pw * 16 / 9, px: CGFloat = 790, py: CGFloat = CGFloat(H) - 44 - ph
let body = NSBezierPath(roundedRect: NSRect(x: px - 9, y: py - 9, width: pw + 18, height: ph + 18), xRadius: 46, yRadius: 46)
hex(0x06140E).setFill(); body.fill(); hex(0x24493A).setStroke(); body.lineWidth = 2; body.stroke()
NSGraphicsContext.saveGraphicsState()
NSBezierPath(roundedRect: NSRect(x: px, y: py, width: pw, height: ph), xRadius: 38, yRadius: 38).addClip()
NSImage(contentsOfFile: poster)!.draw(in: NSRect(x: px, y: py, width: pw, height: ph))
NSGraphicsContext.restoreGraphicsState()
func text(_ s: String, _ font: String, _ size: CGFloat, _ colour: NSColor, x: CGFloat, top: CGFloat, kern: CGFloat = 0) {
    let f = NSFont(name: font, size: size)!
    let str = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: colour, .kern: kern])
    str.draw(at: NSPoint(x: x, y: top))
}
text("SONNA TRACER", "InterTight-ExtraBold", 26, hex(0xBBF132), x: 72, top: 452, kern: 2.6)
text("Trace the shot.", "InterTight-ExtraBold", 96, hex(0xFAF7EF), x: 68, top: 312, kern: -3.6)
text("Post the hole.", "InterTight-ExtraBold", 96, hex(0xBBF132), x: 68, top: 214, kern: -3.6)
text("A shot tracer for your golf videos. Coming to iPhone.", "InterTight-Medium", 30, hex(0xD6E0D0), x: 72, top: 140)
try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: out))
