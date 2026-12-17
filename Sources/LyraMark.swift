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

    static func apply(to button: NSStatusBarButton, appearance: NSAppearance) {
        guard let icon = icon(for: appearance) else { return }
        NSApp.applicationIconImage = icon
        let menu = icon.copy() as! NSImage
        menu.size = NSSize(width: 21, height: 21)
        menu.isTemplate = false
        menu.accessibilityDescription = "Lyra"
        button.image = menu
    }
}
