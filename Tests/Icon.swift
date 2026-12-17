import AppKit

@main
struct RenderIcon {
    static func main() throws {
        for (art, name) in [("Day", "Lyra"), ("Night", "LyraDark")] {
            let destination = URL(fileURLWithPath: ".build/\(name).iconset")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            guard let image = NSImage(contentsOfFile: "Design/MacStudy/\(art).png") else {
                throw CocoaError(.fileReadCorruptFile)
            }
            for base in [16, 32, 128, 256, 512] {
                for scale in [1, 2] {
                    let n = base * scale
                    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                    NSGraphicsContext.current?.imageInterpolation = .high
                    image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
                    NSGraphicsContext.restoreGraphicsState()
                    let file = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
                    try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(file))
                }
            }
        }
    }
}
