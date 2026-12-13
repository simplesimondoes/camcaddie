// Draws the share image, assets/og.jpg, in the Sonna Tracer blue palette. From site/:
//
//   swift make/og.swift assets/fonts assets/hero-poster.webp assets/og.jpg ../brand/assets/sonna-tracer-lockup-horizontal-paper@2x.png
//
// The wordmark is the generated lock-up from brand/assets (outlined paths), never live text.
import AppKit
import CoreText
let a = CommandLine.arguments
let fonts = a[1], poster = a[2], out = a[3], lockup = a[4]
for f in ["InterTight-ExtraBold", "InterTight-Bold", "InterTight-Medium"] {
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "\(fonts)/\(f).ttf") as CFURL, .process, nil)
}
func hex(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1) }
let W = 1200, H = 630
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
hex(0x142D49).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
// A soft electric blue glow behind the phone.
let glow = NSGradient(colors: [hex(0x60B9FF).withAlphaComponent(0.24), hex(0x60B9FF).withAlphaComponent(0)])!
glow.draw(fromCenter: NSPoint(x: 960, y: 300), radius: 0, toCenter: NSPoint(x: 960, y: 300), radius: 520, options: [])
// The phone, cut off at the bottom edge like a hand holding it up.
let pw: CGFloat = 330, ph: CGFloat = pw * 16 / 9, px: CGFloat = 790, py: CGFloat = CGFloat(H) - 44 - ph
let body = NSBezierPath(roundedRect: NSRect(x: px - 9, y: py - 9, width: pw + 18, height: ph + 18), xRadius: 46, yRadius: 46)
hex(0x0D2036).setFill(); body.fill(); hex(0x2C4E73).setStroke(); body.lineWidth = 2; body.stroke()
NSGraphicsContext.saveGraphicsState()
NSBezierPath(roundedRect: NSRect(x: px, y: py, width: pw, height: ph), xRadius: 38, yRadius: 38).addClip()
NSImage(contentsOfFile: poster)!.draw(in: NSRect(x: px, y: py, width: pw, height: ph))
NSGraphicsContext.restoreGraphicsState()
func text(_ s: String, _ font: String, _ size: CGFloat, _ colour: NSColor, x: CGFloat, top: CGFloat, kern: CGFloat = 0) {
    let f = NSFont(name: font, size: size)!
    let str = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: colour, .kern: kern])
    str.draw(at: NSPoint(x: x, y: top))
}
// The paper lock-up (for dark grounds). Its file carries clear space, so it sits a little left of the text edge.
let mark = NSImage(contentsOfFile: lockup)!
let markH: CGFloat = 72, markW = markH * mark.size.width / mark.size.height
mark.draw(in: NSRect(x: 58, y: CGFloat(H) - 40 - markH, width: markW, height: markH))
text("Good shots", "InterTight-ExtraBold", 84, hex(0xF0F6FF), x: 68, top: 372, kern: -3.2)
text("deserve an", "InterTight-ExtraBold", 84, hex(0xF0F6FF), x: 68, top: 284, kern: -3.2)
text("audience.", "InterTight-ExtraBold", 84, hex(0x60B9FF), x: 68, top: 196, kern: -3.2)
text("Golf shot tracer for iPhone. Free on the App Store.", "InterTight-Medium", 28, hex(0xCDDAEA), x: 72, top: 120)
try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: out))
