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
        rgb(0x103D38).setFill()
        tile.fill()
        rgb(0xFFF6E6).setFill()
        LyraMark.monogram(compact: scale <= 32.0 / 1024).fill()
    }
}
