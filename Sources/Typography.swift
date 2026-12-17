import AppKit

enum LyricEffect: String, CaseIterable {
    case classic = "默认", glow = "柔光", outline = "描边", gradient = "渐变", karaoke = "跟唱"
}

enum GradientDirection: Int, CaseIterable {
    case right, downRight, down, downLeft, left, upLeft, up, upRight
    var symbol: String {
        ["arrow.right", "arrow.down.right", "arrow.down", "arrow.down.left",
         "arrow.left", "arrow.up.left", "arrow.up", "arrow.up.right"][rawValue]
    }
    var name: String { ["向右","右下","向下","左下","向左","左上","向上","右上"][rawValue] }

    // Work in a unit square so diagonal gradients cover both axes even on long lines.
    func draw(_ gradient: NSGradient, in rect: NSRect, context: CGContext) {
        let angle = CGFloat(rawValue) * .pi / 4
        let dx = cos(angle).rounded() / 2
        let dy = sin(angle).rounded() / 2 * (NSGraphicsContext.current?.isFlipped == true ? 1 : -1)
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: rect.width, y: rect.height)
        gradient.draw(from: NSPoint(x: -dx, y: -dy), to: NSPoint(x: dx, y: dy),
                      options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        context.restoreGState()
    }
}

struct LyricStyle: Equatable {
    static let presets: [(String, Int)] = [
        ("月白", 0xFFFFFF), ("杏黄", 0xFFDC85), ("珊瑚", 0xFF896C), ("樱粉", 0xFFA8D3),
        ("丁香", 0xC5ACFF), ("晴空", 0x80CDFF), ("薄荷", 0x76EBC4), ("墨黑", 0x171C2C)
    ]
    var rgb: Int = 0xFFFFFF
    var effect: LyricEffect = .classic

    var endRGB: Int?
    var direction: GradientDirection = .right
    var gradientEnd: NSColor {
        if let endRGB { return LyricStyle(rgb: endRGB).color }
        // Keep the original automatic accent for existing installations.
        let ink = color
        let hue = ink.saturationComponent < 0.1 ? 0.62 : (ink.hueComponent + 0.14).truncatingRemainder(dividingBy: 1)
        return NSColor(hue: hue, saturation: max(0.45, ink.saturationComponent), brightness: 1, alpha: 1)
            .usingColorSpace(.sRGB) ?? .white
    }
    var resolvedEndRGB: Int {
        var result = LyricStyle()
        result.setColor(gradientEnd)
        return result.rgb
    }

    static func load(from store: UserDefaults = .standard) -> Self {
        let color = store.object(forKey: "textRGB") as? Int ?? 0xFFFFFF
        return LyricStyle(rgb: color & 0xFFFFFF, effect: LyricEffect(rawValue: store.string(forKey: "textEffect") ?? "") ?? .classic,
                          endRGB: store.object(forKey: "gradientEndRGB") as? Int,
                          direction: GradientDirection(rawValue: store.integer(forKey: "gradientDirection")) ?? .right)
    }
    func save(to store: UserDefaults = .standard) {
        store.set(direction.rawValue, forKey: "gradientDirection")
        store.set(endRGB, forKey: "gradientEndRGB")
        store.set(rgb, forKey: "textRGB")
        store.set(effect.rawValue, forKey: "textEffect")
    }
    var color: NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    mutating func setColor(_ input: NSColor) {
        guard let c = input.usingColorSpace(.sRGB) else { return }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        rgb = (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
    }

    // Draw the same style for the desktop and the settings preview.
    func draw(_ line: String, font: NSFont, at origin: NSPoint, width: CGFloat,
              progress: CGFloat, rtl: Bool = false) {
        guard width > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let ink = color
        let dark = ink.brightnessComponent < 0.46
        let contrast: NSColor = dark ? .white : .black
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowColor = contrast.withAlphaComponent(dark ? 0.76 : 0.95)
        func paint(_ fill: NSColor, _ shade: NSShadow? = nil, offset: NSPoint = .zero) {
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fill]
            if let shade { attributes[.shadow] = shade }
            (line as NSString).draw(at: NSPoint(x: origin.x + offset.x, y: origin.y + offset.y), withAttributes: attributes)
        }
        switch effect {
        case .classic:
            paint(ink, shadow)
        case .glow:
            let glow = NSShadow()
            glow.shadowOffset = .zero
            glow.shadowBlurRadius = min(12, max(5, font.pointSize * 0.3))
            glow.shadowColor = ink.withAlphaComponent(0.98)
            paint(ink, glow)
            glow.shadowBlurRadius *= 0.55
            paint(ink, glow)
            paint(ink, shadow)
        case .outline:
            // Offset silhouettes avoid interior stroke seams in CJK glyphs.
            let radius = max(1.0, min(2.4, font.pointSize * 0.046))
            for i in 0..<8 {
                let angle = CGFloat(i) * .pi / 4
                paint(contrast.withAlphaComponent(0.87), offset: NSPoint(x: radius * cos(angle), y: radius * sin(angle)))
            }
            paint(ink)
        case .gradient:
            context.saveGState()
            defer { context.restoreGState() }
            shadow.set()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            paint(.white)
            context.setBlendMode(.sourceIn)
            if let gradient = NSGradient(starting: ink, ending: gradientEnd) {
                let height = (line as NSString).size(withAttributes: [.font: font]).height
                let region = NSRect(x: origin.x, y: origin.y + (height - font.pointSize) / 2,
                                    width: width, height: font.pointSize)
                direction.draw(gradient, in: region, context: context)
            }
            context.endTransparencyLayer()
        case .karaoke:
            paint(ink.withAlphaComponent(0.38), shadow)
            guard progress > 0 else { return }
            context.saveGState()
            defer { context.restoreGState() }
            let length = width * min(1, progress)
            let x = rtl ? origin.x + width - length : origin.x
            context.clip(to: NSRect(x: x, y: origin.y - 8, width: length, height: font.pointSize * 2 + 16))
            paint(ink, shadow)
        }
    }
}
