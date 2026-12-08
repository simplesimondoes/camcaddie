import CoreGraphics
import CoreText
import Foundation

/// What is written over a shared clip: the hole bar at the top, the shot card
/// lower left, and the app's name. Every part is optional; whatever is left
/// empty is simply not drawn.
public struct ShotOverlay: Codable, Sendable, Equatable {
    public var course = ""
    public var hole: Int?
    public var par: Int?
    /// Length of the hole, in `unit`.
    public var holeLength: Int?
    /// "yd" or "m", used for the hole length and the distance to the pin.
    public var unit = "yd"
    public var initials = ""
    /// Score against par so far: 2 is "+2", 0 is "E", -1 is "−1".
    public var scoreToPar: Int?
    public var through: Int?
    public var shot: Int?
    public var club = ""
    public var toPin: Int?
    public var watermark = ""

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        course = try c.decodeIfPresent(String.self, forKey: .course) ?? ""
        hole = try c.decodeIfPresent(Int.self, forKey: .hole)
        par = try c.decodeIfPresent(Int.self, forKey: .par)
        holeLength = try c.decodeIfPresent(Int.self, forKey: .holeLength)
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "yd"
        initials = try c.decodeIfPresent(String.self, forKey: .initials) ?? ""
        scoreToPar = try c.decodeIfPresent(Int.self, forKey: .scoreToPar)
        through = try c.decodeIfPresent(Int.self, forKey: .through)
        shot = try c.decodeIfPresent(Int.self, forKey: .shot)
        club = try c.decodeIfPresent(String.self, forKey: .club) ?? ""
        toPin = try c.decodeIfPresent(Int.self, forKey: .toPin)
        watermark = try c.decodeIfPresent(String.self, forKey: .watermark) ?? ""
    }

    var hasBar: Bool { hole != nil || !course.isEmpty || par != nil || holeLength != nil }
    var hasScore: Bool { !initials.isEmpty || scoreToPar != nil }
    var hasCard: Bool { shot != nil || !club.isEmpty || toPin != nil }
    public var isEmpty: Bool { !hasBar && !hasScore && !hasCard && watermark.isEmpty }

    var scoreText: String? {
        guard let s = scoreToPar else { return nil }
        return s == 0 ? "E" : s > 0 ? "+\(s)" : "\u{2212}\(-s)"
    }
}

/// The tracer's strokes, widest first: width in 1080ths of the clip's short side, then colour.
/// A faint dark edge keeps the lime line readable against a bright sky.
public let tracerStrokes: [(width: Double, red: Double, green: Double, blue: Double, alpha: Double)] = [
    (18.0, 0.733, 0.945, 0.196, 0.16),
    (9.0, 0.733, 0.945, 0.196, 0.40),
    (5.2, 0.04, 0.12, 0.09, 0.22),
    (3.6, 0.80, 0.98, 0.24, 1.0),
]

private let lime = (r: 0.733, g: 0.945, b: 0.196)
private let forest = (r: 0.055, g: 0.180, b: 0.125)
private let ink = (r: 0.039, g: 0.122, b: 0.086)

/// Inter Tight, the Sonna typeface, in the four weights the overlay uses. Loaded
/// straight from the package, so nothing has to be installed or registered.
private let brandFaces: [String: CGFont] = {
    var faces: [String: CGFont] = [:]
    for name in ["Medium", "SemiBold", "Bold", "ExtraBold"] {
        guard let url = Bundle.module.url(forResource: "InterTight-\(name)", withExtension: "ttf", subdirectory: "Fonts"),
              let data = CGDataProvider(url: url as CFURL), let face = CGFont(data) else { continue }
        faces[name] = face
    }
    return faces
}()

private func font(_ size: CGFloat, weight: CGFloat) -> CTFont {
    let name = weight >= 0.5 ? "ExtraBold" : weight >= 0.35 ? "Bold" : weight >= 0.27 ? "SemiBold" : "Medium"
    if let face = brandFaces[name] { return CTFontCreateWithGraphicsFont(face, size, nil, nil) }
    // The system face, should the typeface be missing from the build.
    let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    let traits: [CFString: Any] = [kCTFontWeightTrait: weight]
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
    return CTFontCreateWithFontDescriptor(descriptor, size, nil)
}

/// One line of text, measured so it can be placed by its left edge and vertical centre.
private struct Line {
    let line: CTLine
    let width: CGFloat
    let capHeight: CGFloat

    init(_ text: String, size: CGFloat, weight: CGFloat, colour: (r: Double, g: Double, b: Double), tracking: CGFloat = 0, fit: CGFloat? = nil) {
        func make(_ size: CGFloat) -> (CTLine, CGFloat, CGFloat) {
            let f = font(size, weight: weight)
            let attributes: [CFString: Any] = [
                kCTFontAttributeName: f,
                kCTForegroundColorAttributeName: CGColor(srgbRed: colour.r, green: colour.g, blue: colour.b, alpha: 1),
                kCTKernAttributeName: tracking * size,
            ]
            let l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)!)
            return (l, CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)), CTFontGetCapHeight(f))
        }
        var (l, w, cap) = make(size)
        // A long course name is set smaller before it is cut short.
        if let fit, w > fit {
            let small = max(size * 0.62, size * fit / w)
            (l, w, cap) = make(small)
            if w > fit {
                let token = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, "\u{2026}" as CFString, [
                    kCTFontAttributeName: font(small, weight: weight),
                    kCTForegroundColorAttributeName: CGColor(srgbRed: colour.r, green: colour.g, blue: colour.b, alpha: 1),
                ] as CFDictionary)!)
                if let cut = CTLineCreateTruncatedLine(l, Double(fit), .end, token) {
                    l = cut; w = CGFloat(CTLineGetTypographicBounds(cut, nil, nil, nil))
                }
            }
        }
        line = l; width = w; capHeight = cap
    }
}

/// Draws into a context whose origin is bottom left, taking positions measured from the top.
private struct Painter {
    let ctx: CGContext
    let height: CGFloat

    func box(_ r: CGRect, _ c: (r: Double, g: Double, b: Double), alpha: Double = 1, radius: CGFloat = 0, corners: (tl: Bool, tr: Bool, br: Bool, bl: Bool) = (true, true, true, true)) {
        let rect = CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
        ctx.setFillColor(red: c.r, green: c.g, blue: c.b, alpha: alpha)
        guard radius > 0 else { ctx.fill(rect); return }
        // In this context "top" is maxY.
        let p = CGMutablePath()
        let rad = min(radius, rect.width / 2, rect.height / 2)
        p.move(to: CGPoint(x: rect.minX + (corners.bl ? rad : 0), y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - (corners.br ? rad : 0), y: rect.minY))
        if corners.br { p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + rad), radius: rad) }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - (corners.tr ? rad : 0)))
        if corners.tr { p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - rad, y: rect.maxY), radius: rad) }
        p.addLine(to: CGPoint(x: rect.minX + (corners.tl ? rad : 0), y: rect.maxY))
        if corners.tl { p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - rad), radius: rad) }
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + (corners.bl ? rad : 0)))
        if corners.bl { p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + rad, y: rect.minY), radius: rad) }
        p.closeSubpath()
        ctx.addPath(p); ctx.fillPath()
    }

    /// `x` is the left edge, or the centre when `centred`; `midY` is the middle of the capitals, from the top.
    func text(_ l: Line, x: CGFloat, midY: CGFloat, centred: Bool = false) {
        ctx.textPosition = CGPoint(x: centred ? x - l.width / 2 : x, y: height - midY - l.capHeight / 2)
        CTLineDraw(l.line, ctx)
    }
}

private struct OverlayLayout {
    var top: CGRect?      // hole bar and the "through" chip
    var bottom: CGRect?   // shot card and the app's name
}

/// Draws the overlay for a clip `width` by `height` pixels and reports which parts of the frame it covers.
private func paint(_ o: ShotOverlay, into ctx: CGContext, width W: CGFloat, height H: CGFloat) -> OverlayLayout {
    let u = min(W, H) / 1080
    let p = Painter(ctx: ctx, height: H)
    let white = (r: 1.0, g: 1.0, b: 1.0)
    var layout = OverlayLayout()

    if o.hasBar || o.hasScore {
        let left = 95 * u, barTop = (0.092 * H).rounded(), barH = 126 * u
        let barW = min(W - 2 * left, 890 * u)
        let radius = 11 * u
        var x = left
        let scoreW = o.hasScore ? 172 * u : 0
        let holeW = o.hole != nil ? 134 * u : 0
        if let hole = o.hole {
            p.box(CGRect(x: x, y: barTop, width: holeW, height: barH), lime, radius: radius, corners: (true, false, false, true))
            p.text(Line(String(hole), size: 92 * u, weight: 0.56, colour: ink, tracking: -0.02, fit: holeW - 24 * u),
                   x: x + holeW / 2, midY: barTop + barH / 2, centred: true)
            x += holeW
        }
        let midW = barW - holeW - scoreW
        p.box(CGRect(x: x, y: barTop, width: midW, height: barH), white, radius: radius,
              corners: (o.hole == nil, !o.hasScore, !o.hasScore, o.hole == nil))
        let inset = 30 * u
        var details: [String] = []
        if let par = o.par { details.append("PAR \(par)") }
        if let length = o.holeLength { details.append("\(length) \(o.unit.uppercased())") }
        let second = details.joined(separator: "  \u{2022}  ")
        let name = o.course.uppercased()
        let rows = [name, second].filter { !$0.isEmpty }
        for (i, row) in rows.enumerated() {
            let mid = rows.count == 1 ? barTop + barH / 2 : barTop + (i == 0 ? 40 : 86) * u
            p.text(Line(row, size: 37 * u, weight: 0.4, colour: ink, tracking: 0.02, fit: midW - 2 * inset), x: x + inset, midY: mid)
        }
        x += midW
        if o.hasScore {
            p.box(CGRect(x: x, y: barTop, width: scoreW, height: barH), forest, radius: radius, corners: (false, true, true, false))
            let who = o.initials.uppercased()
            if let score = o.scoreText, !who.isEmpty {
                p.text(Line(who, size: 33 * u, weight: 0.4, colour: white, tracking: 0.03, fit: scoreW - 24 * u), x: x + scoreW / 2, midY: barTop + 29 * u, centred: true)
                p.text(Line(score, size: 68 * u, weight: 0.56, colour: white, fit: scoreW - 24 * u), x: x + scoreW / 2, midY: barTop + 82 * u, centred: true)
            } else {
                p.text(Line(o.scoreText ?? who, size: 60 * u, weight: 0.56, colour: white, fit: scoreW - 24 * u), x: x + scoreW / 2, midY: barTop + barH / 2, centred: true)
            }
        }
        var bottom = barTop + barH
        if let through = o.through {
            let label = Line("THROUGH \(through)", size: 27 * u, weight: 0.4, colour: white, tracking: 0.03)
            let chipW = label.width + 48 * u, chipH = 42 * u, chipTop = bottom + 12 * u
            p.box(CGRect(x: left + barW - chipW, y: chipTop, width: chipW, height: chipH), forest, radius: 8 * u)
            p.text(label, x: left + barW - chipW / 2, midY: chipTop + chipH / 2, centred: true)
            bottom = chipTop + chipH
        }
        layout.top = CGRect(x: left, y: barTop, width: barW, height: bottom - barTop)
    }

    let cardLeft = 74 * u
    let cardBottom = H - (0.148 * H).rounded()
    let nameMid = cardBottom + 62 * u
    if o.hasCard {
        var rows: [(Line, CGFloat)] = []   // line and the room it takes
        if let shot = o.shot { rows.append((Line("SHOT \(shot)", size: 31 * u, weight: 0.3, colour: white, tracking: 0.03), 48 * u)) }
        if !o.club.isEmpty { rows.append((Line(o.club, size: 60 * u, weight: 0.56, colour: white, tracking: -0.01, fit: W - 2 * cardLeft - 81 * u), 64 * u)) }
        if let pin = o.toPin { rows.append((Line("\(pin) \(o.unit) to pin", size: 40 * u, weight: 0.23, colour: white), 52 * u)) }
        let stripe = 13 * u, padLeft = 28 * u, padRight = 44 * u, padY = 11 * u
        let cardW = max(300 * u, stripe + padLeft + (rows.map { $0.0.width }.max() ?? 0) + padRight)
        let cardH = rows.reduce(0) { $0 + $1.1 } + 2 * padY
        let cardTop = cardBottom - cardH
        p.box(CGRect(x: cardLeft, y: cardTop, width: cardW, height: cardH), forest, alpha: 0.94, radius: 9 * u)
        p.box(CGRect(x: cardLeft, y: cardTop, width: stripe, height: cardH), lime, radius: 9 * u, corners: (true, false, false, true))
        var y = cardTop + padY
        for (line, room) in rows {
            p.text(line, x: cardLeft + stripe + padLeft, midY: y + room / 2)
            y += room
        }
        layout.bottom = CGRect(x: cardLeft, y: cardTop, width: cardW, height: cardH)
    }
    if !o.watermark.isEmpty {
        let mark = Line(o.watermark.uppercased(), size: 31 * u, weight: 0.4, colour: white, tracking: 0.03)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.5 * u), blur: 7 * u, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45))
        p.text(mark, x: cardLeft, midY: nameMid)
        ctx.restoreGState()
        let pad = 16 * u
        let area = CGRect(x: cardLeft - pad, y: nameMid - 30 * u, width: mark.width + 2 * pad, height: 60 * u)
        layout.bottom = layout.bottom.map { $0.union(area) } ?? area
    }
    return layout
}

/// Dims the frame and draws the result of the hole in the middle of it.
/// `ctx` is a plain context over the frame, origin bottom left.
func paintEndCard(_ card: FilmEndCard, into ctx: CGContext, width W: CGFloat, height H: CGFloat) {
    let u = min(W, H) / 1080
    let p = Painter(ctx: ctx, height: H)
    let white = (r: 1.0, g: 1.0, b: 1.0)
    ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.38)
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

    let cardW = min(W - 190 * u, 780 * u), left = (W - cardW) / 2
    let band: CGFloat = card.heading.isEmpty ? 0 : 76 * u
    var rows: [(Line, CGFloat)] = []
    if !card.title.isEmpty { rows.append((Line(card.title, size: 112 * u, weight: 0.56, colour: white, tracking: -0.02, fit: cardW - 90 * u), 150 * u)) }
    if !card.detail.isEmpty { rows.append((Line(card.detail, size: 42 * u, weight: 0.23, colour: white, fit: cardW - 90 * u), 62 * u)) }
    if !card.total.isEmpty { rows.append((Line(card.total.uppercased(), size: 44 * u, weight: 0.4, colour: lime, tracking: 0.03, fit: cardW - 90 * u), 78 * u)) }
    let padY = 26 * u
    let cardH = band + rows.reduce(0) { $0 + $1.1 } + 2 * padY
    let top = ((H - cardH) * 0.44).rounded()
    p.box(CGRect(x: left, y: top, width: cardW, height: cardH), forest, alpha: 0.96, radius: 16 * u)
    if band > 0 {
        p.box(CGRect(x: left, y: top, width: cardW, height: band), lime, radius: 16 * u, corners: (true, true, false, false))
        p.text(Line(card.heading.uppercased(), size: 34 * u, weight: 0.4, colour: ink, tracking: 0.04, fit: cardW - 60 * u), x: W / 2, midY: top + band / 2, centred: true)
    }
    var y = top + band + padY
    for (line, room) in rows {
        p.text(line, x: W / 2, midY: y + room / 2, centred: true)
        y += room
    }
    if !card.watermark.isEmpty {
        p.text(Line(card.watermark.uppercased(), size: 31 * u, weight: 0.4, colour: white, tracking: 0.03), x: W / 2, midY: top + cardH + 64 * u, centred: true)
    }
}

private func overlayContext(width: Int, height: Int) -> CGContext? {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
}

/// The overlay alone, on a clear background, for a clip of this size. Drawing it at a
/// smaller size with the same proportions gives the same picture, only smaller.
public func overlayImage(_ overlay: ShotOverlay, width: Int, height: Int) -> CGImage? {
    guard !overlay.isEmpty, width > 0, height > 0, let ctx = overlayContext(width: width, height: height) else { return nil }
    _ = paint(overlay, into: ctx, width: CGFloat(width), height: CGFloat(height))
    return ctx.makeImage()
}

/// The overlay cut into the parts of the frame it covers, so the renderer blends
/// two small pictures into each frame rather than a whole clear one.
/// Rectangles are measured from the bottom left, as a plain CGContext draws.
func overlayPieces(_ overlay: ShotOverlay, width: Int, height: Int) -> [(image: CGImage, rect: CGRect)] {
    guard !overlay.isEmpty, let ctx = overlayContext(width: width, height: height) else { return [] }
    let layout = paint(overlay, into: ctx, width: CGFloat(width), height: CGFloat(height))
    guard let full = ctx.makeImage() else { return [] }
    let frame = CGRect(x: 0, y: 0, width: width, height: height)
    return [layout.top, layout.bottom].compactMap { area in
        guard let area else { return nil }
        let cut = area.insetBy(dx: -24, dy: -24).integral.intersection(frame)
        guard !cut.isEmpty, let piece = full.cropping(to: cut) else { return nil }
        return (piece, CGRect(x: cut.minX, y: CGFloat(height) - cut.maxY, width: cut.width, height: cut.height))
    }
}
