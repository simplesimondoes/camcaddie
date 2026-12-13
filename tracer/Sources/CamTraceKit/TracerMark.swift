import CoreGraphics

/// The Sonna Tracer app icon, drawn as vectors so it stays sharp at any size: a lime ball
/// flight on forest green, ending in a red ball, the same red as the live dot in the Sonna Golf icon. Measured from the 1024 px app icon.
enum TracerMark {
    private static let forest = CGColor(srgbRed: 10 / 255.0, green: 31 / 255.0, blue: 22 / 255.0, alpha: 1)
    /// #E14D3A, the Sonna Golf live dot.
    private static let sonnaRed = CGColor(srgbRed: 225 / 255.0, green: 77 / 255.0, blue: 58 / 255.0, alpha: 1)
    private static let lime = CGColor(srgbRed: 0.733, green: 0.945, blue: 0.196, alpha: 1)

    /// Draws the tile `size` pixels square with its top left at `origin`, in a context whose
    /// origin is bottom left.
    static func draw(in ctx: CGContext, x: CGFloat, top: CGFloat, size: CGFloat) {
        let k = size / 1024
        ctx.saveGState()
        // Icon space (1024 square, y down) to the context.
        ctx.translateBy(x: x, y: top)
        ctx.scaleBy(x: k, y: -k)

        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 229, cornerHeight: 229, transform: nil))
        ctx.setFillColor(forest); ctx.fillPath()

        let flight = CGMutablePath()
        flight.move(to: CGPoint(x: 248, y: 770))
        flight.addCurve(to: CGPoint(x: 770, y: 522), control1: CGPoint(x: 460, y: 260), control2: CGPoint(x: 700, y: 40))
        ctx.setLineCap(.round)
        // Two soft steps of glow, then the line itself.
        for (width, alpha) in [(150.0, 0.16), (112.0, 0.3)] {
            ctx.addPath(flight); ctx.setStrokeColor(lime.copy(alpha: alpha)!); ctx.setLineWidth(width); ctx.strokePath()
        }
        ctx.addPath(flight); ctx.setStrokeColor(lime); ctx.setLineWidth(74); ctx.strokePath()

        for (r, alpha) in [(84.0, 0.16), (70.0, 0.3)] {
            ctx.setFillColor(lime.copy(alpha: alpha)!)
            ctx.fillEllipse(in: CGRect(x: 770 - r, y: 522 - r, width: 2 * r, height: 2 * r))
        }
        ctx.setFillColor(sonnaRed)
        ctx.fillEllipse(in: CGRect(x: 770 - 56, y: 522 - 56, width: 112, height: 112))
        ctx.restoreGState()
    }
}
