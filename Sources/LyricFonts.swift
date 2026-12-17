import AppKit
import CoreText
import CryptoKit

enum LyricFonts {
    static let key = "lyricFontName"
    static let formats = ["ttf","otf","ttc","otc","dfont"]
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Lyra/Fonts", isDirectory: true)
    static var selected: String {
        get { prefs.string(forKey: key) ?? "" }
        set { prefs.set(newValue, forKey: key) }
    }
    private static var imported: [String:String] = {
        var faces: [String:String] = [:]
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if formats.contains(file.pathExtension.lowercased()) { faces.merge(register(file)) { old,_ in old } }
        }
        return faces
    }()

    static func font(_ size: CGFloat) -> NSFont {
        let name = selected
        if !name.isEmpty {
            _ = imported
            if let f = NSFont(name: name, size: size) { return f }
        }
        return .systemFont(ofSize: size, weight: .semibold)
    }

    private static func register(_ file: URL) -> [String:String] {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else { return [:] }
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        var faces: [String:String] = [:]
        for d in descriptors {
            if let name = CTFontDescriptorCopyAttribute(d,kCTFontNameAttribute) as? String,
               !name.hasPrefix("."), let f = NSFont(name: name, size: 16), f.fontName == name { faces[name] = f.displayName ?? name }
        }
        return faces
    }

    static func add(_ url: URL, folder: URL = directory) throws -> String {
        let ext = url.pathExtension.lowercased()
        guard formats.contains(ext), url.isFileURL,
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= 128*1024*1024
        else { throw CocoaError(.fileReadCorruptFile) }
        let data = try Data(contentsOf: url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x",$0) }.joined()
        let file = folder.appendingPathComponent(hash+"."+ext)
        try FileManager.default.createDirectory(at: folder,withIntermediateDirectories: true)
        _ = imported
        let new = !FileManager.default.fileExists(atPath: file.path)
        if new { try data.write(to: file, options: .atomic) }
        let faces = register(file)
        guard let name = faces.keys.sorted().first else {
            if new { try? FileManager.default.removeItem(at: file) }
            throw CocoaError(.fileReadCorruptFile)
        }
        imported.merge(faces) { _,fresh in fresh }
        return name
    }

    static func populate(_ popup: NSPopUpButton) {
        popup.autoenablesItems = false
        popup.removeAllItems()
        func add(_ label: String, _ name: String) {
            let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
            item.representedObject = name
            popup.menu?.addItem(item)
        }
        add("系统默认", "")
        let custom = imported
        if !custom.isEmpty {
            popup.menu?.addItem(.separator())
            for (id,label) in custom.sorted(by: { $0.value.localizedStandardCompare($1.value) == .orderedAscending }) {
                add("已导入 · "+label,id)
            }
        }
        popup.menu?.addItem(.separator())
        let styles = [
            ("宋体", ["STSong", "SongtiSC-Regular", "STSongti-SC-Regular"]),
            ("楷书", ["STKaiti", "KaitiSC-Regular", "STKaitiSC-Regular"]),
            ("圆体", ["YuantiSC-Regular", "STYuanti-SC-Regular", "HiraMaruProN-W4"]),
            ("手写", ["HanziPenSC-W3", "HannotateSC-W5", "WawatiSC-Regular"]),
            ("英文花体", ["SnellRoundhand", "Apple-Chancery"]),
            ("等宽", ["Menlo-Regular", "Monaco"])
        ]
        var seen = Set(custom.keys)
        for (style, choices) in styles {
            if let font = choices.lazy.compactMap({ NSFont(name: $0, size: 16) }).first,
               seen.insert(font.fontName).inserted {
                add(style + " · " + (font.familyName ?? font.fontName), font.fontName)
            }
        }
        let name = selected
        if !name.isEmpty && !seen.contains(name), let font = NSFont(name: name, size: 16) {
            add("当前 · " + (font.displayName ?? name), name)
        }
        popup.selectItem(at: popup.itemArray.firstIndex { $0.representedObject as? String == name } ?? 0)
    }
}
