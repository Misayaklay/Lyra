import AppKit

let destination = URL(fileURLWithPath: ".build/FuCi.iconset")
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = base * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n) / 1024)
        transform.concat()
        let shape = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 192, yRadius: 192)
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 25
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(srgbRed: 0.26, green: 0.2, blue: 0.29, alpha: 1),
                   ending: NSColor(srgbRed: 0.065, green: 0.06, blue: 0.1, alpha: 1))!.draw(in: shape, angle: -72)
        NSColor.white.withAlphaComponent(0.2).setStroke()
        shape.lineWidth = 6
        shape.stroke()
        for (i, length) in [122, 254, 398, 218, 130].enumerated() {
            let frame = NSRect(x: 237 + i * 120, y: 553 - length / 2, width: 70, height: length)
            let path = NSBezierPath(roundedRect: frame, xRadius: 35, yRadius: 35)
            NSGradient(starting: NSColor(srgbRed: 1, green: 0.64, blue: 0.61, alpha: 1),
                       ending: NSColor(srgbRed: 1, green: 0.17, blue: 0.4, alpha: 1))!.draw(in: path, angle: -90)
        }
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 273, y: 243, width: 478, height: 49), xRadius: 24, yRadius: 24).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
    }
}
