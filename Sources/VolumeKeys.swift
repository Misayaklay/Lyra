import AppKit
import Carbon.HIToolbox

enum VolumeCommand: Int, CaseIterable {
    // NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN, NX_KEYTYPE_MUTE
    case up = 0, down = 1, mute = 7
    var label: String {
        switch self {
        case .up: return "调高音量"
        case .down: return "调低音量"
        case .mute: return "静音或恢复"
        }
    }
}

enum PlayerKey: Int, CaseIterable {
    case toggle = 16, previous = 18, next = 17
    case up = 0, down = 1, mute = 7

    init?(systemCode: Int) {
        // Apple keyboards also send NX_KEYTYPE_FAST / REWIND for the skip keys.
        switch systemCode {
        case 19: self = .next
        case 20: self = .previous
        default: self.init(rawValue: systemCode)
        }
    }

    var transport: Transport? {
        switch self {
        case .toggle: return .toggle
        case .previous: return .previous
        case .next: return .next
        case .up, .down, .mute: return nil
        }
    }

    var label: String {
        switch self {
        case .toggle: return "播放或暂停"
        case .previous: return "上一首"
        case .next: return "下一首"
        case .up, .down, .mute: return VolumeCommand(rawValue: rawValue)!.label
        }
    }
}

struct VolumeRouting {
    static let flags: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    static let numbers = [1,2,3,4,5,6,7,8,9,0]
    static let codes = [kVK_ANSI_0,kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,
                        kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
    static func label(_ number: Int) -> String { "⌃" + String(number) + " + 媒体键" }
    private(set) var bindings: [String:Int] = [:]
    private var held: [PlayerKey:String] = [:]
    private var pressed: [Int] = []
    var next: Int? { Self.numbers.first { !bindings.values.contains($0) } }

    init(_ saved: [String:Int]) {
        for (app,number) in saved.sorted(by: { $0.key < $1.key }) { _ = bind(app,number) }
    }
    mutating func bind(_ app: String, _ number: Int?) -> Bool {
        guard !app.isEmpty else { return false }
        if let number {
            guard Self.numbers.contains(number),
                  !bindings.contains(where: { $0.key != app && $0.value == number }) else { return false }
        }
        bindings[app] = number
        return true
    }
    mutating func resetHeld() { pressed.removeAll(); held.removeAll() }

    // Only claim a bound Control + number. Never interpret text or keyboard layout.
    mutating func digit(code: Int, down: Bool, repeating: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        guard let n = Self.codes.firstIndex(of:code) else { return false }
        if !down {
            guard let index = pressed.firstIndex(of:n) else { return false }
            pressed.remove(at:index)
            return true
        }
        if repeating { return pressed.contains(n) }
        pressed.removeAll { $0 == n }
        guard flags.intersection(Self.flags) == .control, bindings.values.contains(n) else { return false }
        pressed.append(n)
        return true
    }
    mutating func consume(event: NSEvent, fire: (String,PlayerKey) -> Void) -> Bool {
        guard event.type == .systemDefined, event.subtype.rawValue == 8 else { return false }
        return consume(data:event.data1, flags:event.modifierFlags, fire:fire)
    }
    // Keep ownership through key-up even when the modifier is released first.
    mutating func consume(data: Int, flags: NSEvent.ModifierFlags,
                          fire: (String,PlayerKey) -> Void) -> Bool {
        guard let key = PlayerKey(systemCode: (data >> 16) & 0xffff) else { return false }
        switch (data >> 8) & 255 {
        case 0x0b: return held.removeValue(forKey: key) != nil
        case 0x0a:
            let number = flags.intersection(Self.flags) == .control ? pressed.last : nil
            if data & 1 != 0 {
                guard let app = held[key] else { return false }
                if (key == .up || key == .down) && number != nil && bindings[app] == number { fire(app,key) }
                return true
            }
            held[key] = nil
            guard let number, let app = bindings.first(where: { $0.value == number })?.key else { return false }
            held[key] = app
            fire(app,key)
            return true
        default: return false
        }
    }
}

final class VolumeKeys: NSObject {
    private let defaults: UserDefaults
    private let live: Bool
    private var routing: VolumeRouting
    private var shortcuts: [String:[PlayerKey:Shortcut]] = [:]
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?
    private let hud = VolumeFeedback()
    private var sequence = 0
    private static let preference = "volumeControlNumbers"
    private static let custom = "volumeKeyboardApps"
    private func name(_ id: String) -> String {
        switch id {
        case AppVolumes.music: return "Apple Music"
        case NetEaseMedia.bundleID: return "网易云音乐"
        default: return CardSource.system(bundle:id,item:"").name
        }
    }

    init(defaults: UserDefaults = .standard, live: Bool = true) {
        self.live = live
        self.defaults = defaults
        routing = VolumeRouting(defaults.dictionary(forKey: Self.preference) as? [String:Int] ?? [:])
        super.init()
        for app in defaults.stringArray(forKey: Self.custom) ?? [] {
            for key in PlayerKey.allCases where defaults.data(forKey: preference(app,key)) != nil {
                _ = shortcut(app,key)
            }
        }
        updateTap()
    }
    private func preference(_ app: String, _ key: PlayerKey) -> String {
        "volumeKey.\(key.rawValue).\(app)"
    }
    private func shortcut(_ app: String, _ key: PlayerKey) -> Shortcut {
        if let existing = shortcuts[app]?[key] { return existing }
        let value = Shortcut(defaults: defaults, custom: (preference(app,key), name(app) + " · " + key.label)) { [weak self] in
            self?.perform(app,key)
        }
        shortcuts[app, default: [:]][key] = value
        return value
    }
    private func perform(_ app: String, _ command: PlayerKey) {
        guard NSApp.modalWindow == nil else { return }
        sequence &+= 1
        let token = sequence
        let label = name(app)
        if NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty {
            hud.show(label,"未运行")
            return
        }
        if let transport = command.transport {
            PlayerBridge.queue.async { [weak self] in
                let result = PlayerBridge.sendShortcut(transport, app: app)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.sequence == token else { return }
                    self.hud.show(label, result ?? command.label)
                }
            }
            return
        }
        guard let volume = VolumeCommand(rawValue: command.rawValue) else { return }
        AppVolumes.shared.adjust(app, volume) { [weak self] level in
            guard self?.sequence == token else { return }
            self?.hud.show(label, level.map { $0 == 0 ? "静音" : "\($0)%" } ?? "音量不可用")
        }
    }
    private func stopTap() {
        routing.resetHeld()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }
    deinit { retry?.invalidate(); stopTap() }

    private func updateTap() {
        guard live else { return }
        retry?.invalidate()
        retry = nil
        guard !routing.bindings.isEmpty else { stopTap(); return }
        if let tap, AXIsProcessTrusted(), CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) { return }
        stopTap()
        if AXIsProcessTrusted(), let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
            place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: (CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue) |
                (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue),
            callback: { _, type, event, context in
                let pass = Unmanaged.passUnretained(event)
                guard let context else { return pass }
                let owner = Unmanaged<VolumeKeys>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.routing.resetHeld()
                    if let tap = owner.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return pass
                }
                if NSApp.modalWindow is ShortcutEditor {
                    owner.routing.resetHeld()
                    return pass
                }
                if type == .keyDown || type == .keyUp {
                    let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
                    let taken = owner.routing.digit(code:code, down:type == .keyDown,
                        repeating:event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                        flags:NSEvent.ModifierFlags(rawValue:UInt(event.flags.rawValue)))
                    return taken ? nil : pass
                }
                guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
                      let e = NSEvent(cgEvent: event) else { return pass }
                let handled = owner.routing.consume(event:e) { app,key in
                    DispatchQueue.main.async { [weak owner] in owner?.perform(app,key) }
                }
                return handled ? nil : pass
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
           let runSource = CFMachPortCreateRunLoopSource(nil,port,0) {
            tap = port
            source = runSource
            CFRunLoopAddSource(CFRunLoopGetMain(),runSource,.commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
        } else {
            retry = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
                self?.updateTap()
            }
        }
    }

    private final class NumberChoices: NSSegmentedControl {
        var onChoose: ((Int) -> Void)?
        @objc func choose() {
            guard VolumeRouting.numbers.indices.contains(selectedSegment), isEnabled(forSegment: selectedSegment) else { return }
            onChoose?(VolumeRouting.numbers[selectedSegment])
        }
    }

    private final class ActionItem: NSMenuItem {
        var run: (() -> Void)?
        @objc func invoke() { run?() }
    }
    @discardableResult private func add(_ menu: NSMenu, _ title: String, checked: Bool = false,
                                         action: (() -> Void)? = nil) -> NSMenuItem {
        menu.autoenablesItems = false
        let item = ActionItem(title:title, action:#selector(ActionItem.invoke), keyEquivalent:"")
        item.target = item
        item.state = checked ? .on : .off
        item.run = action
        item.isEnabled = action != nil
        menu.addItem(item)
        return item
    }
    private func save(_ new: VolumeRouting) {
        routing = new
        routing.resetHeld()
        defaults.set(routing.bindings, forKey: Self.preference)
        guard live else { return }
        updateTap()
        if !routing.bindings.isEmpty && tap == nil { permission() }
        else { hud.show("系统媒体键",routing.bindings.isEmpty ? "已停用" : "已保存") }
    }
    private func permission() {
        let alert = NSAlert()
        alert.messageText = "启用组合媒体键"
        alert.informativeText = "请在「辅助功能」中允许 \(productName)。授权前媒体键仍由系统处理。按住 Control 和绑定的数字，再按播放、切歌或音量键。已绑定的 Control + 数字会被占用。\(productName) 不记录输入。也可直接使用普通快捷键。"
        alert.addButton(withTitle: "打开辅助功能")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    private func assign(_ number: Int?, to app: String) {
        var updated = routing
        if updated.bind(app,number) { save(updated) }
    }

    func menu(active: Set<String>, registered: Set<String> = [], running: Set<String> = [], into menu: NSMenu = NSMenu()) -> NSMenu {
        updateTap()
        if live && !routing.bindings.isEmpty && tap == nil {
            add(menu,"媒体键未生效 · 打开辅助功能…") { [weak self] in self?.permission() }
        }
        let saved = Set(routing.bindings.keys).union(defaults.stringArray(forKey:Self.custom) ?? [])
        let apps = active.union(saved).union(registered).union(running).subtracting(["", "local.fuci.lyrics"])
        if apps.isEmpty {
            add(menu,"暂无绑定 · 打开应用后再试")
            return menu
        }
        let names = Dictionary(uniqueKeysWithValues: apps.map { ($0,name($0)) })
        let groups = [("当前音频应用", active), ("已保存", saved), ("其他音频应用", registered),
                      ("其他运行中的应用", running)]
        var remaining = apps
        for (title, candidates) in groups {
            let ids = remaining.intersection(candidates)
            guard !ids.isEmpty else { continue }
            if remaining != apps { menu.addItem(.separator()) }
            remaining.subtract(ids)
            let destination: NSMenu
            if title == "其他运行中的应用" {
                let more = add(menu,title)
                more.isEnabled = true
                destination = NSMenu()
                more.submenu = destination
            } else {
                add(menu,title)
                destination = menu
            }
            for app in ids.sorted(by: { names[$0]!.localizedStandardCompare(names[$1]!) == .orderedAscending }) {
                appendBinding(app, names: names, to: destination)
            }
        }
        return menu
    }

    private func appendBinding(_ app: String, names: [String:String], to menu: NSMenu) {
        let current = routing.bindings[app]
        let label = current.map { "    " + VolumeRouting.label($0) } ?? ""
        let row = add(menu,names[app]! + label)
        row.isEnabled = true
        let sub = NSMenu()
        row.submenu = sub
        if current == nil, let free = routing.next {
            add(sub,"绑定 " + VolumeRouting.label(free)) { [weak self] in self?.assign(free,to:app) }
        }
        add(sub,"音量键可独立调节，播放与切歌需应用支持")
        add(sub,"绑定后会占用 ⌃ + 数字，请避开桌面快捷键")
        let group = add(sub,current == nil ? "选择编号" : "更改编号")
        let choices = NumberChoices(labels: VolumeRouting.numbers.map(String.init),trackingMode: .selectOne,
                                    target: nil,action: nil)
        choices.frame = NSRect(x: 0,y: 0,width: 310,height: 32)
        choices.target = choices
        choices.action = #selector(NumberChoices.choose)
        choices.setAccessibilityLabel(group.title)
        for (i,number) in VolumeRouting.numbers.enumerated() {
            choices.setWidth(28,forSegment:i)
            if let taken = routing.bindings.first(where: { $0.key != app && $0.value == number }) {
                choices.setEnabled(false,forSegment:i)
                choices.setToolTip(names[taken.key],forSegment:i)
            }
            if current == number { choices.selectedSegment = i }
        }
        choices.onChoose = { [weak self,weak sub] n in
            sub?.cancelTracking()
            self?.assign(n,to:app)
        }
        group.isEnabled = true
        group.view = choices
        if current != nil {
            add(sub,"解除编号绑定") { [weak self] in self?.assign(nil,to:app) }
        }
        sub.addItem(.separator())
        add(sub,"普通快捷键 · 无需辅助功能")
        for key in PlayerKey.allCases {
            if key == .up { sub.addItem(.separator()) }
            let label = shortcuts[app]?[key]?.current?.label ?? (defaults.data(forKey: preference(app,key)) == nil ? "未设置" : "已占用")
            add(sub,key.label + "    " + label + "…") { [weak self] in
                guard let self else { return }
                self.shortcut(app,key).edit()
                let ids = self.shortcuts.keys.filter { id in
                    PlayerKey.allCases.contains { self.defaults.data(forKey:self.preference(id,$0)) != nil }
                }
                self.defaults.set(Array(ids),forKey:Self.custom)
            }
        }
    }
}

private final class VolumeFeedback {
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?
    private let label = NSTextField(labelWithString: "")
    private func makePanel() -> NSPanel {
        let frame = NSRect(x:0,y:0,width:220,height:48)
        let hud = NSPanel(contentRect:frame, styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        label.font = .monospacedDigitSystemFont(ofSize: 15,weight: .semibold)
        label.alignment = .center
        label.autoresizingMask = [.width]
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.level = .statusBar
        hud.hidesOnDeactivate = false
        hud.ignoresMouseEvents = true
        hud.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        let bg = NSVisualEffectView(frame:frame)
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 16
        bg.layer?.masksToBounds = true
        label.frame = frame.insetBy(dx:12,dy:14)
        label.lineBreakMode = .byTruncatingMiddle
        bg.addSubview(label)
        hud.contentView = bg
        return hud
    }
    func show(_ name: String, _ value: String) {
        hide?.cancel()
        let hud = panel ?? makePanel()
        panel = hud
        label.stringValue = name + "    " + value
        let width = min(440,max(220,ceil(label.intrinsicContentSize.width) + 44))
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let frame = NSRect(x:screen.midX-width/2,y:screen.minY+60,width:width,height:48)
        if hud.frame != frame { hud.setFrame(frame, display:true) }
        if !hud.isVisible { hud.orderFrontRegardless() }
        let work = DispatchWorkItem { [weak hud] in hud?.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline:.now()+1,execute:work)
    }
}
