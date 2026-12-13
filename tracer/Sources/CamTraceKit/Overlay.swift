import CoreGraphics
import CoreText
import Foundation
import ImageIO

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
    /// How far the shot went, in `unit`.
    public var shotLength: Int?
    public var watermark = ""
    /// Whether the shot length counts up from nothing while the line flies, as on television.
    /// Missing means it does.
    public var countUp: Bool?
    /// The colour look of the video: a `VideoLook` name. Missing means natural.
    public var look: String?
    /// The length written on the card for the frame being drawn, while it is counting up.
    var lengthShown: Int?
    /// Everyone in the group, in a fixed order, for a video with more than one player.
    /// Empty for a player on their own. `initials` and `scoreToPar` above stay those of
    /// whoever is hitting this shot.
    public var players: [OverlayPlayer] = []
    /// Which of `players` is hitting this shot.
    public var playing: UUID?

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
        shotLength = try c.decodeIfPresent(Int.self, forKey: .shotLength)
        watermark = try c.decodeIfPresent(String.self, forKey: .watermark) ?? ""
        countUp = try c.decodeIfPresent(Bool.self, forKey: .countUp)
        look = try c.decodeIfPresent(String.self, forKey: .look)
        players = try c.decodeIfPresent([OverlayPlayer].self, forKey: .players) ?? []
        playing = try c.decodeIfPresent(UUID.self, forKey: .playing)
    }

    var hasBar: Bool { hole != nil || !course.isEmpty || par != nil || holeLength != nil }
    var hasScore: Bool { !initials.isEmpty || scoreToPar != nil }
    var hasPlayers: Bool { players.count > 1 }
    var hasCard: Bool { shot != nil || !club.isEmpty || toPin != nil || shotLength != nil }
    public var isEmpty: Bool { !hasBar && !hasScore && !hasCard && !hasPlayers && watermark.isEmpty }

    var scoreText: String? { scoreToPar.map(scoreLabel) }
}

/// "+2", "E" or "−1".
func scoreLabel(_ s: Int) -> String {
    s == 0 ? "E" : s > 0 ? "+\(s)" : "\u{2212}\(-s)"
}

/// A name cut down for a tight spot: initials stay as typed, a longer name gives the
/// first letters of its words, "Tess Tracer" becoming "TT".
public func shortName(_ name: String) -> String {
    let whole = name.trimmingCharacters(in: .whitespaces).uppercased()
    guard whole.count > 3 else { return whole }
    let words = whole.split(separator: " ")
    return words.count > 1 ? String(words.prefix(3).compactMap(\.first)) : String(whole.prefix(3))
}

/// One of the players in a group video: who they are, how they stand, and the colour of their line.
public struct OverlayPlayer: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var initials: String
    public var scoreToPar: Int?
    /// Which of `tracerColours` this player's line is drawn in.
    public var colour: Int

    public init(id: UUID = UUID(), initials: String, scoreToPar: Int? = nil, colour: Int = 0) {
        self.id = id; self.initials = initials; self.scoreToPar = scoreToPar; self.colour = colour
    }
}

/// The colours a line can take, so the players in one video can be told apart:
/// Sonna lime first, then pink, sky blue and amber. Each has a slightly deeper glow.
public let tracerColours: [(red: Double, green: Double, blue: Double)] = [
    (0.80, 0.98, 0.24), (1.00, 0.36, 0.62), (0.33, 0.83, 1.00), (1.00, 0.68, 0.16),
]
private let tracerGlows: [(red: Double, green: Double, blue: Double)] = [
    (0.733, 0.945, 0.196), (0.96, 0.22, 0.52), (0.16, 0.72, 0.98), (0.98, 0.56, 0.06),
]

/// The tracer's strokes for a line colour, widest first: width in 1080ths of the clip's
/// short side, then colour. A faint dark edge keeps the line readable against a bright sky.
public func tracerStrokes(colour: Int = 0) -> [(width: Double, red: Double, green: Double, blue: Double, alpha: Double)] {
    let n = min(max(colour, 0), tracerColours.count - 1)
    let core = tracerColours[n], glow = tracerGlows[n]
    return [
        (18.0, glow.red, glow.green, glow.blue, 0.16),
        (9.0, glow.red, glow.green, glow.blue, 0.40),
        (5.2, 0.04, 0.12, 0.09, 0.22),
        (3.6, core.red, core.green, core.blue, 1.0),
    ]
}

// Sonna Tracer's brand blues (brand/brand-guidelines.md). The names are the overlay's roles:
// `lime` is the accent, `forest` the card ground, `ink` the darkest ground, `paper` the light text.
// The trace line colours above are separate and unchanged.
private let lime = (r: 0.376, g: 0.725, b: 1.0)        // electric #60B9FF
private let forest = (r: 0.078, g: 0.176, b: 0.286)    // deep #142D49
private let ink = (r: 0.051, g: 0.125, b: 0.212)       // #0D2036
private let paper = (r: 0.941, g: 0.965, b: 1.0)       // ice #F0F6FF
private let raised = (r: 0.114, g: 0.239, b: 0.376)    // #1D3D60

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

    /// A filled circle, centre measured from the top left. `ring` puts a thin edge of that colour around it.
    func dot(x: CGFloat, y: CGFloat, radius: CGFloat, _ c: (red: Double, green: Double, blue: Double), ring: (r: Double, g: Double, b: Double)? = nil, ringWidth: CGFloat = 0) {
        if let ring {
            let r = radius + ringWidth
            ctx.setFillColor(red: ring.r, green: ring.g, blue: ring.b, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: x - r, y: height - y - r, width: 2 * r, height: 2 * r))
        }
        ctx.setFillColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: x - radius, y: height - y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// `x` is the left edge, or the centre when `centred`; `midY` is the middle of the capitals, from the top.
    func text(_ l: Line, x: CGFloat, midY: CGFloat, centred: Bool = false) {
        ctx.textPosition = CGPoint(x: centred ? x - l.width / 2 : x, y: height - midY - l.capHeight / 2)
        CTLineDraw(l.line, ctx)
    }

    /// The Sonna Tracer logo: the app icon, then SONNA in ice and TRACER in electric blue, the tile
    /// `tile` high with its middle at `midY` from the top. Returns its width.
    @discardableResult
    func logo(x: CGFloat, midY: CGFloat, tile: CGFloat, centred: Bool = false) -> CGFloat {
        let cap = tile * 0.42
        let probe = Line("SONNA", size: 100, weight: 0.6, colour: paper)
        let size = 100 * cap / probe.capHeight
        let sonna = Line("SONNA", size: size, weight: 0.6, colour: paper, tracking: 0.04)
        let tracer = Line("TRACER", size: size, weight: 0.6, colour: lime, tracking: 0.04)
        // TRACER starts where Sonna Golf's lock-ups start their second word: 3.878 type sizes after SONNA.
        let gap = tile * 0.24, space = size * 3.878 - sonna.width
        let w = tile + gap + sonna.width + space + tracer.width
        let left = centred ? x - w / 2 : x
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -tile * 0.03), blur: tile * 0.14, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        TracerMark.draw(in: ctx, x: left, top: height - (midY - tile / 2), size: tile)
        text(sonna, x: left + tile + gap, midY: midY)
        text(tracer, x: left + tile + gap + sonna.width + space, midY: midY)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        return w
    }
}

private struct OverlayLayout {
    var top: CGRect?      // hole bar and the "through" chip
    var bottom: CGRect?   // shot card and the app's name
}

/// Draws the overlay for a clip `width` by `height` pixels and reports which parts of the frame it covers.
/// An upright clip keeps clear of the buttons a phone feed puts over it; a wide one sits closer to its edges.
private func paint(_ o: ShotOverlay, into ctx: CGContext, width W: CGFloat, height H: CGFloat) -> OverlayLayout {
    let u = min(W, H) / 1080
    let wide = W >= H
    let p = Painter(ctx: ctx, height: H)
    let white = (r: 1.0, g: 1.0, b: 1.0)
    var layout = OverlayLayout()

    if o.hasBar || o.hasScore || o.hasPlayers {
        let left = (wide ? 64 : 95) * u, barTop = ((wide ? 0.055 : 0.092) * H).rounded(), barH = 126 * u
        let barW = min(W - 2 * left, 890 * u)
        var bottom = barTop
        if o.hasBar || o.hasScore {
            let radius = 11 * u
            var x = left
            // The score box grows for a full name, up to a point; past that the name is set smaller.
            let whoW = o.initials.isEmpty ? 0 : Line(o.initials.uppercased(), size: 33 * u, weight: 0.4, colour: white, tracking: 0.03).width
            let scoreW = o.hasScore ? max(172 * u, min(whoW + 52 * u, 350 * u)) : 0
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
            bottom = barTop + barH
        }

        // Under the bar: everyone in the group, whoever is hitting picked out, and how far round they are.
        let chipH = 42 * u
        var rowTop = bottom > barTop ? bottom + 12 * u : barTop
        let through = o.through.map { Line("THROUGH \($0)", size: 27 * u, weight: 0.4, colour: white, tracking: 0.03) }
        let throughW = through.map { $0.width + 48 * u } ?? 0
        if o.hasPlayers {
            let pad = 14 * u, dot = 14 * u, afterDot = 8 * u, beforeScore = 10 * u, between = 8 * u
            var x = left
            let shown = Array(o.players.prefix(4))
            let full = shown.enumerated().map { n, player in player.initials.isEmpty ? "P\(n + 1)" : player.initials.trimmingCharacters(in: .whitespaces).uppercased() }
            func chip(_ label: String, _ player: OverlayPlayer) -> CGFloat {
                let name = Line(label, size: 27 * u, weight: 0.4, colour: white, tracking: 0.03)
                let score = player.scoreToPar.map { Line(scoreLabel($0), size: 27 * u, weight: 0.56, colour: white) }
                return pad + dot + afterDot + name.width + (score.map { beforeScore + $0.width } ?? 0) + pad
            }
            // Full names while they fit beside "through"; initials when they do not.
            let room = barW - (through == nil ? 0 : throughW + 4 * u)
            let wanted = zip(full, shown).reduce(0) { $0 + chip($1.0, $1.1) } + between * CGFloat(max(0, shown.count - 1))
            let labels = wanted <= room ? full : full.map(shortName)
            for (n, player) in shown.enumerated() {
                let active = player.id == o.playing
                let colour = active ? ink : white
                let label = labels[n]
                let name = Line(label, size: 27 * u, weight: 0.4, colour: colour, tracking: 0.03)
                let score = player.scoreToPar.map { Line(scoreLabel($0), size: 27 * u, weight: 0.56, colour: colour) }
                let w = pad + dot + afterDot + name.width + (score.map { beforeScore + $0.width } ?? 0) + pad
                p.box(CGRect(x: x, y: rowTop, width: w, height: chipH), active ? lime : forest, radius: 8 * u)
                let line = tracerColours[min(max(player.colour, 0), tracerColours.count - 1)]
                p.dot(x: x + pad + dot / 2, y: rowTop + chipH / 2, radius: dot / 2, line, ring: active ? ink : nil, ringWidth: 2.5 * u)
                p.text(name, x: x + pad + dot + afterDot, midY: rowTop + chipH / 2)
                if let score { p.text(score, x: x + w - pad - score.width, midY: rowTop + chipH / 2) }
                x += w + between
            }
            bottom = rowTop + chipH
            // "Through" shares the row while there is room for it, and drops below when there is not.
            if through != nil, x + 4 * u + throughW > left + barW { rowTop = bottom + 8 * u }
        }
        if let through {
            p.box(CGRect(x: left + barW - throughW, y: rowTop, width: throughW, height: chipH), forest, radius: 8 * u)
            p.text(through, x: left + barW - throughW / 2, midY: rowTop + chipH / 2, centred: true)
            bottom = rowTop + chipH
        }
        layout.top = CGRect(x: left, y: barTop, width: barW, height: bottom - barTop)
    }

    let cardLeft = (wide ? 64 : 74) * u
    let cardBottom = H - ((wide ? 0.105 : 0.148) * H).rounded()
    let nameMid = cardBottom + (wide ? 54 : 62) * u
    if o.hasCard {
        var rows: [(Line, CGFloat)] = []   // line and the room it takes
        if let shot = o.shot { rows.append((Line("SHOT \(shot)", size: 31 * u, weight: 0.3, colour: white, tracking: 0.03), 48 * u)) }
        if !o.club.isEmpty { rows.append((Line(o.club, size: 60 * u, weight: 0.56, colour: white, tracking: -0.01, fit: W - 2 * cardLeft - 81 * u), 64 * u)) }
        // While the length counts up, the card stays as wide as it will be at the end.
        var widest: CGFloat = 0
        var blank: Int?
        if let far = o.shotLength {
            let full = Line("\(far) \(o.unit)", size: 40 * u, weight: 0.23, colour: white)
            widest = full.width
            // Below nothing means the ball has not been hit yet: the row is kept, empty.
            if let shown = o.lengthShown, shown < 0 { blank = rows.count }
            rows.append((o.lengthShown.map { $0 < 0 ? full : Line("\($0) \(o.unit)", size: 40 * u, weight: 0.23, colour: white) } ?? full, 52 * u))
        }
        if let pin = o.toPin { rows.append((Line("\(pin) \(o.unit) to pin", size: 40 * u, weight: 0.23, colour: white), 52 * u)) }
        let stripe = 13 * u, padLeft = 28 * u, padRight = 44 * u, padY = 11 * u
        let cardW = max(300 * u, stripe + padLeft + max(widest, rows.map { $0.0.width }.max() ?? 0) + padRight)
        let cardH = rows.reduce(0) { $0 + $1.1 } + 2 * padY
        let cardTop = cardBottom - cardH
        p.box(CGRect(x: cardLeft, y: cardTop, width: cardW, height: cardH), forest, alpha: 0.94, radius: 9 * u)
        p.box(CGRect(x: cardLeft, y: cardTop, width: stripe, height: cardH), lime, radius: 9 * u, corners: (true, false, false, true))
        var y = cardTop + padY
        for (n, (line, room)) in rows.enumerated() {
            if n != blank { p.text(line, x: cardLeft + stripe + padLeft, midY: y + room / 2) }
            y += room
        }
        layout.bottom = CGRect(x: cardLeft, y: cardTop, width: cardW, height: cardH)
    }
    if !o.watermark.isEmpty {
        let tile = 54 * u
        let markW = p.logo(x: cardLeft, midY: nameMid, tile: tile)
        let pad = 16 * u
        let area = CGRect(x: cardLeft - pad, y: nameMid - tile / 2 - pad, width: markW + 2 * pad, height: tile + 2 * pad)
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
    // A group: one line each instead of the single big result.
    let table = card.rows.prefix(4)
    let tableRow = 92 * u
    if !table.isEmpty { rows.removeAll() }
    if !table.isEmpty, !card.total.isEmpty {
        rows.append((Line(card.total.uppercased(), size: 36 * u, weight: 0.4, colour: lime, tracking: 0.03, fit: cardW - 90 * u), 64 * u))
    }
    let padY = 26 * u
    let cardH = band + CGFloat(table.count) * tableRow + rows.reduce(0) { $0 + $1.1 } + 2 * padY
    let top = ((H - cardH) * 0.44).rounded()
    p.box(CGRect(x: left, y: top, width: cardW, height: cardH), forest, alpha: 0.96, radius: 16 * u)
    if band > 0 {
        p.box(CGRect(x: left, y: top, width: cardW, height: band), lime, radius: 16 * u, corners: (true, true, false, false))
        p.text(Line(card.heading.uppercased(), size: 34 * u, weight: 0.4, colour: ink, tracking: 0.04, fit: cardW - 60 * u), x: W / 2, midY: top + band / 2, centred: true)
    }
    var y = top + band + padY
    // Full names take a narrower setting and push the results along; initials sit as before.
    let edge = 48 * u, dot = 11 * u
    let rowNames = table.map { $0.name.trimmingCharacters(in: .whitespaces).uppercased() }
    let nameSize = (rowNames.contains { $0.count > 3 } ? 40 : 50) * u
    let nameLines = rowNames.map { Line($0, size: nameSize, weight: 0.56, colour: white, tracking: 0.02, fit: cardW * 0.4) }
    let nameX = left + edge + 2 * dot + 18 * u
    let from = max(left + 218 * u, nameX + (nameLines.map(\.width).max() ?? 0) + 30 * u)
    for (n, row) in table.enumerated() {
        let mid = y + tableRow / 2
        p.dot(x: left + edge + dot, y: mid, radius: dot, tracerColours[min(max(row.colour, 0), tracerColours.count - 1)])
        p.text(nameLines[n], x: nameX, midY: mid)
        let total = Line(row.total, size: 50 * u, weight: 0.56, colour: lime)
        p.text(total, x: left + cardW - edge - total.width, midY: mid)
        p.text(Line(row.result, size: 40 * u, weight: 0.23, colour: white, fit: left + cardW - edge - total.width - 24 * u - from), x: from, midY: mid)
        y += tableRow
    }
    for (line, room) in rows {
        p.text(line, x: W / 2, midY: y + room / 2, centred: true)
        y += room
    }
    if !card.watermark.isEmpty {
        p.logo(x: W / 2, midY: top + cardH + 64 * u, tile: 54 * u, centred: true)
    }
}

/// The scorecard that closes a round film: every hole, and what each player took.
public struct RoundCard: Codable, Sendable, Equatable {
    /// The event or round, such as "Saturday Roll Up". Written on the lime band.
    public var heading = ""
    public var course = ""
    /// The holes in the order they were played.
    public var holes: [Hole] = []
    /// Four players at most.
    public var players: [Player] = []
    public var watermark = ""
    /// How long the scorecard itself stays up.
    public var seconds = 4.0
    /// A picture behind the card, as Sonna Golf's photo recap has: a file path to a
    /// JPEG or PNG. Without one the card sits on the deep Sonna Tracer blue.
    public var background: String?
    /// How long the standings show before the scorecard. Missing means 3 seconds; 0 leaves them out.
    public var standingsSeconds: Double?

    var standingsTime: Double { max(0, standingsSeconds ?? 3) }

    public struct Hole: Codable, Sendable, Equatable {
        public var number: Int
        public var par: Int?
        public init(number: Int, par: Int? = nil) { self.number = number; self.par = par }
    }

    public struct Player: Codable, Sendable, Equatable {
        public var name: String
        public var colour: Int
        /// Strokes by hole number. A hole that is missing shows as a dash.
        public var strokes: [Int: Int]
        public init(name: String, colour: Int = 0, strokes: [Int: Int]) { self.name = name; self.colour = colour; self.strokes = strokes }
    }

    public init() {}
}

/// Reads the card's background picture, if it has one that can be read.
func loadBackdrop(_ card: RoundCard) -> CGImage? {
    guard let path = card.background, !path.isEmpty,
          let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    // The picture the right way up, as a phone photo is stored on its side.
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 2400]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

/// What goes behind the cards at the end of a round, filling the frame. A picture is
/// cropped to fill and darkened top and bottom as Sonna Golf's photo recap is; without
/// one, the deep Sonna Tracer blue with a soft glow low on the right.
func paintBackdrop(_ picture: CGImage?, into ctx: CGContext, width W: CGFloat, height H: CGFloat) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func shade(_ c: (r: Double, g: Double, b: Double), _ a: Double) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: a) }
    ctx.setFillColor(shade(ink, 1))
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    if let picture {
        let pw = CGFloat(picture.width), ph = CGFloat(picture.height)
        let k = max(W / pw, H / ph)
        ctx.interpolationQuality = .high
        ctx.draw(picture, in: CGRect(x: (W - pw * k) / 2, y: (H - ph * k) / 2, width: pw * k, height: ph * k))
        // Sonna Golf's photo card: 60% shade at the top, lightest a third of the way down, 85% at the foot.
        if let fade = CGGradient(colorsSpace: space, colors: [shade(ink, 0.6), shade(ink, 0.25), shade(ink, 0.35), shade(ink, 0.85)] as CFArray,
                                 locations: [0, 0.3, 0.55, 1]) {
            ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: H), end: .zero, options: [])
        }
    } else if let glow = CGGradient(colorsSpace: space, colors: [shade(raised, 1), shade(ink, 1)] as CFArray, locations: [0, 1]) {
        let reach = max(W, H) * 0.75
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: W * 0.85, y: 0), startRadius: 0,
                               endCenter: CGPoint(x: W * 0.85, y: 0), endRadius: reach, options: [.drawsAfterEndLocation])
    }
}

/// Where each player finished: strokes, the score against par over the holes with a
/// par, and how many holes they have played. Best first, as a leaderboard orders them.
struct Standing {
    var player: RoundCard.Player
    var gross: Int
    var toPar: Int?
    var played: Int
    var position = 1
    var tied = false
}

func standings(_ card: RoundCard) -> [Standing] {
    var rows = card.players.prefix(4).map { player -> Standing in
        var gross = 0, toPar = 0, counted = false, played = 0
        for hole in card.holes {
            guard let taken = player.strokes[hole.number] else { continue }
            gross += taken; played += 1
            if let par = hole.par { toPar += taken - par; counted = true }
        }
        return Standing(player: player, gross: gross, toPar: counted ? toPar : nil, played: played)
    }
    // Against par when everyone has one, else on strokes. Nobody who has played nothing leads.
    let byPar = rows.allSatisfy { $0.toPar != nil || $0.played == 0 }
    func key(_ s: Standing) -> (Int, Int) { (s.played == 0 ? 1 : 0, byPar ? (s.toPar ?? 0) : s.gross) }
    rows.sort { key($0) < key($1) }
    for i in rows.indices {
        if i > 0, key(rows[i]) == key(rows[i - 1]) { rows[i].position = rows[i - 1].position } else { rows[i].position = i + 1 }
    }
    for i in rows.indices { rows[i].tied = rows.filter { $0.position == rows[i].position }.count > 1 }
    return rows
}

/// The standings that open the end of a round, before the full scorecard: a leaderboard
/// as Sonna Golf shows one, or for a player on their own, their score large.
func paintStandings(_ card: RoundCard, into ctx: CGContext, width W: CGFloat, height H: CGFloat, backdrop: CGImage? = nil) {
    paintBackdrop(backdrop, into: ctx, width: W, height: H)
    let u = min(W, H) / 1080
    let p = Painter(ctx: ctx, height: H)
    let white = (r: 1.0, g: 1.0, b: 1.0), mute = (r: 0.604, g: 0.690, b: 0.780), soft = (r: 0.827, g: 0.878, b: 0.933)
    let rows = standings(card)
    let solo = rows.count == 1
    let colW = min(W - 128 * u, 1080 * u), left = (W - colW) / 2

    // How tall everything is, so it can sit a little above the middle.
    let headerH = 64 * u, rowH = 124 * u
    let title = card.heading.isEmpty ? card.course : card.heading
    let sub = [card.heading.isEmpty ? "" : card.course, card.holes.isEmpty ? "" : "\(card.holes.count) holes"].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    let head = 30 * u + 34 * u + 82 * u + (sub.isEmpty ? 0 : 24 * u + 36 * u)
    let body = solo ? 40 * u + 300 * u + 40 * u + 48 * u : headerH + CGFloat(rows.count) * rowH
    let gap = 70 * u
    var y = max(96 * u, ((H - head - gap - body) * 0.44).rounded())

    // "● ROUND COMPLETE", then the round's name and where it was played.
    let eyebrow = Line("ROUND COMPLETE", size: 30 * u, weight: 0.4, colour: lime, tracking: 0.16)
    let dotR = 8 * u
    let eyebrowW = 2 * dotR + 16 * u + eyebrow.width
    p.dot(x: W / 2 - eyebrowW / 2 + dotR, y: y + 15 * u, radius: dotR, (red: lime.r, green: lime.g, blue: lime.b))
    p.text(eyebrow, x: W / 2 - eyebrowW / 2 + 2 * dotR + 16 * u, midY: y + 15 * u)
    y += 30 * u + 34 * u
    p.text(Line(title, size: 82 * u, weight: 0.56, colour: white, tracking: -0.02, fit: colW), x: W / 2, midY: y + 41 * u, centred: true)
    y += 82 * u
    if !sub.isEmpty {
        y += 24 * u
        p.text(Line(sub, size: 36 * u, weight: 0.23, colour: soft, fit: colW), x: W / 2, midY: y + 18 * u, centred: true)
        y += 36 * u
    }
    y += gap

    if solo, let me = rows.first {
        // One player: the name, the strokes large, and the score against par.
        p.text(Line(me.player.name.uppercased(), size: 34 * u, weight: 0.4, colour: soft, tracking: 0.1, fit: colW), x: W / 2, midY: y + 17 * u, centred: true)
        y += 40 * u
        p.text(Line(me.gross > 0 ? "\(me.gross)" : "\u{2013}", size: 300 * u, weight: 0.56, colour: white, tracking: -0.03), x: W / 2, midY: y + 150 * u, centred: true)
        y += 300 * u + 40 * u
        let line = [me.toPar.map { "\(scoreLabel($0)) VS PAR" }, me.played < card.holes.count ? "THRU \(me.played)" : nil].compactMap { $0 }.joined(separator: "  \u{00B7}  ")
        p.text(Line(line, size: 48 * u, weight: 0.56, colour: lime, tracking: 0.04), x: W / 2, midY: y + 24 * u, centred: true)
    } else {
        // The leaderboard: POS, PLAYER, the score, THRU, as Sonna Golf's final standings.
        let posW = 128 * u, thruW = 130 * u, scoreW = 170 * u, pad = 28 * u
        let thruX = left + colW - pad - thruW / 2, scoreX = left + colW - pad - thruW - scoreW / 2
        let nameX = left + pad + posW
        let byPar = rows.allSatisfy { $0.toPar != nil || $0.played == 0 }
        p.box(CGRect(x: left, y: y, width: colW, height: headerH), forest, radius: 18 * u, corners: (true, true, false, false))
        let label = { (t: String) in Line(t, size: 22 * u, weight: 0.4, colour: mute, tracking: 0.1) }
        p.text(label("POS"), x: left + pad + posW * 0.32, midY: y + headerH / 2, centred: true)
        p.text(label("PLAYER"), x: nameX, midY: y + headerH / 2)
        p.text(label(byPar ? "TO PAR" : "STROKES"), x: scoreX, midY: y + headerH / 2, centred: true)
        p.text(label("THRU"), x: thruX, midY: y + headerH / 2, centred: true)
        y += headerH
        for (i, row) in rows.enumerated() {
            let last = i == rows.count - 1, leads = row.position == 1
            let frame = CGRect(x: left, y: y, width: colW, height: rowH)
            p.box(frame, leads ? raised : ink, alpha: 0.9, radius: last ? 18 * u : 0, corners: (false, false, last, last))
            if leads { p.box(CGRect(x: left, y: y, width: 8 * u, height: rowH), lime, radius: last ? 4 * u : 0, corners: (false, false, false, last)) }
            if i > 0 { p.box(CGRect(x: left, y: y, width: colW, height: 1.5 * u), white, alpha: 0.10) }
            let mid = y + rowH / 2
            // "T1" for a tie, as Sonna Golf writes it: a small T before the number.
            let number = Line("\(row.position)", size: 54 * u, weight: 0.56, colour: leads ? lime : white)
            let t = Line(row.tied ? "T" : "", size: 26 * u, weight: 0.4, colour: soft)
            let posStart = left + pad + posW * 0.32 - (t.width + number.width) / 2
            p.text(t, x: posStart, midY: mid + 6 * u)
            p.text(number, x: posStart + t.width + (row.tied ? 3 * u : 0), midY: mid)
            let dot = 11 * u
            p.dot(x: nameX + dot, y: mid - 18 * u, radius: dot, tracerColours[min(max(row.player.colour, 0), tracerColours.count - 1)])
            let nameW = scoreX - scoreW / 2 - nameX - 2 * dot - 30 * u
            p.text(Line(row.player.name, size: 44 * u, weight: 0.4, colour: white, fit: nameW), x: nameX + 2 * dot + 16 * u, midY: mid - 18 * u)
            if row.played > 0 {
                p.text(Line("\(row.gross) strokes", size: 28 * u, weight: 0.23, colour: soft), x: nameX + 2 * dot + 16 * u, midY: mid + 30 * u)
            }
            let score = row.played == 0 ? "\u{2013}" : byPar ? scoreLabel(row.toPar ?? 0) : "\(row.gross)"
            p.text(Line(score, size: 56 * u, weight: 0.56, colour: white), x: scoreX, midY: mid, centred: true)
            let thru = row.played >= card.holes.count && row.played > 0 ? "F" : "\(row.played)"
            p.text(Line(thru, size: 40 * u, weight: 0.23, colour: soft), x: thruX, midY: mid, centred: true)
            y += rowH
        }
    }
    if !card.watermark.isEmpty {
        p.logo(x: W / 2, midY: H - 90 * u, tile: 54 * u, centred: true)
    }
}

/// Fills the frame with the round's scorecard: the nines one above the other, par
/// and each player's strokes under the hole numbers, and the totals along the bottom.
/// `ctx` is a plain context over the frame, origin bottom left.
func paintRoundCard(_ card: RoundCard, into ctx: CGContext, width W: CGFloat, height H: CGFloat, backdrop: CGImage? = nil) {
    let u = min(W, H) / 1080
    let p = Painter(ctx: ctx, height: H)
    let white = (r: 1.0, g: 1.0, b: 1.0), mute = (r: 0.604, g: 0.690, b: 0.780)
    paintBackdrop(backdrop, into: ctx, width: W, height: H)

    let players = Array(card.players.prefix(4))
    let nines = stride(from: 0, to: card.holes.count, by: 9).map { Array(card.holes[$0..<min($0 + 9, card.holes.count)]) }
    let cardW = min(W - 72 * u, 1560 * u), left = (W - cardW) / 2
    let band = 84 * u, padX = 26 * u, padY = 20 * u, gap = 20 * u
    let foot = players.isEmpty ? 0 : 104 * u
    let rowCount = nines.count * (2 + players.count)
    let gaps = CGFloat(max(0, nines.count - 1)) * gap
    let rowH = min(68 * u, (H - 170 * u - band - foot - 2 * padY - gaps) / CGFloat(max(1, rowCount)))
    let cardH = band + 2 * padY + CGFloat(rowCount) * rowH + gaps + foot
    let top = ((H - cardH) * 0.42).rounded()

    p.box(CGRect(x: left, y: top, width: cardW, height: cardH), forest, radius: 18 * u)
    p.box(CGRect(x: left, y: top, width: cardW, height: band), lime, radius: 18 * u, corners: (true, true, false, false))
    let heading = [card.heading, card.course].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    p.text(Line(heading.uppercased(), size: 36 * u, weight: 0.4, colour: ink, tracking: 0.04, fit: cardW - 60 * u), x: W / 2, midY: top + band / 2, centred: true)

    // A name column, nine holes, and the nine's sum.
    let sumW = 124 * u
    let size = min(36 * u, rowH * 0.54), small = size * 0.74
    // The name column grows for full names, as far as the hole columns can spare.
    let gridDot = min(10 * u, rowH * 0.17), nameInset = 16 * u + 2 * gridDot + 12 * u
    let gridNames = players.map { $0.name.trimmingCharacters(in: .whitespaces).uppercased() }
    let widest = gridNames.map { Line($0, size: size, weight: 0.56, colour: white, tracking: 0.02).width }.max() ?? 0
    let labelW = max(150 * u, min(nameInset + widest + 18 * u, min(330 * u, cardW * 0.3)))
    let cell = (cardW - 2 * padX - labelW - sumW) / 9
    let x0 = left + padX
    func centre(_ column: Int) -> CGFloat { x0 + labelW + (CGFloat(column) + 0.5) * cell }
    let sumX = x0 + labelW + 9 * cell + sumW / 2
    let standard = card.holes.count == 18 && card.holes.first?.number == 1

    var y = top + band + padY
    for (n, nine) in nines.enumerated() {
        // Hole numbers.
        var mid = y + rowH / 2
        p.box(CGRect(x: x0, y: y, width: cardW - 2 * padX, height: rowH), ink, alpha: 0.55, radius: 8 * u)
        p.text(Line("HOLE", size: small, weight: 0.4, colour: mute, tracking: 0.05), x: x0 + 16 * u, midY: mid)
        for (i, hole) in nine.enumerated() { p.text(Line("\(hole.number)", size: size, weight: 0.4, colour: white), x: centre(i), midY: mid, centred: true) }
        let sumName = standard ? (n == 0 ? "OUT" : "IN") : "SUM"
        p.text(Line(sumName, size: small, weight: 0.4, colour: mute, tracking: 0.05), x: sumX, midY: mid, centred: true)
        y += rowH
        // Par.
        mid = y + rowH / 2
        p.text(Line("PAR", size: small, weight: 0.4, colour: mute, tracking: 0.05), x: x0 + 16 * u, midY: mid)
        for (i, hole) in nine.enumerated() { p.text(Line(hole.par.map(String.init) ?? "\u{2013}", size: size, weight: 0.23, colour: mute), x: centre(i), midY: mid, centred: true) }
        if nine.allSatisfy({ $0.par != nil }) {
            p.text(Line("\(nine.reduce(0) { $0 + ($1.par ?? 0) })", size: size, weight: 0.23, colour: mute), x: sumX, midY: mid, centred: true)
        }
        y += rowH
        // Each player.
        for (who, player) in players.enumerated() {
            mid = y + rowH / 2
            p.box(CGRect(x: x0, y: y, width: cardW - 2 * padX, height: 1.5 * u), white, alpha: 0.10)
            let dot = gridDot
            p.dot(x: x0 + 16 * u + dot, y: mid, radius: dot, tracerColours[min(max(player.colour, 0), tracerColours.count - 1)])
            p.text(Line(gridNames[who], size: size, weight: 0.56, colour: white, tracking: 0.02, fit: labelW - nameInset - 10 * u), x: x0 + nameInset, midY: mid)
            var sum = 0, scored = 0
            for (i, hole) in nine.enumerated() {
                guard let taken = player.strokes[hole.number] else {
                    p.text(Line("\u{2013}", size: size, weight: 0.23, colour: mute), x: centre(i), midY: mid, centred: true)
                    continue
                }
                sum += taken; scored += 1
                let under = hole.par.map { taken < $0 } ?? false
                p.text(Line("\(taken)", size: size, weight: under ? 0.56 : 0.4, colour: under ? lime : white), x: centre(i), midY: mid, centred: true)
            }
            if scored > 0 { p.text(Line("\(sum)", size: size, weight: 0.56, colour: white), x: sumX, midY: mid, centred: true) }
            y += rowH
        }
        y += gap
    }
    y -= gap

    // The totals: strokes, and the score against par, for each player.
    if !players.isEmpty {
        p.box(CGRect(x: x0, y: y + 14 * u, width: cardW - 2 * padX, height: 1.5 * u), white, alpha: 0.18)
        let slot = (cardW - 2 * padX) / CGFloat(players.count), mid = y + 14 * u + (foot - 14 * u) / 2
        let big = min(46 * u, slot * 0.17)
        for (i, player) in players.enumerated() {
            var gross = 0, toPar = 0, counted = false
            for hole in card.holes {
                guard let taken = player.strokes[hole.number] else { continue }
                gross += taken
                if let par = hole.par { toPar += taken - par; counted = true }
            }
            let total = Line(gross > 0 ? "\(gross)" : "\u{2013}", size: big, weight: 0.56, colour: white)
            let score = Line(counted ? scoreLabel(toPar) : "", size: big, weight: 0.56, colour: lime)
            let dot = big * 0.22, space = big * 0.38
            let rest = 2 * dot + space * 0.7 + space + total.width + (counted ? space + score.width : 0)
            // The full name while it fits its share of the strip, initials when it does not.
            var name = Line(gridNames[i], size: big * 0.8, weight: 0.56, colour: white, tracking: 0.02)
            if rest + name.width > slot - 24 * u { name = Line(shortName(gridNames[i]), size: big * 0.8, weight: 0.56, colour: white, tracking: 0.02) }
            let width = rest + name.width
            var x = x0 + (CGFloat(i) + 0.5) * slot - width / 2
            p.dot(x: x + dot, y: mid, radius: dot, tracerColours[min(max(player.colour, 0), tracerColours.count - 1)])
            x += 2 * dot + space * 0.7
            p.text(name, x: x, midY: mid); x += name.width + space
            p.text(total, x: x, midY: mid); x += total.width + space
            if counted { p.text(score, x: x, midY: mid) }
        }
    }
    if !card.watermark.isEmpty {
        p.logo(x: W / 2, midY: top + cardH + 62 * u, tile: 54 * u, centred: true)
    }
}

/// The round's scorecard as a picture, the size of a frame, or with `standings` the
/// leaderboard that comes before it. Either sits on the card's background.
public func roundCardImage(_ card: RoundCard, width: Int, height: Int, standings: Bool = false) -> CGImage? {
    guard width > 0, height > 0, let ctx = overlayContext(width: width, height: height) else { return nil }
    let backdrop = loadBackdrop(card)
    if standings {
        paintStandings(card, into: ctx, width: CGFloat(width), height: CGFloat(height), backdrop: backdrop)
    } else {
        paintRoundCard(card, into: ctx, width: CGFloat(width), height: CGFloat(height), backdrop: backdrop)
    }
    return ctx.makeImage()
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

/// The overlay for each frame of a shot. It is the same picture throughout, unless the shot
/// length is counting up with the line: then the card is redrawn each time the number moves.
final class OverlayStamper: @unchecked Sendable {
    typealias Piece = (image: CGImage, rect: CGRect)
    private let overlay: ShotOverlay
    private let width: Int, height: Int
    private let strike: Double, flight: Double
    private let counting: Bool
    private let still: [Piece]
    private var shown = Int.min
    private var last: [Piece] = []

    /// `flight` is the line being drawn on the shot, if there is one.
    init(_ overlay: ShotOverlay?, width: Int, height: Int, flight: Flight?) {
        self.overlay = overlay ?? ShotOverlay()
        self.width = width; self.height = height
        strike = flight?.t0 ?? 0
        self.flight = flight?.landing ?? 0
        counting = overlay?.shotLength != nil && overlay?.countUp != false && flight != nil && self.flight > 0.2
        still = overlay.map { overlayPieces($0, width: width, height: height) } ?? []
    }

    /// The pieces to draw on the frame at `time` in the clip.
    func pieces(at time: Double) -> [Piece] {
        guard counting, let far = overlay.shotLength else { return still }
        let part = min(1, max(0, (time - strike) / flight))
        // Nothing is written until the ball is hit.
        let value = time < strike ? -1 : part >= 1 ? far : Int(Double(far) * part)
        if value == far { return still }
        if value != shown {
            var o = overlay
            o.lengthShown = value
            last = overlayPieces(o, width: width, height: height)
            shown = value
        }
        return last
    }
}

/// Makes Inter Tight, bundled here for the overlay, available to the app's own text by
/// its PostScript names (InterTight-Medium, -SemiBold, -Bold, -ExtraBold). Call once at launch.
public func registerBrandFonts() {
    for name in ["Medium", "SemiBold", "Bold", "ExtraBold"] {
        guard let url = Bundle.module.url(forResource: "InterTight-\(name)", withExtension: "ttf", subdirectory: "Fonts") else { continue }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}
