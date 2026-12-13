import AppKit

// The app icon and menu template share one silhouette in a 1024-point canvas.
enum LyraMark {
    static func note() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 475, y: 440))
        p.line(to: NSPoint(x: 475, y: 756))
        p.curve(to: NSPoint(x: 551, y: 783), controlPoint1: NSPoint(x: 475, y: 800), controlPoint2: NSPoint(x: 520, y: 815))
        p.curve(to: NSPoint(x: 731, y: 657), controlPoint1: NSPoint(x: 610, y: 720), controlPoint2: NSPoint(x: 673, y: 703))
        p.curve(to: NSPoint(x: 741, y: 451), controlPoint1: NSPoint(x: 807, y: 598), controlPoint2: NSPoint(x: 807, y: 508))
        p.curve(to: NSPoint(x: 700, y: 468), controlPoint1: NSPoint(x: 723, y: 434), controlPoint2: NSPoint(x: 701, y: 442))
        p.curve(to: NSPoint(x: 572, y: 589), controlPoint1: NSPoint(x: 698, y: 534), controlPoint2: NSPoint(x: 632, y: 548))
        p.line(to: NSPoint(x: 572, y: 374))
        p.curve(to: NSPoint(x: 384, y: 225), controlPoint1: NSPoint(x: 572, y: 276), controlPoint2: NSPoint(x: 465, y: 225))
        p.curve(to: NSPoint(x: 257, y: 329), controlPoint1: NSPoint(x: 303, y: 225), controlPoint2: NSPoint(x: 257, y: 264))
        p.curve(to: NSPoint(x: 475, y: 440), controlPoint1: NSPoint(x: 257, y: 413), controlPoint2: NSPoint(x: 378, y: 473))
        p.close()
        return p
    }

    static func star() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 0, y: 1))
        for i in 0..<4 {
            let a = CGFloat(i) * .pi / 2
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: x*cos(a)+y*sin(a), y: y*cos(a)-x*sin(a))
            }
            p.curve(to: point(1,0), controlPoint1: point(0.16,0.26), controlPoint2: point(0.26,0.16))
        }
        p.close()
        let t = NSAffineTransform()
        t.translateX(by: 325, yBy: 632)
        t.scaleX(by: 109, yBy: 126)
        p.transform(using: t as AffineTransform)
        return p
    }

    static func menuIcon() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let t = NSAffineTransform()
            t.translateX(by: 9, yBy: 9)
            t.scale(by: 17 / 580)
            t.translateX(by: -501, yBy: -512)
            t.concat()
            NSColor.black.setFill()
            note().fill()
            star().fill()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Lyra"
        return icon
    }
}
