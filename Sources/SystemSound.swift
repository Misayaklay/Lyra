import AppKit
import CoreAudio
import IOBluetooth

enum SystemSound {
    struct Device: Equatable {
        let id: AudioObjectID
        let name: String
        let symbol: String
        let battery: String?
    }
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let key = kAudioHardwarePropertyDefaultOutputDevice
    static func number(_ id: AudioObjectID, _ selector: UInt32, output: Bool = false) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: output ? kAudioDevicePropertyScopeOutput : kAudioObjectPropertyScopeGlobal, mElement: 0)
        var value: UInt32 = 0, size: UInt32 = 4
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : 0
    }
    static var current: AudioObjectID { number(system, key) }
    static var outputName: String { AudioTargets.string(current, kAudioObjectPropertyName) ?? "声音输出" }

    static func charge(_ name: String) -> String? {
        let matches = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() && $0.name == name }
        guard matches.count == 1, let device = matches.first else { return nil }
        var parts = [String]()
        for (label, field) in [("左","Left"), ("右","Right"), ("盒","Case")] {
            let selector = "batteryPercent" + field
            guard device.responds(to: NSSelectorFromString(selector)),
                  let percent = device.value(forKey: selector) as? NSNumber,
                  (1...100).contains(percent.intValue) else { continue }
            parts.append("\(label) \(percent)%")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "    ")
    }

    static func devices(_ selected: AudioObjectID) -> [Device] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size >= 4 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(size)/4)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size)/4).compactMap { id in
            guard number(id, kAudioDevicePropertyDeviceIsAlive) == 1,
                  number(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, output: true) == 1,
                  let name = AudioTargets.string(id, kAudioObjectPropertyName), name != "Lyra · 应用音量" else { return nil }
            var icon = "hifispeaker.2"
            var battery: String?
            switch number(id, kAudioDevicePropertyTransportType) {
            case kAudioDeviceTransportTypeBuiltIn: icon = "laptopcomputer"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
                icon = "headphones"
                if name.lowercased().contains("airpods") {
                    icon = name.lowercased().contains("pro") ? "airpodspro" : "airpods"
                    if selected == id { battery = charge(name) }
                }
            case kAudioDeviceTransportTypeAirPlay: icon = "airplayaudio"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: icon = "display"
            default: break
            }
            return Device(id: id, name: name, symbol: icon, battery: battery)
        }
    }

    static func select(_ device: Device) -> Bool {
        var id = device.id
        guard AudioTargets.string(id, kAudioObjectPropertyName) == device.name,
              number(id, kAudioDevicePropertyDeviceIsAlive) == 1 else { return false }
        var address = AudioObjectPropertyAddress(mSelector: key, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        return AudioObjectSetPropertyData(system, &address, 0, nil, 4, &id) == noErr
    }
}

private final class DeviceList: NSView {
    override var isFlipped: Bool { true }
}

final class SoundStrip: NSView {
    static let height: CGFloat = 36
    private let output = NSButton()
    private let label = NSTextField(labelWithString: "正在播放")
    private let scroll = NSScrollView()
    private let rows = DeviceList()
    private var nextRead = Date.distantPast
    private var devices = [SystemSound.Device]()
    private var accessory: AccessoryAudio.Snapshot?
    private var request: (token: UUID, tracking: Bool?, conversation: Bool?)?
    private var unconfirmed = false
    private var selected: UInt32 = 0
    private(set) var expanded = false
    private(set) var extra: CGFloat = 0
    private var monitor: HeadphoneControls.Monitor?
    private var modeState: HeadphoneControls.State?
    private var showDetails = true
    private var pending: HeadphoneControls.Mode?
    private var failure = false
    private var revision = 0
    var resize: (() -> Void)?
    init() {
        super.init(frame: NSRect(x: 0, y: 180, width: 328, height: Self.height))
        autoresizingMask = [.minYMargin]
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.frame = NSRect(x: 14, y: 8, width: 72, height: 19)
        addSubview(label)
        output.frame = NSRect(x: 88, y: 3, width: 226, height: 30)
        output.isBordered = false
        output.imagePosition = .imageRight
        output.alignment = .right
        output.font = .systemFont(ofSize: 12, weight: .medium)
        output.cell?.lineBreakMode = .byTruncatingMiddle
        output.target = self
        output.action = #selector(toggle)
        addSubview(output)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = rows
        scroll.isHidden = true
        addSubview(scroll)
        refresh(force: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggle() {
        showDetails = true
        pending = nil
        failure = false
        revision += 1
        expanded.toggle()
        refresh(force: true)
    }
    func expand() { if !expanded { toggle() } }
    func collapse() { if expanded { toggle() } }

    func refresh(force: Bool = false) {
        guard force || (Date() >= nextRead && NSEvent.pressedMouseButtons == 0) else { return }
        nextRead = Date().addingTimeInterval(1)
        let id = SystemSound.current
        let name = AudioTargets.string(id, kAudioObjectPropertyName) ?? "声音输出"
        var list = expanded ? SystemSound.devices(id) : []
        if let index = list.firstIndex(where: { $0.id == id }) { list.insert(list.remove(at: index), at: 0) }
        let changed = selected != id
        if changed { showDetails = true; pending = nil; failure = false; revision += 1 }
        let activeHeadset = list.first.map { $0.id == id && ["headphones","airpods","airpodspro"].contains($0.symbol) } ?? false
        let live = activeHeadset && showDetails ? HeadphoneControls.read(id) : nil
        if activeHeadset && showDetails { ConversationLink.shared.start() }
        let features = activeHeadset && showDetails ? AccessoryAudio.Snapshot.read(id) : nil
        if changed || features == nil { request = nil; unconfirmed = false }
        if let request, let features {
            if let tracking = request.tracking, features.spatial == (tracking ? .tracked : .fixed) { self.request = nil }
            if let value = request.conversation, features.conversation == value { self.request = nil }
        }
        if features == nil { monitor = nil }
        else if monitor?.id != id {
            monitor = HeadphoneControls.Monitor(id:id) { [weak self] in
                guard let self, self.expanded, self.selected == id, self.showDetails else { return }
                self.refresh(force:true)
            }
        }
        if let pending, live?.value == pending.rawValue { self.pending = nil; failure = false }
        guard force || changed || devices != list || modeState != live || accessory != features || output.title != (expanded ? "返回播放" : name + "  ") else { return }
        if modeState != live { failure = false }
        if accessory != features { unconfirmed = false }
        accessory = features
        modeState = live
        selected = id
        devices = list
        output.title = expanded ? "返回播放" : name + "  "
        output.image = NSImage(systemSymbolName: expanded ? "chevron.left" : "chevron.down", accessibilityDescription: nil)
        output.imagePosition = expanded ? .imageLeft : .imageRight
        output.frame.size.width = expanded ? 72 : 226
        output.toolTip = expanded ? "返回正在播放" : name + " · 声音输出"
        output.setAccessibilityLabel(output.toolTip)
        label.stringValue = expanded ? "声音" : "正在播放"
        rows.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 0
        if expanded {
            divider(y)
            caption("输出", 16, y+8)
            y += 29
        }
        for (index, device) in list.enumerated() {
            let active = device.id == id
            let adjustable = active && ["headphones","airpods","airpodspro"].contains(device.symbol)
            let h: CGFloat = device.battery == nil ? 33 : 45
            let bg = NSView(frame: NSRect(x: 8, y: y, width: 312, height: h))
            bg.wantsLayer = true
            bg.layer?.cornerRadius = 10

            let icon = NSImageView(frame: NSRect(x: 7, y: h/2-13, width: 26, height: 26))
            icon.image = NSImage(systemSymbolName: device.symbol, accessibilityDescription: nil)
            icon.wantsLayer = true
            icon.layer?.cornerRadius = 13
            icon.layer?.backgroundColor = (active ? NSColor.systemBlue : NSColor.labelColor.withAlphaComponent(0.09)).cgColor
            icon.contentTintColor = active ? .white : .secondaryLabelColor
            bg.addSubview(icon)
            let title = NSTextField(labelWithString: device.name)
            title.frame = NSRect(x: 41, y: h-24, width: 236, height: 19)
            title.lineBreakMode = .byTruncatingMiddle
            title.font = .systemFont(ofSize: 13, weight: active ? .semibold : .regular)
            bg.addSubview(title)
            if let battery = device.battery {
                let detail = NSTextField(labelWithString: battery)
                detail.font = .systemFont(ofSize: 11)
                detail.textColor = .secondaryLabelColor
                detail.frame = NSRect(x: 41, y: 3, width: 240, height: 16)
                bg.addSubview(detail)
            }
            if active {
                let symbol = adjustable ? (showDetails ? "chevron.up" : "chevron.down") : "checkmark"
                let check = NSImageView(frame: NSRect(x: 282, y: h/2-9, width: 18, height: 18))
                check.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                check.contentTintColor = .secondaryLabelColor
                bg.addSubview(check)
            }
            let button = NSButton(title: "", target: self, action: #selector(choose(_:)))
            button.frame = bg.bounds
            button.isBordered = false
            button.tag = index
            button.toolTip = adjustable ? "展开或收起耳机调节" : device.name
            button.setAccessibilityLabel(device.name + (active ? "，当前输出" : ""))
            bg.addSubview(button)
            rows.addSubview(bg)
            y += h + 2
            if adjustable && showDetails { addControls(&y) }
        }
        if expanded && list.isEmpty {
            let empty = NSTextField(labelWithString: "暂无可用输出设备")
            empty.frame = NSRect(x: 16, y: 6, width: 290, height: 20)
            rows.addSubview(empty)
            y = 32
        }
        let space = (window?.frame.maxY ?? 800) - (window?.screen?.visibleFrame.minY ?? 0) - Self.height - 12
        extra = min(y, max(160,min(610,space)))
        scroll.isHidden = !expanded
        scroll.frame = NSRect(x: 0, y: 0, width: 328, height: extra)
        rows.frame = NSRect(x: 0, y: 0, width: 328, height: y)
        label.setFrameOrigin(NSPoint(x: 14, y: extra+8))
        output.setFrameOrigin(NSPoint(x: expanded ? 242 : 88, y: extra+3))
        if changed || !expanded { rows.scroll(.zero) }
        resize?()
    }

    @objc private func choose(_ button: NSButton) {
        guard devices.indices.contains(button.tag) else { return }
        let target = devices[button.tag]
        if target.id == selected && ["headphones","airpods","airpodspro"].contains(target.symbol) {
            showDetails.toggle()
        } else if target.id != SystemSound.current && !SystemSound.select(target) { NSSound.beep() }
        refresh(force: true)
    }

    private func divider(_ y: CGFloat) {
        let line = NSBox(frame: NSRect(x: 15, y: y, width: 298, height: 1))
        line.boxType = .separator
        rows.addSubview(line)
    }
    private func caption(_ text: String, _ x: CGFloat, _ y: CGFloat) {
        let label = NSTextField(labelWithString: text)
        label.frame = NSRect(x: x, y: y, width: 208, height: 17)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        rows.addSubview(label)
    }
    private func addControls(_ y: inout CGFloat) {
        divider(y)
        let background = NSView(frame: .zero)
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        rows.addSubview(background)
        let start = y
        caption("聆听模式", 16, y+9)
        y += 31
        if let state = modeState {
            for mode in state.modes {
                let chosen = state.value == mode.rawValue
                let icon = NSImageView(frame:NSRect(x:48,y:y+4,width:20,height:20))
                let symbol = mode == .adaptive ? "sparkles" : mode == .transparency ? "sun.max" : "waveform"
                icon.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
                icon.contentTintColor = .secondaryLabelColor
                rows.addSubview(icon)
                if chosen {
                    let check = NSImageView(frame:NSRect(x:19,y:y+5,width:17,height:17))
                    check.image = NSImage(systemSymbolName:"checkmark", accessibilityDescription:nil)
                    check.contentTintColor = .labelColor
                    rows.addSubview(check)
                }
                let row = NSButton(title:"", target:self, action:#selector(changeMode(_:)))
                row.frame = NSRect(x:9,y:y,width:310,height:28)
                row.identifier = NSUserInterfaceItemIdentifier("mode")
                row.tag = Int(mode.rawValue)
                row.isBordered = false
                row.isEnabled = state.writable && pending == nil
                row.setAccessibilityLabel(mode.title + (chosen ? " 已选" : ""))
                let text = NSTextField(labelWithString:mode.title + (pending == mode ? " …" : ""))
                text.font = .systemFont(ofSize:13, weight:.medium)
                text.frame = NSRect(x:78,y:y+5,width:228,height:19)
                rows.addSubview(text)
                rows.addSubview(row)
                y += 28
            }
            if failure || !state.writable || state.value == 1 {
                caption(failure ? "切换未确认，请重试" : (!state.writable ? "当前设备只支持读取" : "聆听模式已关闭"),16,y+3)
                y += 23
            }
        } else {
            caption("此设备暂不支持后台调节",16,y)
            y += 22
        }
        y += 7
        if let a = accessory {
            feature("空间音频", value:a.spatial?.rawValue, choices:["固定","头部追踪"],
                    enabled:a.canTrack && a.spatial != .off, tag:0, y:&y)
            feature("对话感知", value:a.conversation.map { $0 ? "打开" : "关闭" },
                    choices:["关闭","打开"], enabled:a.canConverse, tag:1, y:&y)
            if unconfirmed { caption("未收到设备确认",16,y+2); y += 24 }
        }
        background.frame = NSRect(x:0,y:start,width:328,height:y-start)
        divider(y)
    }

    private func feature(_ name:String, value:String?, choices:[String], enabled:Bool, tag:Int, y:inout CGFloat) {
        divider(y)
        caption(name,16,y+11)
        if enabled, let value, let index = choices.firstIndex(of:value) {
            let control = NSSegmentedControl(labels:choices,trackingMode:.selectOne,target:self,action:#selector(changeFeature(_:)))
            control.tag = tag
            control.selectedSegment = index
            control.isEnabled = request == nil
            control.frame = NSRect(x:143,y:y+6,width:169,height:26)
            control.setAccessibilityLabel(name)
            rows.addSubview(control)
        } else {
            let status = NSTextField(labelWithString:value.map { $0 + " · 只读" } ?? "暂不可用")
            status.frame = NSRect(x:145,y:y+10,width:166,height:19)
            status.font = .systemFont(ofSize:12)
            status.textColor = .secondaryLabelColor
            status.alignment = .right
            status.toolTip = tag == 0 ? "取决于当前播放内容和系统开放的空间音频接口" : "需要耳机提供对话感知状态"
            rows.addSubview(status)
        }
        y += 38
    }

    @objc private func changeFeature(_ sender:NSSegmentedControl) {
        guard request == nil, selected == SystemSound.current, let a = accessory,
              (0...1).contains(sender.selectedSegment) else { return }
        let value = sender.selectedSegment == 1
        let spatial = sender.tag == 0
        guard spatial ? a.canTrack && a.spatial != (value ? .tracked : .fixed) : a.canConverse && a.conversation != value else { return }
        let token = UUID()
        let tracking = spatial ? value : nil
        let conversation = spatial ? nil : value
        request = (token,tracking,conversation)
        unconfirmed = false
        let sent = AccessoryAudio.set(selected,tracking:tracking,conversation:conversation)
        refresh(force:true)
        DispatchQueue.main.asyncAfter(deadline:.now() + (sent ? 2 : 0)) { [weak self] in
            guard let self, self.request?.token == token else { return }
            self.refresh(force:true)
            guard self.request?.token == token else { return }
            self.request = nil
            self.unconfirmed = true
            self.refresh(force:true)
        }
    }

    @objc private func changeMode(_ sender: NSButton) {
        guard pending == nil, let mode = HeadphoneControls.Mode(rawValue:UInt32(sender.tag)),
              let state = modeState, state.value != mode.rawValue, state.modes.contains(mode),
              selected == SystemSound.current else { return }
        let id = selected
        revision += 1
        let token = revision
        pending = mode
        failure = false
        refresh(force:true)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let sent = HeadphoneControls.set(mode,on:id)
            DispatchQueue.main.asyncAfter(deadline:.now() + (sent ? 1.5 : 0)) { [weak self] in
                guard let self, self.revision == token, self.pending == mode else { return }
                self.pending = nil
                self.failure = HeadphoneControls.read(id)?.value != mode.rawValue
                self.refresh(force:true)
            }
        }
    }
}
