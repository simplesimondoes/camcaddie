import CoreGraphics

/// The Sonna Tracer app icon, drawn as vectors so it stays sharp at any size: the Sonna rings
/// in ice white on deep blue, the outer ring traced as a ball flight in electric blue, thin at
/// the strike and full width at the ball. The same geometry as brand/make-brand.swift, which
/// makes the app icon itself; keep the two in step.
enum TracerMark {
    private static let deep = CGColor(srgbRed: 0x14 / 255.0, green: 0x2D / 255.0, blue: 0x49 / 255.0, alpha: 1)
    private static let deepLight = CGColor(srgbRed: 0x1D / 255.0, green: 0x3D / 255.0, blue: 0x60 / 255.0, alpha: 1)
    private static let deepDark = CGColor(srgbRed: 0x0D / 255.0, green: 0x20 / 255.0, blue: 0x36 / 255.0, alpha: 1)
    private static let ice = CGColor(srgbRed: 0xF0 / 255.0, green: 0xF6 / 255.0, blue: 1, alpha: 1)
    private static let electric = CGColor(srgbRed: 0x60 / 255.0, green: 0xB9 / 255.0, blue: 1, alpha: 1)

    /// The flight along the outer ring, in the mark's 100 unit box: from 150 to 315 degrees.
    private static let flight: [CGPoint] = (0...120).map { i in
        let a = (150 + 165 * CGFloat(i) / 120) * .pi / 180
        return CGPoint(x: 50 + 42 * cos(a), y: 50 + 42 * sin(a))
    }

    /// A stroke growing from `w0` to `w1` along the flight, as a filled outline.
    private static func tapered(_ w0: CGFloat, _ w1: CGFloat) -> CGPath {
        var left: [CGPoint] = [], right: [CGPoint] = []
        for (i, p) in flight.enumerated() {
            let a = flight[max(0, i - 1)], b = flight[min(flight.count - 1, i + 1)]
            let dx = b.x - a.x, dy = b.y - a.y, len = max(0.0001, (dx * dx + dy * dy).squareRoot())
            let t = CGFloat(i) / CGFloat(flight.count - 1)
            let w = (w0 + (w1 - w0) * t * t * (3 - 2 * t)) / 2
            left.append(CGPoint(x: p.x - dy / len * w, y: p.y + dx / len * w))
            right.append(CGPoint(x: p.x + dy / len * w, y: p.y - dx / len * w))
        }
        let path = CGMutablePath()
        path.addLines(between: left + right.reversed()); path.closeSubpath()
        path.addEllipse(in: CGRect(x: flight[0].x - w0 / 2, y: flight[0].y - w0 / 2, width: w0, height: w0))
        return path
    }

    /// Draws the tile `size` pixels square with its top left at `origin`, in a context whose
    /// origin is bottom left.
    static func draw(in ctx: CGContext, x: CGFloat, top: CGFloat, size: CGFloat) {
        let k = size / 1024
        ctx.saveGState()
        // Icon space (1024 square, y down) to the context.
        ctx.translateBy(x: x, y: top)
        ctx.scaleBy(x: k, y: -k)

        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 229, cornerHeight: 229, transform: nil))
        ctx.clip()
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let ground = CGGradient(colorsSpace: space, colors: [deepLight, deep, deepDark] as CFArray, locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(ground, startCenter: CGPoint(x: 799, y: 205), startRadius: 0, endCenter: CGPoint(x: 512, y: 512),
                                   endRadius: 870, options: [.drawsAfterEndLocation])
        }

        // The mark, 100 units across, inset 17% as in the app icon.
        ctx.translateBy(x: 174.08, y: 174.08)
        ctx.scaleBy(x: 6.7584, y: 6.7584)
        ctx.setLineWidth(5)
        for (r, alpha) in [(42.0, 0.25), (32.0, 0.55)] as [(CGFloat, CGFloat)] {
            ctx.setStrokeColor(ice.copy(alpha: alpha)!)
            ctx.strokeEllipse(in: CGRect(x: 50 - r, y: 50 - r, width: 2 * r, height: 2 * r))
        }
        ctx.setFillColor(ice); ctx.fillEllipse(in: CGRect(x: 30, y: 30, width: 40, height: 40))
        let end = flight[flight.count - 1]
        ctx.addPath(tapered(1.6 * 2.6, 6.4 * 2.2)); ctx.setFillColor(electric.copy(alpha: 0.18)!); ctx.fillPath()
        ctx.setFillColor(electric.copy(alpha: 0.22)!); ctx.fillEllipse(in: CGRect(x: end.x - 11, y: end.y - 11, width: 22, height: 22))
        ctx.addPath(tapered(1.6, 6.4)); ctx.setFillColor(electric); ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: end.x - 7, y: end.y - 7, width: 14, height: 14))
        ctx.restoreGState()
    }
}
