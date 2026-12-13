import AppKit

@main
struct RenderIcon {
    static func main() throws {
        let destination = URL(fileURLWithPath: ".build/Lyra.iconset")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let n = base * scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                let t = NSAffineTransform()
                t.scale(by: CGFloat(n) / 1024)
                t.concat()
                draw(CGFloat(n)/1024)
                NSGraphicsContext.restoreGraphicsState()
                let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
            }
        }
    }

    static func draw(_ scale: CGFloat) {
        func rgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat(hex >> 8 & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
        }
        let tile = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 192, yRadius: 192)
        func shadow(_ path: NSBezierPath, _ color: NSColor, _ radius: CGFloat, _ y: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow()
            s.shadowColor = color
            s.shadowBlurRadius = radius*scale
            s.shadowOffset = NSSize(width: 0, height: y*scale)
            s.set()
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        shadow(tile, NSColor.black.withAlphaComponent(0.32), 23, -12)
        NSGradient(colors: [rgb(0x263967),rgb(0x111531),rgb(0x1e1246)])!.draw(in: tile, angle: -57)
        tile.lineWidth = 5
        NSColor.white.withAlphaComponent(0.17).setStroke()
        tile.stroke()
        let note = LyraMark.note()
        shadow(note,rgb(0x6249ff).withAlphaComponent(0.43), 72, -10)
        NSGradient(colors: [rgb(0x82faff),rgb(0x599fff),rgb(0x8562ff),rgb(0xe4a1ff)])!.draw(in: note, angle: -55)
        let star = LyraMark.star()
        shadow(star,rgb(0x78edff).withAlphaComponent(0.65), 42, 0)
        NSGradient(colors: [rgb(0xffffff),rgb(0x7ceeff)])!.draw(in: star, angle: -72)
    }
}
