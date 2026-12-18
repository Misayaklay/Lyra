import AppKit

enum LyraMark {
    static func icon(for appearance: NSAppearance, in bundle: Bundle = .main) -> NSImage? {
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let names = dark ? ["LyraDark", "Lyra"] : ["Lyra"]
        for name in names {
            if let url = bundle.url(forResource: name, withExtension: "icns"),
               let image = NSImage(contentsOf: url) { return image }
        }
        return nil
    }

    // Optical size for the menu bar. Widen the hairlines and round the fine tail.
    static func menuIcon(ink: NSColor = .black) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let path = NSBezierPath()
            path.windingRule = .evenOdd
            func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: NSPoint(x: x, y: y)) }
            func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
                path.curve(to: NSPoint(x: x, y: y), controlPoint1: NSPoint(x: a, y: b),
                           controlPoint2: NSPoint(x: c, y: d))
            }
            move(217, 356)
            curve(222, 137, 330, 0, 443, 0)
            curve(575, 0, 565, 218, 283, 388)
            curve(278, 450, 259, 518, 230, 571)
            curve(345, 494, 398, 490, 478, 522)
            curve(546, 546, 590, 526, 633, 490)
            curve(650, 476, 658, 494, 641, 512)
            curve(588, 585, 524, 598, 428, 579)
            curve(332, 561, 269, 583, 189, 638)
            curve(86, 711, -8, 683, 1, 594)
            curve(8, 505, 103, 436, 217, 356)
            path.close()
            move(285, 318)
            curve(286, 196, 354, 72, 421, 76)
            curve(484, 80, 425, 211, 285, 318)
            path.close()
            move(212, 419)
            curve(211, 460, 203, 510, 188, 551)
            curve(160, 533, 118, 528, 74, 547)
            curve(100, 490, 162, 450, 212, 419)
            path.close()

            let scale = rect.height * 0.87 / path.bounds.height
            var transform = AffineTransform()
            transform.translate(x: rect.midX, y: rect.midY)
            transform.scale(x: scale, y: -scale)
            transform.translate(x: -path.bounds.midX, y: -path.bounds.midY)
            path.transform(using: transform)
            path.lineJoinStyle = .round
            path.lineWidth = scale * 15
            ink.set()
            path.fill()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Lyra"
        return image
    }
}
