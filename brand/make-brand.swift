// Generates the Sonna Tracer brand artwork from code, so no exported picture is ever
// edited by hand. Change this file and run it again.
//
//   swift brand/make-brand.swift           # every production asset (mark B, chosen 13 Dec 2026)
//   swift brand/make-brand.swift concepts  # the review sheet of the two proposed marks, for the record
//
// The mark is the Sonna family's rings: three concentric rings and a signal, the
// geometry of Sonna Golf's public/brand/appicon/appicon.svg (rings at r 42, 32 and a
// disc of r 20 in a 100 unit box; the signal at 76, 24). Each product owns its signal:
// Golf a red dot, Fitness an orange progress arc, Travel a lime plane. Tracer's is a
// ball flight in electric blue.
//
// SONNA is Sonna Golf's own outlined path data, copied verbatim from
// public/brand/wordmarks/wordmark-ink.svg. TRACER is outlined here from Inter Tight
// ExtraBold at the same size and tracking (0.04 em), from the font already bundled in
// tracer/Sources/CamTraceKit/Fonts. No text is ever set live in the artwork.

import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: Palette (keep in step with app/Tracer/Theme.swift and site tokens)

struct RGB { let r, g, b: CGFloat; var a: CGFloat = 1
    init(_ hex: UInt32, _ a: CGFloat = 1) { r = CGFloat((hex >> 16) & 255) / 255; g = CGFloat((hex >> 8) & 255) / 255; b = CGFloat(hex & 255) / 255; self.a = a }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    func alpha(_ x: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a * x) }
}
enum P {
    static let deep = RGB(0x142D49)      // primary deep blue
    static let deepLight = RGB(0x1D3D60) // the icon ground's lighter corner
    static let deepDark = RGB(0x0D2036)  // the icon ground's darker corner
    static let electric = RGB(0x60B9FF)  // accent
    static let electricDeep = RGB(0x1F6FB8) // accent as text or line on light grounds (4.8:1 on ice)
    static let ice = RGB(0xF0F6FF)       // light ground, text on deep
    static let slate = RGB(0x6484A5)     // supporting
}

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let root = here.deletingLastPathComponent()
let out = here.appendingPathComponent("out")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// MARK: SVG path data (M L Q C Z, absolute) to CGPath

func parsePath(_ d: String) -> CGPath {
    var tokens: [String] = []
    var cur = ""
    for ch in d {
        if ch.isLetter {
            if !cur.isEmpty { tokens.append(cur); cur = "" }
            tokens.append(String(ch))
        } else if ch == "-" {
            if !cur.isEmpty && !cur.hasSuffix("e") { tokens.append(cur); cur = "" }
            cur.append(ch)
        } else if ch == " " || ch == "," {
            if !cur.isEmpty { tokens.append(cur); cur = "" }
        } else if ch == "." && cur.contains(".") {
            tokens.append(cur); cur = "."
        } else { cur.append(ch) }
    }
    if !cur.isEmpty { tokens.append(cur) }
    let path = CGMutablePath()
    var i = 0, cmd = "M"
    func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i])!) }
    while i < tokens.count {
        if let c = tokens[i].first, c.isLetter { cmd = String(c); i += 1; if cmd == "Z" || cmd == "z" { path.closeSubpath(); continue } }
        switch cmd {
        case "M": path.move(to: CGPoint(x: num(), y: num())); cmd = "L"
        case "L": path.addLine(to: CGPoint(x: num(), y: num()))
        case "Q": let c = CGPoint(x: num(), y: num()); path.addQuadCurve(to: CGPoint(x: num(), y: num()), control: c)
        case "C": let a = CGPoint(x: num(), y: num()), b = CGPoint(x: num(), y: num()); path.addCurve(to: CGPoint(x: num(), y: num()), control1: a, control2: b)
        default: fatalError("path command \(cmd)")
        }
    }
    return path
}

// MARK: Wordmark

/// SONNA from Sonna Golf's wordmark, in its own units (font size 100, baseline at y 0, y down).
let sonnaPath: CGPath = {
    // Copied verbatim from Sonna Golf's public/brand/wordmarks/wordmark-ink.svg.
    let svg = try! String(contentsOf: here.appendingPathComponent("source/sonna-wordmark.svg"), encoding: .utf8)
    let d = svg.components(separatedBy: " d=\"")[1].components(separatedBy: "\"")[0]
    return parsePath(d)
}()

let fontURL = root.appendingPathComponent("tracer/Sources/CamTraceKit/Fonts/InterTight-ExtraBold.ttf")
let extraBold: CTFont = {
    let desc = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as! [CTFontDescriptor]
    return CTFontCreateWithFontDescriptor(desc[0], 100, nil)
}()

/// Text outlined from Inter Tight ExtraBold at size 100 with 0.04 em tracking, baseline at y 0, y down.
func outline(_ text: String) -> (path: CGPath, width: CGFloat) {
    let chars = Array(text.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: chars.count)
    CTFontGetGlyphsForCharacters(extraBold, chars, &glyphs, chars.count)
    var advances = [CGSize](repeating: .zero, count: glyphs.count)
    CTFontGetAdvancesForGlyphs(extraBold, .horizontal, glyphs, &advances, glyphs.count)
    let path = CGMutablePath()
    var x: CGFloat = 0
    for (g, adv) in zip(glyphs, advances) {
        if let gp = CTFontCreatePathForGlyph(extraBold, g, nil) {
            var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0)
            path.addPath(gp, transform: t); _ = withUnsafeMutablePointer(to: &t) { $0 }
        }
        x += adv.width + 4
    }
    return (path, x - 4)
}

// MARK: The marks

enum Concept: String, CaseIterable { case a, b }

/// The ball flight for each concept, in the 100 unit mark box, from launch to landing.
func flight(_ c: Concept) -> [CGPoint] {
    var pts: [CGPoint] = []
    switch c {
    case .a:
        // The flight over the dial: launched low on the left, a steep climb, the apex late,
        // a short fall onto the family's signal spot. Today's Tracer icon, on the rings.
        let p0 = CGPoint(x: 12, y: 90), p1 = CGPoint(x: 30, y: 18), p2 = CGPoint(x: 64, y: -8), p3 = CGPoint(x: 78, y: 24)
        for i in 0...160 {
            let t = CGFloat(i) / 160, u = 1 - t
            pts.append(CGPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                               y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y))
        }
    case .b:
        // The outer ring, traced: half the ring from low on the left, over the top, to the
        // signal spot at top right, thin at the strike and full width at the ball.
        for i in 0...120 {
            let a = (150 + 165 * CGFloat(i) / 120) * .pi / 180
            pts.append(CGPoint(x: 50 + 42 * cos(a), y: 50 + 42 * sin(a)))
        }
    }
    return pts
}

/// A stroke that grows from `w0` to `w1` along the points, as a filled outline with round ends.
func tapered(_ pts: [CGPoint], _ w0: CGFloat, _ w1: CGFloat) -> CGPath {
    var left: [CGPoint] = [], right: [CGPoint] = []
    for (i, p) in pts.enumerated() {
        let a = pts[max(0, i - 1)], b = pts[min(pts.count - 1, i + 1)]
        let dx = b.x - a.x, dy = b.y - a.y, len = max(0.0001, (dx*dx + dy*dy).squareRoot())
        let t = CGFloat(i) / CGFloat(pts.count - 1)
        let w = (w0 + (w1 - w0) * t * t * (3 - 2 * t)) / 2
        left.append(CGPoint(x: p.x - dy / len * w, y: p.y + dx / len * w))
        right.append(CGPoint(x: p.x + dy / len * w, y: p.y - dx / len * w))
    }
    let path = CGMutablePath()
    path.addLines(between: left + right.reversed()); path.closeSubpath()
    path.addEllipse(in: CGRect(x: pts[0].x - w0 / 2, y: pts[0].y - w0 / 2, width: w0, height: w0))
    return path
}

/// Draws the mark in a 100 unit box at `rect`, in a y-down context.
/// `rings`: the ring and disc colour. `glow`: the soft tracer glow, for dark grounds only.
func drawMark(_ c: Concept, in ctx: CGContext, rect: CGRect, rings: RGB, flightColour: RGB, ground: RGB, glow: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY); ctx.scaleBy(x: rect.width / 100, y: rect.height / 100)
    ctx.setLineWidth(5)
    for (r, o) in [(42.0, 0.25), (32.0, 0.55)] as [(CGFloat, CGFloat)] {
        ctx.setStrokeColor(rings.alpha(o)); ctx.strokeEllipse(in: CGRect(x: 50 - r, y: 50 - r, width: 2 * r, height: 2 * r))
    }
    ctx.setFillColor(rings.cg); ctx.fillEllipse(in: CGRect(x: 30, y: 30, width: 40, height: 40))
    let pts = flight(c)
    let end = pts.last!
    let (w0, w1): (CGFloat, CGFloat) = c == .a ? (3.0, 6.6) : (1.6, 6.4)
    if glow {
        ctx.addPath(tapered(pts, w0 * 2.6, w1 * 2.2)); ctx.setFillColor(flightColour.alpha(0.18)); ctx.fillPath()
        ctx.setFillColor(flightColour.alpha(0.22)); ctx.fillEllipse(in: CGRect(x: end.x - 11, y: end.y - 11, width: 22, height: 22))
    }
    if c == .a {
        // A keyline in the ground colour, so the flight reads clear of the rings it crosses.
        ctx.addPath(tapered(pts, w0 + 4, w1 + 4)); ctx.setFillColor(ground.cg); ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: end.x - 9, y: end.y - 9, width: 18, height: 18))
    }
    ctx.addPath(tapered(pts, w0, w1)); ctx.setFillColor(flightColour.cg); ctx.fillPath()
    ctx.fillEllipse(in: CGRect(x: end.x - 7, y: end.y - 7, width: 14, height: 14))
    ctx.restoreGState()
}

/// The app icon, full bleed (the platform rounds the corners), in a y-down context.
func drawIcon(_ c: Concept, in ctx: CGContext, rect: CGRect, rounded: Bool) {
    ctx.saveGState()
    if rounded {
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.width * 0.225, cornerHeight: rect.width * 0.225, transform: nil)); ctx.clip()
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let grad = CGGradient(colorsSpace: space, colors: [P.deepLight.cg, P.deep.cg, P.deepDark.cg] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(grad, startCenter: CGPoint(x: rect.minX + rect.width * 0.78, y: rect.minY + rect.height * 0.2), startRadius: 0,
                           endCenter: CGPoint(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5), endRadius: rect.width * 0.85,
                           options: [.drawsAfterEndLocation])
    let inset = rect.width * 0.17
    drawMark(c, in: ctx, rect: rect.insetBy(dx: inset, dy: inset), rings: P.ice, flightColour: P.electric, ground: P.deep, glow: true)
    ctx.restoreGState()
}

/// The horizontal lock-up: mark, SONNA, TRACER, set to a cap height of `cap` points, left at `origin`
/// (the top of the mark). Returns its width.
@discardableResult
func drawLockup(_ c: Concept, in ctx: CGContext, origin: CGPoint, cap: CGFloat, onDark: Bool, ground: RGB = P.ice) -> CGFloat {
    let k = cap / 72.7 // Inter Tight's cap height at size 100
    let markSize = cap * 1.75
    let rings = onDark ? P.ice : P.deep
    drawMark(c, in: ctx, rect: CGRect(x: origin.x, y: origin.y, width: markSize, height: markSize), rings: rings,
             flightColour: onDark ? P.electric : P.electricDeep, ground: onDark ? P.deep : ground, glow: false)
    let baseline = origin.y + markSize / 2 + cap / 2
    let x0 = origin.x + markSize + cap * 0.55
    let tracer = outline("TRACER")
    let sonnaWidth = sonnaPath.boundingBoxOfPath.maxX
    let gap = 100 * 0.28
    ctx.saveGState(); ctx.translateBy(x: x0, y: baseline); ctx.scaleBy(x: k, y: k)
    ctx.addPath(sonnaPath); ctx.setFillColor(rings.cg); ctx.fillPath()
    ctx.translateBy(x: sonnaWidth + gap, y: 0)
    ctx.addPath(tracer.path); ctx.setFillColor((onDark ? P.electric : P.electricDeep).cg); ctx.fillPath()
    ctx.restoreGState()
    return markSize + cap * 0.55 + (sonnaWidth + gap + tracer.width) * k
}

// MARK: Output

func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1) // y down, like SVG
    ctx.setShouldAntialias(true); ctx.interpolationQuality = .high
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String) {
    let url = out.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)
    print("wrote", url.path.replacingOccurrences(of: root.path + "/", with: ""))
}

/// A label set live, for the review sheet only (never in brand artwork).
func label(_ s: String, in ctx: CGContext, at p: CGPoint, size: CGFloat, colour: RGB, weight: String = "Bold") {
    let url = root.appendingPathComponent("tracer/Sources/CamTraceKit/Fonts/InterTight-\(weight).ttf")
    let desc = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as! [CTFontDescriptor])[0]
    let font = CTFontCreateWithFontDescriptor(desc, size, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: colour.cg]))
    ctx.saveGState(); ctx.textMatrix = .identity; ctx.translateBy(x: p.x, y: p.y); ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero; CTLineDraw(line, ctx); ctx.restoreGState()
}

func conceptSheet() {
    let W = 2400, rowH = 900, H = 160 + rowH * 2
    let image = canvas(W, H) { ctx in
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        label("Sonna Tracer: two proposed marks", in: ctx, at: CGPoint(x: 80, y: 100), size: 52, colour: P.deep, weight: "ExtraBold")
        let names: [Concept: (String, String)] = [
            .a: ("A  The flight over the dial", "Today's Tracer flight, launched low on the left and landing on the family's signal spot, over the rings."),
            .b: ("B  The traced ring", "The outer ring becomes the flight: thin at the strike, full width at the ball. Closest to Fitness's arc."),
        ]
        for (row, c) in Concept.allCases.enumerated() {
            let top = CGFloat(160 + row * rowH)
            ctx.setFillColor(P.ice.cg); ctx.fill(CGRect(x: 0, y: top, width: CGFloat(W), height: CGFloat(rowH) - 16))
            label(names[c]!.0, in: ctx, at: CGPoint(x: 80, y: top + 90), size: 44, colour: P.deep, weight: "ExtraBold")
            label(names[c]!.1, in: ctx, at: CGPoint(x: 80, y: top + 140), size: 26, colour: RGB(0x536F8E), weight: "Medium")
            // The icon large, then at home-screen, Spotlight and Settings sizes.
            drawIcon(c, in: ctx, rect: CGRect(x: 80, y: top + 190, width: 600, height: 600), rounded: true)
            var x: CGFloat = 740
            for s in [180, 120, 87, 58, 40] as [CGFloat] {
                drawIcon(c, in: ctx, rect: CGRect(x: x, y: top + 190 + (180 - s), width: s, height: s), rounded: true)
                x += s + 40
            }
            label("180  120  87  58  40 px", in: ctx, at: CGPoint(x: 740, y: top + 410), size: 22, colour: RGB(0x536F8E), weight: "Medium")
            // Favicon size, shown at 4x so the pixels can be judged.
            let fav = canvas(32, 32) { f in drawIcon(c, in: f, rect: CGRect(x: 0, y: 0, width: 32, height: 32), rounded: false) }
            ctx.saveGState(); ctx.interpolationQuality = .none
            ctx.translateBy(x: 1420, y: top + 190 + 128); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(fav, in: CGRect(x: 0, y: 0, width: 128, height: 128)); ctx.restoreGState()
            label("favicon 32 px at 4x", in: ctx, at: CGPoint(x: 1420, y: top + 350), size: 22, colour: RGB(0x536F8E), weight: "Medium")
            // Lock-ups on light and dark.
            drawLockup(c, in: ctx, origin: CGPoint(x: 740, y: top + 470), cap: 54, onDark: false)
            ctx.setFillColor(P.deep.cg)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 720, y: top + 630, width: 1080, height: 180), cornerWidth: 24, cornerHeight: 24, transform: nil)); ctx.fillPath()
            drawLockup(c, in: ctx, origin: CGPoint(x: 760, y: top + 673), cap: 54, onDark: true)
            // The mark alone on a photo-like dark ground and on white, small.
            drawMark(c, in: ctx, rect: CGRect(x: 1900, y: top + 190, width: 220, height: 220), rings: P.deep, flightColour: P.electricDeep, ground: P.ice, glow: false)
            ctx.setFillColor(P.deep.cg); ctx.fill(CGRect(x: 1880, y: top + 450, width: 260, height: 260))
            drawMark(c, in: ctx, rect: CGRect(x: 1900, y: top + 470, width: 220, height: 220), rings: P.ice, flightColour: P.electric, ground: P.deep, glow: true)
            label("mark, light and dark", in: ctx, at: CGPoint(x: 1880, y: top + 750), size: 22, colour: RGB(0x536F8E), weight: "Medium")
        }
    }
    save(image, "concepts.png")
    for c in Concept.allCases {
        save(canvas(1024, 1024) { drawIcon(c, in: $0, rect: CGRect(x: 0, y: 0, width: 1024, height: 1024), rounded: false) }, "concept-\(c.rawValue)-icon-1024.png")
    }
}

// MARK: Production assets (mark B)

/// One drawable thing, in the coordinate space of its group.
enum Shape {
    case ring(r: CGFloat, width: CGFloat, colour: RGB, opacity: CGFloat)
    case disc(x: CGFloat, y: CGFloat, r: CGFloat, colour: RGB, opacity: CGFloat)
    case fill(CGPath, colour: RGB, opacity: CGFloat)
}
struct Group { var transform: CGAffineTransform; var shapes: [Shape] }
struct Scene { var width: CGFloat; var height: CGFloat; var background: RGB? = nil; var groups: [Group] }

let chosen = Concept.b

/// The mark's shapes in its 100 unit box. `onDark` picks the colours; `glow` adds the soft tracer glow.
func markShapes(onDark: Bool, glow: Bool = false) -> [Shape] {
    let rings = onDark ? P.ice : P.deep, flightC = onDark ? P.electric : P.electricDeep
    let pts = flight(chosen), end = pts.last!
    var s: [Shape] = [
        .ring(r: 42, width: 5, colour: rings, opacity: 0.25),
        .ring(r: 32, width: 5, colour: rings, opacity: 0.55),
        .disc(x: 50, y: 50, r: 20, colour: rings, opacity: 1),
    ]
    if glow {
        s.append(.fill(tapered(pts, 1.6 * 2.6, 6.4 * 2.2), colour: flightC, opacity: 0.18))
        s.append(.disc(x: end.x, y: end.y, r: 11, colour: flightC, opacity: 0.22))
    }
    s.append(.fill(tapered(pts, 1.6, 6.4), colour: flightC, opacity: 1))
    s.append(.disc(x: end.x, y: end.y, r: 7, colour: flightC, opacity: 1))
    return s
}

/// SONNA and TRACER, in font units (size 100, baseline 0). Sonna Golf sets the second word
/// 387.8 units after the first starts, in both of its lock-ups.
let secondWordAt: CGFloat = 387.8
func wordShapes(onDark: Bool) -> (shapes: [Shape], width: CGFloat) {
    let t = outline("TRACER")
    let moved = CGMutablePath(); moved.addPath(t.path, transform: CGAffineTransform(translationX: secondWordAt, y: 0))
    return ([.fill(sonnaPath, colour: onDark ? P.ice : P.deep, opacity: 1),
             .fill(moved, colour: onDark ? P.electric : P.electricDeep, opacity: 1)], secondWordAt + t.width)
}

/// Sonna Golf's horizontal lock-up geometry: 240 px mark at 40, 40; words at scale 1.3492 from x 330.1, baseline 209.08.
func horizontalLockup(onDark: Bool) -> Scene {
    let words = wordShapes(onDark: onDark), k: CGFloat = 1.3492169722928657
    return Scene(width: (330.1 + words.width * k + 40).rounded(.up), height: 320, groups: [
        Group(transform: CGAffineTransform(a: 2.4, b: 0, c: 0, d: 2.4, tx: 40, ty: 40), shapes: markShapes(onDark: onDark)),
        Group(transform: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: 330.10156605541425, ty: 209.077767367153), shapes: words.shapes),
    ])
}

/// Sonna Golf's stacked lock-up geometry: 300 px mark centred at the top; words at scale 1.4456, baseline 512.58.
func stackedLockup(onDark: Bool) -> Scene {
    let words = wordShapes(onDark: onDark), k: CGFloat = 1.4455896131709276
    let textW = words.width * k, w = (textW + 2 * 37.22).rounded(.up)
    return Scene(width: w, height: 554, groups: [
        Group(transform: CGAffineTransform(a: 3, b: 0, c: 0, d: 3, tx: (w - 300) / 2, ty: 40), shapes: markShapes(onDark: onDark)),
        Group(transform: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: (w - textW) / 2, ty: 512.5833221790925), shapes: words.shapes),
    ])
}

func markScene(onDark: Bool) -> Scene {
    Scene(width: 100, height: 100, groups: [Group(transform: .identity, shapes: markShapes(onDark: onDark))])
}

func svgPath(_ path: CGPath) -> String {
    var d = ""
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".00", with: "") }
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: d += "M\(f(p[0].x)) \(f(p[0].y))"
        case .addLineToPoint: d += "L\(f(p[0].x)) \(f(p[0].y))"
        case .addQuadCurveToPoint: d += "Q\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y))"
        case .addCurveToPoint: d += "C\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) \(f(p[2].x)) \(f(p[2].y))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func hex(_ c: RGB) -> String { String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())) }

func svg(_ scene: Scene) -> String {
    var o = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(Int(scene.width)) \(Int(scene.height))\" width=\"\(Int(scene.width))\" height=\"\(Int(scene.height))\">\n"
    if let bg = scene.background { o += "  <rect width=\"\(Int(scene.width))\" height=\"\(Int(scene.height))\" fill=\"\(hex(bg))\"/>\n" }
    for g in scene.groups {
        let t = g.transform
        o += "  <g transform=\"matrix(\(t.a) \(t.b) \(t.c) \(t.d) \(t.tx) \(t.ty))\">\n"
        for s in g.shapes {
            switch s {
            case let .ring(r, w, c, a): o += "    <circle cx=\"50\" cy=\"50\" r=\"\(Int(r))\" fill=\"none\" stroke=\"\(hex(c))\" stroke-width=\"\(Int(w))\" opacity=\"\(a)\"/>\n"
            case let .disc(x, y, r, c, a): o += "    <circle cx=\"\(String(format: "%.2f", x))\" cy=\"\(String(format: "%.2f", y))\" r=\"\(Int(r))\" fill=\"\(hex(c))\"\(a < 1 ? " opacity=\"\(a)\"" : "")/>\n"
            case let .fill(p, c, a): o += "    <path fill=\"\(hex(c))\"\(a < 1 ? " opacity=\"\(a)\"" : "") d=\"\(svgPath(p))\"/>\n"
            }
        }
        o += "  </g>\n"
    }
    return o + "</svg>\n"
}

func render(_ scene: Scene, scale: CGFloat) -> CGImage {
    canvas(Int((scene.width * scale).rounded()), Int((scene.height * scale).rounded())) { ctx in
        ctx.scaleBy(x: scale, y: scale)
        if let bg = scene.background { ctx.setFillColor(bg.cg); ctx.fill(CGRect(x: 0, y: 0, width: scene.width, height: scene.height)) }
        for g in scene.groups {
            ctx.saveGState(); ctx.concatenate(g.transform)
            for s in g.shapes {
                switch s {
                case let .ring(r, w, c, a):
                    ctx.setLineWidth(w); ctx.setStrokeColor(c.alpha(a)); ctx.strokeEllipse(in: CGRect(x: 50 - r, y: 50 - r, width: 2 * r, height: 2 * r))
                case let .disc(x, y, r, c, a):
                    ctx.setFillColor(c.alpha(a)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                case let .fill(p, c, a):
                    ctx.addPath(p); ctx.setFillColor(c.alpha(a)); ctx.fillPath()
                }
            }
            ctx.restoreGState()
        }
    }
}

/// The app icon as SVG: the deep-blue radial ground and the mark with its glow, full bleed.
func iconSVG() -> String {
    let inset = 1024 * 0.17, k = (1024 - 2 * inset) / 100
    let mark = svg(Scene(width: 1024, height: 1024, groups: [Group(transform: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: inset, ty: inset), shapes: markShapes(onDark: true, glow: true))]))
    let body = mark.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
    return """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
      <defs><radialGradient id="g" gradientUnits="userSpaceOnUse" cx="512" cy="512" r="870" fx="799" fy="205">
        <stop offset="0" stop-color="\(hex(P.deepLight))"/><stop offset="0.55" stop-color="\(hex(P.deep))"/><stop offset="1" stop-color="\(hex(P.deepDark))"/>
      </radialGradient></defs>
      <rect width="1024" height="1024" fill="url(#g)"/>
    \(body)
    """
}

/// A picture with no alpha channel, as App Store Connect requires of the 1024 icon.
func opaque(_ image: CGImage) -> CGImage {
    let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return ctx.makeImage()!
}

func write(_ text: String, _ rel: String) {
    let url = root.appendingPathComponent(rel)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8); print("wrote", rel)
}
func writePNG(_ image: CGImage, _ rel: String) {
    let url = root.appendingPathComponent(rel)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest); print("wrote", rel)
}
func pngData(_ image: CGImage) -> Data {
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest); return data as Data
}
func icon(_ px: Int) -> CGImage { canvas(px, px) { drawIcon(chosen, in: $0, rect: CGRect(x: 0, y: 0, width: px, height: px), rounded: false) } }

/// A Windows icon file holding PNG pictures.
func ico(_ images: [CGImage]) -> Data {
    var d = Data([0, 0, 1, 0, UInt8(images.count), 0])
    let pngs = images.map(pngData)
    var offset = 6 + 16 * images.count
    for (img, png) in zip(images, pngs) {
        d.append(contentsOf: [UInt8(img.width % 256), UInt8(img.height % 256), 0, 0, 1, 0, 32, 0])
        withUnsafeBytes(of: UInt32(png.count).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(offset).littleEndian) { d.append(contentsOf: $0) }
        offset += png.count
    }
    pngs.forEach { d.append($0) }
    return d
}

func finalAssets() {
    let a = "brand/assets/"
    for (name, dark) in [("ink", false), ("paper", true)] {
        write(svg(markScene(onDark: dark)), a + "sonna-tracer-mark-\(name).svg")
        writePNG(render(markScene(onDark: dark), scale: 5.12), a + "sonna-tracer-mark-\(name)-512.png")
        write(svg(horizontalLockup(onDark: dark)), a + "sonna-tracer-lockup-horizontal-\(name).svg")
        writePNG(render(horizontalLockup(onDark: dark), scale: 2), a + "sonna-tracer-lockup-horizontal-\(name)@2x.png")
        write(svg(stackedLockup(onDark: dark)), a + "sonna-tracer-lockup-stacked-\(name).svg")
        writePNG(render(stackedLockup(onDark: dark), scale: 2), a + "sonna-tracer-lockup-stacked-\(name)@2x.png")
    }
    write(iconSVG(), a + "sonna-tracer-icon.svg")
    let big = opaque(icon(1024))
    writePNG(big, a + "sonna-tracer-icon-1024.png")
    // Social profile pictures: the icon full bleed on dark; on light, the deep mark on ice.
    for px in [400, 1080] {
        writePNG(opaque(icon(px)), a + "social/sonna-tracer-profile-dark-\(px).png")
        var light = markScene(onDark: false)
        light = Scene(width: 100, height: 100, background: P.ice,
                      groups: [Group(transform: CGAffineTransform(a: 0.66, b: 0, c: 0, d: 0.66, tx: 17, ty: 17), shapes: light.groups[0].shapes)])
        writePNG(opaque(render(light, scale: CGFloat(px) / 100)), a + "social/sonna-tracer-profile-light-\(px).png")
    }

    // The app: icon, launch mark and launch colour.
    writePNG(big, "app/Tracer/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
    let launch = "app/Tracer/Assets.xcassets/LaunchMark.imageset/"
    for s in [1, 2, 3] { writePNG(render(markScene(onDark: true), scale: CGFloat(s) * 1.1), launch + "LaunchMark@\(s)x.png") }
    write("""
    {"images":[{"filename":"LaunchMark@1x.png","idiom":"universal","scale":"1x"},{"filename":"LaunchMark@2x.png","idiom":"universal","scale":"2x"},{"filename":"LaunchMark@3x.png","idiom":"universal","scale":"3x"}],"info":{"author":"make-brand","version":1}}
    """, launch + "Contents.json")
    let deep = String(format: "%.3f", P.deep.r) + "\",\"green\":\"" + String(format: "%.3f", P.deep.g) + "\",\"blue\":\"" + String(format: "%.3f", P.deep.b)
    write("""
    {"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"\(deep)","alpha":"1.000"}}}],"info":{"author":"make-brand","version":1}}
    """, "app/Tracer/Assets.xcassets/LaunchBackground.colorset/Contents.json")
    let accent = String(format: "%.3f", P.electricDeep.r) + "\",\"green\":\"" + String(format: "%.3f", P.electricDeep.g) + "\",\"blue\":\"" + String(format: "%.3f", P.electricDeep.b)
    write("""
    {"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"\(accent)","alpha":"1.000"}}}],"info":{"author":"make-brand","version":1}}
    """, "app/Tracer/Assets.xcassets/AccentColor.colorset/Contents.json")

    // The site: favicons, touch icon, header icon, and the lock-ups for the page header and footer.
    let s = "site/assets/"
    write(iconSVG(), s + "favicon.svg")
    try! ico([icon(16), icon(32), icon(48)]).write(to: root.appendingPathComponent(s + "favicon.ico")); print("wrote", s + "favicon.ico")
    writePNG(opaque(icon(32)), s + "favicon-32.png")
    writePNG(opaque(icon(64)), s + "icon-64.png")
    writePNG(opaque(icon(180)), s + "icon-180.png")
    writePNG(opaque(icon(512)), s + "icon-512.png")
    for name in ["ink", "paper"] {
        try? FileManager.default.createDirectory(at: root.appendingPathComponent(s + "brand"), withIntermediateDirectories: true)
        for kind in ["horizontal", "stacked"] {
            let file = "sonna-tracer-lockup-\(kind)-\(name).svg"
            try? FileManager.default.removeItem(at: root.appendingPathComponent(s + "brand/" + file))
            try! FileManager.default.copyItem(at: root.appendingPathComponent(a + file), to: root.appendingPathComponent(s + "brand/" + file))
            print("wrote", s + "brand/" + file)
        }
        let mark = "sonna-tracer-mark-\(name).svg"
        try? FileManager.default.removeItem(at: root.appendingPathComponent(s + "brand/" + mark))
        try! FileManager.default.copyItem(at: root.appendingPathComponent(a + mark), to: root.appendingPathComponent(s + "brand/" + mark))
    }
}

// Check SONNA against our own outline of it, so a different font would show up here.
let ours = outline("SONNA").width, theirs = sonnaPath.boundingBoxOfPath.maxX
if abs(ours - theirs) > 2 { print("warning: SONNA from the font is \(ours) wide, the master is \(theirs)") }

switch CommandLine.arguments.dropFirst().first ?? "final" {
case "concepts": conceptSheet()
case "final": finalAssets()
default: print("usage: swift brand/make-brand.swift [final|concepts]")
}
