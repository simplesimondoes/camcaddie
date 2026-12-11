import AppKit
import CoreText
// compose.swift <fonts dir> <out.png> <dark|light> <eyebrow> <lead> <em> <sub or ""> <image> [<second image>]
let a = CommandLine.arguments
for f in ["InterTight-ExtraBold.ttf", "InterTight-Medium.ttf", "InterTight-Bold.ttf", "InstrumentSerif-Italic.woff"] {
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: a[1] + "/" + f) as CFURL, .process, nil)
}
let dark = a[3] == "dark"
let W: CGFloat = 1320, H: CGFloat = 2868
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ v: Int, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: al) }
// Sonna Golf's store colours: ink, paper, signal, forest.
let ink = 0x0A1F16, paper = 0xF4F1E8, signal = 0xC8E636, forest = 0x1F7A3A
if dark {
    ctx.setFillColor(rgb(ink)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    // radial-gradient(120% 70% at 85% 100%, #163a22 0%, ink 55%)
    let g = CGGradient(colorsSpace: space, colors: [rgb(0x163A22), rgb(ink)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.translateBy(x: W * 0.85, y: 0); ctx.scaleBy(x: 1.2 * W / (0.7 * H), y: 1)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 0.7 * H * 0.55 * 1.4, options: [.drawsAfterEndLocation])
    ctx.restoreGState()
} else {
    ctx.setFillColor(rgb(paper)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
}
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
func load(_ p: String) -> CGImage { NSImage(contentsOfFile: p)!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
func centred(_ str: NSAttributedString, top: CGFloat, width: CGFloat = W - 160) -> CGFloat {
    let box = str.boundingRect(with: CGSize(width: width, height: 2000), options: [.usesLineFragmentOrigin])
    str.draw(with: CGRect(x: (W - width) / 2, y: H - top - ceil(box.height), width: width, height: ceil(box.height)), options: [.usesLineFragmentOrigin])
    return top + ceil(box.height)
}
let size: CGFloat = 128
let centre = NSMutableParagraphStyle(); centre.alignment = .center
let fore = rgb(dark ? paper : ink), accent = rgb(dark ? signal : forest)
// Eyebrow: a dot, then the label in spaced capitals.
let eyebrow = NSMutableAttributedString(string: "\u{25CF}  ", attributes: [.font: NSFont(name: "InterTight-Bold", size: size * 0.24)!, .foregroundColor: NSColor(cgColor: accent)!, .paragraphStyle: centre, .baselineOffset: size * 0.04])
eyebrow.append(NSAttributedString(string: a[4].uppercased(), attributes: [.font: NSFont(name: "InterTight-Bold", size: size * 0.34)!, .foregroundColor: NSColor(cgColor: accent)!, .paragraphStyle: centre, .kern: size * 0.34 * 0.16]))
var y = centred(eyebrow, top: 150)
let lead = NSMutableParagraphStyle(); lead.alignment = .center; lead.maximumLineHeight = size * 1.0; lead.minimumLineHeight = size * 1.0
let head = NSMutableAttributedString(string: a[5] + "\n", attributes: [.font: NSFont(name: "InterTight-ExtraBold", size: size)!, .foregroundColor: NSColor(cgColor: fore)!, .paragraphStyle: lead, .kern: -size * 0.035])
let emStyle = NSMutableParagraphStyle(); emStyle.alignment = .center; emStyle.maximumLineHeight = size * 1.08; emStyle.minimumLineHeight = size * 1.08
head.append(NSAttributedString(string: a[6], attributes: [.font: NSFont(name: "InstrumentSerif-Italic", size: size * 1.1)!, .foregroundColor: NSColor(cgColor: accent)!, .paragraphStyle: emStyle, .kern: -size * 0.011]))
y = centred(head, top: y + size * 0.32)
if !a[7].isEmpty {
    let sub = NSAttributedString(string: a[7], attributes: [.font: NSFont(name: "InterTight-Bold", size: size * 0.36)!, .foregroundColor: NSColor(cgColor: rgb(dark ? paper : ink, 0.8))!, .paragraphStyle: centre])
    y = centred(sub, top: y + size * 0.42, width: W - 220)
}
let top = y + 70, bottom: CGFloat = 90
let room = H - top - bottom
// Apple's frame: 1470 x 3000 with a 1320 x 2868 screen at (75, 66) from the top left.
let bezel = load(NSString(string: "~/Developer/apple-design-resources/bezels/iphone-18-pro-max-black.png").expandingTildeInPath)
let BW: CGFloat = 1470, BH: CGFloat = 3000
/// A phone whose frame fills . The picture fills the screen; a video frame of another
/// shape sits in the middle on black, the way Photos plays it.
func phone(_ img: CGImage, in rect: CGRect, landscape: Bool = false) {
    ctx.saveGState()
    ctx.translateBy(x: rect.midX, y: rect.midY)
    if landscape { ctx.rotate(by: .pi / 2) }
    let k = (landscape ? rect.height : rect.width) / BW
    let fw = BW * k, fh = BH * k
    let screen = CGRect(x: -fw / 2 + 75 * k, y: -fh / 2 + (BH - 66 - 2868) * k, width: 1320 * k, height: 2868 * k)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: landscape ? 24 : 0, height: landscape ? 0 : -24), blur: 70, color: rgb(0x000000, 0.55))
    ctx.addPath(CGPath(roundedRect: CGRect(x: -fw / 2, y: -fh / 2, width: fw, height: fh).insetBy(dx: 30 * k, dy: 30 * k), cornerWidth: 230 * k, cornerHeight: 230 * k, transform: nil))
    ctx.setFillColor(rgb(0x000000)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 200 * k, cornerHeight: 200 * k, transform: nil)); ctx.clip()
    ctx.setFillColor(rgb(0x000000)); ctx.fill(screen)
    if landscape { ctx.rotate(by: -.pi / 2) }
    // The picture, upright to the viewer, fitted to the screen as the viewer sees it.
    let sw = landscape ? screen.height : screen.width, sh = landscape ? screen.width : screen.height
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let tall = abs(iw / ih - sw / sh) < 0.03
    let f = tall ? max(sw / iw, sh / ih) : min(sw / iw, sh / ih)
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: -iw * f / 2, y: -ih * f / 2, width: iw * f, height: ih * f))
    ctx.restoreGState()
    ctx.draw(bezel, in: CGRect(x: -fw / 2, y: -fh / 2, width: fw, height: fh))
    ctx.restoreGState()
}
/// An app capture (1206 x 2622) shows the time it was taken; Apple's convention is 9:41.
func statusBar(_ img: CGImage) -> CGImage {
    guard img.width == 1206, img.height == 2622,
          let c = CGContext(data: nil, width: 1206, height: 2622, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return img }
    c.draw(img, in: CGRect(x: 0, y: 0, width: 1206, height: 2622))
    // The colour just right of the clock, so a dimmed sheet behind it stays dimmed.
    let px = c.data!.assumingMemoryBound(to: UInt8.self), row = c.bytesPerRow
    let at = (97) * row + 360 * 4
    let back = CGColor(srgbRed: CGFloat(px[at]) / 255, green: CGFloat(px[at + 1]) / 255, blue: CGFloat(px[at + 2]) / 255, alpha: 1)
    c.setFillColor(back); c.fill(CGRect(x: 110, y: 2622 - 150, width: 230, height: 105))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let t = NSAttributedString(string: "9:41", attributes: [.font: NSFont.systemFont(ofSize: 51, weight: .semibold), .foregroundColor: NSColor.black])
    let b = t.size(); t.draw(at: CGPoint(x: 221 - b.width / 2, y: 2622 - 97 - b.height / 2))
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage() ?? img
}
let first = statusBar(load(a[8]))
if a.count > 9 {
    // A wide video on a phone turned on its side, and an upright one below it.
    let second = statusBar(load(a[9]))
    let lw = W - 120, lh = lw * BW / BH
    phone(first, in: CGRect(x: 60, y: H - top - lh, width: lw, height: lh), landscape: true)
    let ph = room - lh - 50, pw = ph * BW / BH
    phone(second, in: CGRect(x: (W - pw) / 2, y: bottom, width: pw, height: ph))
} else {
    var h = room, w = h * BW / BH
    if w > W - 200 { w = W - 200; h = w * BH / BW }
    phone(first, in: CGRect(x: (W - w) / 2, y: bottom + (room - h) / 2, width: w, height: h))
}
try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
