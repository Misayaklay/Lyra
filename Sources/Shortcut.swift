import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    let code: UInt32
    let flags: UInt32
    let name: String
    static let standard = KeyCombo(code: UInt32(kVK_ANSI_L), flags: UInt32(controlKey | optionKey), name: "L")
    static let fallback = KeyCombo(code: UInt32(kVK_ANSI_L), flags: UInt32(controlKey | optionKey | cmdKey), name: "L")
    private static let functionKeys = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                                       kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]
    var label: String { Self.prefix(flags) + name }
    static func prefix(_ flags: UInt32) -> String {
        var prefix = ""
        if flags & UInt32(controlKey) != 0 { prefix += "⌃" }
        if flags & UInt32(optionKey) != 0 { prefix += "⌥" }
        if flags & UInt32(shiftKey) != 0 { prefix += "⇧" }
        if flags & UInt32(cmdKey) != 0 { prefix += "⌘" }
        return prefix
    }

    #if MISAYA
    var cocoaFlags: UInt {
        var value: NSEvent.ModifierFlags = []
        if flags & UInt32(controlKey) != 0 { value.insert(.control) }
        if flags & UInt32(optionKey) != 0 { value.insert(.option) }
        if flags & UInt32(shiftKey) != 0 { value.insert(.shift) }
        if flags & UInt32(cmdKey) != 0 { value.insert(.command) }
        return value.rawValue
    }
    #endif

    var valid: Bool {
        guard code < 128, !name.isEmpty, code != UInt32(kVK_Escape) else { return false }
        let allowed = UInt32(controlKey | optionKey | cmdKey | shiftKey)
        return flags & ~allowed == 0 && (flags & UInt32(controlKey | optionKey | cmdKey) != 0 ||
            Self.functionKeys.contains(Int(code)))
    }

    static func modifiers(_ event: NSEvent) -> UInt32 {
        var flags: UInt32 = 0
        if event.modifierFlags.contains(.control) { flags |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { flags |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { flags |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    static func capture(_ event: NSEvent) -> KeyCombo? {
        let code = Int(event.keyCode)
        let flags = modifiers(event)
        let symbols = [kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                       kVK_ForwardDelete: "⌦", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
                       kVK_Home: "↖", kVK_End: "↘", kVK_ANSI_KeypadEnter: "⌤"]
        let name: String
        if let n = functionKeys.firstIndex(of: code) { name = "F\(n + 1)" }
        else if let symbol = symbols[code] { name = symbol }
        else {
            guard let text = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
                  text.count == 1, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            name = text.uppercased()
        }
        return KeyCombo(code: UInt32(code), flags: flags, name: name)
    }
}

enum SettingsGesture: Int, CaseIterable {
    case command, option, shift, commandOption, commandShift, optionShift, disabled
    // Keep raw values 0...6 compatible with previous preferences.
    case control, controlCommand, controlOption, controlShift, controlCommandOption,
         controlCommandShift, controlOptionShift, commandOptionShift, all
    static let presets: [Self] = [.control, .command, .disabled]
    static var current: Self { Self(rawValue: prefs.integer(forKey: "settingsGesture")) ?? .command }
    static let mask: NSEvent.ModifierFlags = [.control,.option,.shift,.command]
    var modifiers: NSEvent.ModifierFlags {
        let choices: [NSEvent.ModifierFlags] = [.command,.option,.shift,[.command,.option],
            [.command,.shift],[.option,.shift],[],.control,[.control,.command],[.control,.option],
            [.control,.shift],[.control,.command,.option],[.control,.command,.shift],
            [.control,.option,.shift],[.command,.option,.shift],Self.mask]
        return choices[rawValue]
    }
    var label: String {
        if self == .disabled { return "关闭右键入口" }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols
            .compactMap { modifiers.contains($0.0) ? $0.1 : nil }.joined() + " + 右键"
    }
    func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
        self != .disabled && flags.intersection(Self.mask) == modifiers
    }
    static func edit() {
        let window = ShortcutEditor(shortcut: nil)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: window)
        window.close()
    }
}

final class Shortcut {
    static let lockBinding = (key: "lockShortcut", title: "锁定或解锁歌词的快捷键")
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    let forSettings: Bool
    private static var nextSignature: UInt32 = 0x4C790000
    private let signature: OSType
    let customTitle: String?
    let preference: String
    var optional: Bool { forSettings || customTitle != nil }
    private let defaults: UserDefaults
    private let action: () -> Void
    private var activeID: UInt32 = 0
    private(set) var current: KeyCombo?
    private weak var editor: ShortcutEditor?
    var label: String { current?.label ?? "" }

    init(defaults: UserDefaults = .standard, forSettings: Bool = false,
         custom: (key: String, title: String)? = nil, action: @escaping () -> Void) {
        if custom != nil {
            Self.nextSignature &+= 1
            signature = Self.nextSignature
        } else { signature = forSettings ? 0x46754373 : 0x46754369 }
        customTitle = custom?.title
        preference = custom?.key ?? (forSettings ? "settingsShortcut" : "toggleShortcut")
        self.forSettings = forSettings
        self.defaults = defaults
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            let shortcut = Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue()
            guard result == noErr, id.signature == shortcut.signature, id.id == shortcut.activeID else {
                return OSStatus(eventNotHandledErr)
            }
            if let editor = NSApp.modalWindow as? ShortcutEditor { if editor.isKeyWindow { editor.record(shortcut.current) } }
            else { shortcut.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return }
        let saved = defaults.data(forKey: preference).flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) }
        let candidates: [KeyCombo?] = optional ? [saved] : [saved, .standard, .fallback]
        for combo in candidates.compactMap({ $0 }) {
            if register(combo) { break }
        }
    }

    // Reserve the new combination before releasing the old one.
    private func register(_ combo: KeyCombo) -> Bool {
        guard handler != nil, combo.valid else { return false }
        if combo.code == current?.code && combo.flags == current?.flags { return true }
        let id = EventHotKeyID(signature: signature, id: activeID &+ 1)
        var replacement: EventHotKeyRef?
        guard RegisterEventHotKey(combo.code, combo.flags, id, GetApplicationEventTarget(),
                                  OptionBits(kEventHotKeyExclusive), &replacement) == noErr,
              let replacement else { return false }
        if let key { UnregisterEventHotKey(key) }
        key = replacement
        activeID = id.id
        current = combo
        return true
    }

    func save(_ combo: KeyCombo) -> Bool {
        guard let data = try? JSONEncoder().encode(combo), register(combo) else { return false }
        defaults.set(data, forKey: preference)
        return true
    }

    func clearOptionalKey() {
        guard optional else { return }
        if let key { UnregisterEventHotKey(key) }
        key = nil
        current = nil
        defaults.removeObject(forKey: preference)
    }

    func edit() {
        guard editor == nil else { return }
        let window = ShortcutEditor(shortcut: self)
        editor = window
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: window)
        window.close()
        editor = nil
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}

// Capture input only in this focused window. No global keyboard monitoring.
final class ShortcutEditor: NSPanel {
    private weak var shortcut: Shortcut?
    private let display = NSTextField(labelWithString: "请按下新的组合键")
    private let hint = NSTextField(labelWithString: "")
    private let saveButton = NSButton()
    private var pending: KeyCombo?

    private let gestureMode: Bool
    private(set) var gesture: SettingsGesture?
    private var heldGesture: NSEvent.ModifierFlags = []

    init(shortcut: Shortcut?) {
        gestureMode = shortcut == nil
        self.shortcut = shortcut
        super.init(contentRect: NSRect(x: 0, y: 0, width: 410, height: 208),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = gestureMode ? "在歌词上打开设置" : shortcut?.customTitle ?? (shortcut?.forSettings == true ? "打开或关闭设置的快捷键" : "显示或隐藏歌词的快捷键")
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .modalPanel
        let current = NSTextField(labelWithString: "当前快捷键    " + (gestureMode ? SettingsGesture.current.label : shortcut?.current?.label ?? "未设置"))
        current.frame = NSRect(x: 23, y: 165, width: 365, height: 20)
        current.textColor = .secondaryLabelColor
        contentView?.addSubview(current)
        let box = NSBox(frame: NSRect(x: 22, y: 99, width: 366, height: 57))
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        contentView?.addSubview(box)
        display.alignment = .center
        display.font = .systemFont(ofSize: 17, weight: .medium)
        display.frame = NSRect(x: 27, y: 115, width: 356, height: 25)
        contentView?.addSubview(display)
        hint.frame = NSRect(x: 20, y: 68, width: 370, height: 21)
        hint.alignment = .center
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.stringValue = "使用 ⌘、⌥ 或 ⌃ 搭配其他键，也可单独使用 F1–F20。"
        contentView?.addSubview(hint)
        func button(_ control: NSButton, _ title: String, _ x: CGFloat, _ width: CGFloat, _ action: Selector) {
            control.title = title
            control.bezelStyle = .rounded
            control.frame = NSRect(x: x, y: 15, width: width, height: 32)
            control.target = self
            control.action = action
            contentView?.addSubview(control)
        }
        button(NSButton(), gestureMode ? "关闭入口" : shortcut?.optional == true ? "清除快捷键" : "恢复默认", 15, 103, #selector(reset))
        button(NSButton(), "取消", 220, 82, #selector(cancel))
        button(saveButton, "保存", 304, 90, #selector(commit))
        saveButton.keyEquivalent = "\r"
        saveButton.isEnabled = false
        if gestureMode {
            display.stringValue = "… + 右键"
            hint.stringValue = "只需按住 ⌃、⌥、⇧、⌘ 中的一个或多个，无需点击右键。"
        }
    }

    private var held: UInt32 = 0
    override func resignKey() {
        heldGesture = []
        if pending == nil && held != 0 { preview(0) }
        held = 0
        super.resignKey()
    }

    private func preview(_ flags: UInt32) {
        pending = nil
        saveButton.isEnabled = false
        display.stringValue = flags == 0 ? "请按下新的组合键" : KeyCombo.prefix(flags)
        display.font = .systemFont(ofSize: flags == 0 ? 17 : 23, weight: .medium)
        hint.textColor = .secondaryLabelColor
        hint.stringValue = flags == 0 ? "使用 ⌘、⌥ 或 ⌃ 搭配其他键，也可单独使用 F1–F20。" : "继续按下主键，按 Esc 取消。"
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .flagsChanged {
            if gestureMode {
                let next = event.modifierFlags.intersection(SettingsGesture.mask)
                if !next.subtracting(heldGesture).isEmpty,
                   let match = SettingsGesture.allCases.first(where: { $0.matches(next) }) {
                    gesture = match
                    display.stringValue = match.label
                    display.font = .systemFont(ofSize: 21, weight: .medium)
                    saveButton.isEnabled = true
                    hint.stringValue = "右键已固定，按回车保存，按 Esc 取消。"
                }
                heldGesture = next
                super.sendEvent(event)
                return
            }
            let next = KeyCombo.modifiers(event)
            // Releasing part of a completed chord must not erase the candidate.
            if next != held && (pending == nil || next & ~held != 0) { preview(next) }
            held = next
            super.sendEvent(event)
            return
        }
        guard event.type == .keyDown else { super.sendEvent(event); return }
        guard !event.isARepeat else { return }
        if event.keyCode == kVK_Escape { cancel(); return }
        if event.keyCode == kVK_Return && event.modifierFlags.intersection([.control, .command, .option, .shift]).isEmpty {
            commit()
            return
        }
        record(KeyCombo.capture(event))
    }

    func record(_ combo: KeyCombo?) {
        guard !gestureMode else { return }
        if let combo { held = combo.flags }
        pending = combo?.valid == true ? combo : nil
        saveButton.isEnabled = pending != nil
        display.stringValue = combo?.label ?? "请重新按键"
        display.font = .systemFont(ofSize: combo == nil ? 17 : 23, weight: .medium)
        hint.textColor = pending == nil ? .systemRed : .secondaryLabelColor
        hint.stringValue = pending == nil ? "请搭配 ⌘、⌥ 或 ⌃ 使用，避免影响正常输入。" : "按回车保存，按 Esc 取消，或继续按键修改。"
    }
    @objc private func reset() {
        if gestureMode {
            prefs.set(SettingsGesture.disabled.rawValue, forKey: "settingsGesture")
            NSApp.stopModal(withCode: .OK)
        } else if shortcut?.optional == true {
            shortcut?.clearOptionalKey()
            NSApp.stopModal(withCode: .OK)
        } else { record(.standard) }
    }
    @objc private func cancel() { NSApp.stopModal(withCode: .cancel) }
    override func close() {
        if NSApp.modalWindow === self { cancel() }
        super.close()
    }
    @objc private func commit() {
        if gestureMode {
            guard let gesture else { return }
            prefs.set(gesture.rawValue, forKey: "settingsGesture")
            NSApp.stopModal(withCode: .OK)
            return
        }
        guard let pending else { return }
        if pending.flags == UInt32(controlKey), let number = VolumeRouting.codes.firstIndex(of: Int(pending.code)),
           (prefs.dictionary(forKey: "volumeControlNumbers") as? [String:Int])?.values.contains(number) == true {
            hint.textColor = .systemRed
            hint.stringValue = "该编号已用于分应用媒体键，请换一组。"
            return
        }
        #if MISAYA
        if LumaUsesKey(Int32(pending.code), pending.cocoaFlags) {
            hint.textColor = .systemRed
            hint.stringValue = "该组合键已用于 Luma 屏幕或键盘背光。"
            return
        }
        #endif
        if shortcut?.save(pending) == true {
            NSApp.stopModal(withCode: .OK)
        } else {
            hint.textColor = .systemRed
            hint.stringValue = "此组合键已占用或不可用，原快捷键已保留。请换一组。"
        }
    }
}
