import AppKit

enum LyraMark {
    // Coordinates in a 1024 pt canvas, with the origin at bottom left.
    static func monogram(compact: Bool = false) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 304, y: 734))
        p.curve(to: NSPoint(x: 421, y: 778), controlPoint1: NSPoint(x: 320, y: 764), controlPoint2: NSPoint(x: 361, y: 778))
        p.line(to: NSPoint(x: 457, y: 778))
        p.curve(to: NSPoint(x: 462, y: 764), controlPoint1: NSPoint(x: 470, y: 778), controlPoint2: NSPoint(x: 471, y: 769))
        p.curve(to: NSPoint(x: 408, y: 657), controlPoint1: NSPoint(x: 418, y: 745), controlPoint2: NSPoint(x: 408, y: 706))
        p.line(to: NSPoint(x: 408, y: 413))
        p.curve(to: NSPoint(x: 542, y: 292), controlPoint1: NSPoint(x: 408, y: 332), controlPoint2: NSPoint(x: 457, y: 292))
        p.curve(to: NSPoint(x: 721, y: 355), controlPoint1: NSPoint(x: 612, y: 292), controlPoint2: NSPoint(x: 670, y: 317))
        p.curve(to: NSPoint(x: 733, y: 346), controlPoint1: NSPoint(x: 731, y: 364), controlPoint2: NSPoint(x: 739, y: 359))
        let bottom: CGFloat = compact ? 231 : 244
        p.curve(to: NSPoint(x: 539, y: bottom), controlPoint1: NSPoint(x: 704, y: 278), controlPoint2: NSPoint(x: 634, y: bottom))
        p.curve(to: NSPoint(x: 337, y: 396), controlPoint1: NSPoint(x: 404, y: bottom), controlPoint2: NSPoint(x: 337, y: 289))
        p.line(to: NSPoint(x: 337, y: 680))
        p.curve(to: NSPoint(x: 308, y: 720), controlPoint1: NSPoint(x: 337, y: 705), controlPoint2: NSPoint(x: 326, y: 719))
        p.curve(to: NSPoint(x: 304, y: 734), controlPoint1: NSPoint(x: 300, y: 720), controlPoint2: NSPoint(x: 299, y: 725))
        p.close()
        let radius: CGFloat = compact ? 28 : 22
        for (x, top) in [(CGFloat(496), CGFloat(582)), (CGFloat(586), CGFloat(654))] {
            let base: CGFloat = compact ? 360 : 346
            p.move(to: NSPoint(x: x - radius, y: base))
            p.appendArc(withCenter: NSPoint(x: x, y: top - radius), radius: radius,
                        startAngle: 180, endAngle: 0, clockwise: true)
            p.line(to: NSPoint(x: x + radius, y: base))
            p.close()
        }
        return p
    }

    static func menuIcon() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let t = NSAffineTransform()
            t.translateX(by: 9, yBy: 9)
            t.scale(by: 16 / 547)
            t.translateX(by: -512, yBy: -505)
            t.concat()
            NSColor.black.setFill()
            monogram(compact: true).fill()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Lyra"
        return icon
    }
}
