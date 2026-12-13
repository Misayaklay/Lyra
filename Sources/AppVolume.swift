import AppKit
import CoreAudio

enum AudioTargets {
    static func property(_ id: AudioObjectID, _ selector: UInt32, _ data: UnsafeMutableRawPointer, _ bytes: Int) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size = UInt32(bytes)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, data) == noErr && size == bytes
    }
    static func string(_ id: AudioObjectID, _ selector: UInt32) -> String? {
        var value: Unmanaged<CFString>?
        guard property(id, selector, &value, MemoryLayout.size(ofValue: value)) else { return nil }
        return value?.takeRetainedValue() as String?
    }
    static func output() -> String? {
        var id: UInt32 = 0
        guard property(UInt32(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &id, 4) else { return nil }
        return string(id, kAudioDevicePropertyDeviceUID)
    }
    static func belongs(_ id: String, to app: String) -> Bool {
        !app.isEmpty && (id == app || id == app + ".helper" || id == app + ".Helper" || id.hasPrefix(app + ".helper.") || id.hasPrefix(app + ".Helper."))
    }
    @available(macOS 14.2, *)
    static func processes(_ app: String) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(UInt32(kAudioObjectSystemObject), &address, 0, nil, &bytes) == noErr, bytes > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(bytes)/4)
        guard AudioObjectGetPropertyData(UInt32(kAudioObjectSystemObject), &address, 0, nil, &bytes, &ids) == noErr else { return [] }
        return ids.prefix(Int(bytes)/4).filter { belongs(string($0, kAudioProcessPropertyBundleID) ?? "", to: app) }.sorted()
    }
}

@available(macOS 14.2, *)
private final class VolumeRoute {
    let ids: [AudioObjectID]
    let output: String
    let gain: OpaquePointer
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var proc: AudioDeviceIOProcID?
    init?(_ ids: [AudioObjectID], _ output: String, level: Int) {
        guard !ids.isEmpty, let pointer = FCGainNew(Float(level)/100) else { return nil }
        self.ids = ids
        self.output = output
        gain = pointer
    }
    func start() -> Bool {
        let desc = CATapDescription(stereoMixdownOfProcesses: ids)
        desc.name = "Lyra · 应用音量"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        guard AudioHardwareCreateProcessTap(desc, &tap) == noErr else { return false }
        var format = AudioStreamBasicDescription()
        guard AudioTargets.property(tap, kAudioTapPropertyFormat, &format, MemoryLayout<AudioStreamBasicDescription>.size),
              format.mFormatID == kAudioFormatLinearPCM, format.mChannelsPerFrame == 2,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBytesPerFrame == 8 else { return false }
        let config: [String:Any] = [
            kAudioAggregateDeviceNameKey: desc.name,
            kAudioAggregateDeviceUIDKey: "local.fuci.mix." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output, kAudioSubDeviceInputChannelsKey: 0]],
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate) == noErr,
              FCInstall(aggregate, gain, &proc) == noErr,
              let proc, AudioDeviceStart(aggregate, proc) == noErr else { return false }
        return true
    }
    deinit {
        if let proc {
            AudioDeviceStop(aggregate, proc)
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        FCGainFree(gain)
    }
}

@available(macOS 14.2, *)
private final class Mixer {
    static let shared = Mixer()
    private var routes: [String:VolumeRoute] = [:]
    private var levels: [String:Int] = [:]
    private var watch: DispatchSourceTimer?
    func apply(_ app: String, _ level: Int) -> Bool {
        if level == 100 {
            routes[app] = nil
            levels[app] = nil
            return true
        }
        let ids = AudioTargets.processes(app)
        guard !ids.isEmpty, let output = AudioTargets.output() else { return false }
        if let route = routes[app], route.ids == ids && route.output == output {
            FCGainSet(route.gain, Float(level)/100)
        } else {
            routes[app] = nil
            guard let route = VolumeRoute(ids, output, level: level), route.start() else { return false }
            routes[app] = route
            AppVolumes.queue.asyncAfter(deadline: .now()+2) { [weak route] in
                guard let route, self.routes[app] === route, FCGainStatus(route.gain) != 1 else { return }
                self.stop(app, failed: true)
            }
        }
        levels[app] = level
        if watch == nil {
            let t = DispatchSource.makeTimerSource(queue: AppVolumes.queue)
            t.schedule(deadline: .now()+1, repeating: 1)
            t.setEventHandler { [weak self] in self?.check() }
            watch = t
            t.resume()
        }
        return true
    }
    private func stop(_ app: String, failed: Bool) {
        routes[app] = nil
        levels[app] = nil
        DispatchQueue.main.async { AppVolumes.shared.reset(app, failed: failed) }
    }
    private func check() {
        for app in Array(routes.keys) {
            guard let route = routes[app], let level = levels[app] else { continue }
            let ids = AudioTargets.processes(app)
            if ids.isEmpty || route.output != AudioTargets.output() || FCGainStatus(route.gain) < 0 {
                stop(app, failed: FCGainStatus(route.gain) < 0)
            } else if route.ids != ids {
                AppVolumes.queue.async {
                    guard self.levels[app] == level else { return }
                    if !self.apply(app, level) { self.stop(app, failed: true) }
                }
            }
        }
        if routes.isEmpty { watch?.cancel(); watch = nil }
    }
}

final class AppVolumes {
    static let shared = AppVolumes()
    static let queue = DispatchQueue(label: "local.fuci.volume", qos: .userInitiated)
    static let music = "com.apple.Music"
    private var levels: [String:Int] = [:]
    private var previous: [String:Int] = [:]
    private var revisions: [String:Int] = [:]
    private var pending = Set<String>()
    private let views = NSHashTable<VolumeBar>.weakObjects()
    private var reading = false
    private var lastRead = Date.distantPast
    var live = true
    func attach(_ view: VolumeBar) { views.add(view) }
    func level(_ id: String) -> Int? {
        if id == Self.music && live { return levels[id] }
        return levels[id] ?? 100
    }
    func refresh(_ id: String, error: Bool = false) {
        for view in views.allObjects where view.app == id { view.refresh(error: error) }
    }
    func reset(_ id: String, failed: Bool) {
        guard !pending.contains(id) else { return }
        levels[id] = nil
        refresh(id, error: failed)
    }
    func readMusic() {
        let id = Self.music
        guard live, !reading, !pending.contains(id), Date().timeIntervalSince(lastRead) > 1.2,
              views.allObjects.contains(where: { $0.app == id && $0.window?.isVisible == true && !$0.isHiddenOrHasHiddenAncestor })
              else { return }
        lastRead = Date()
        reading = true
        let version = revisions[id]
        Self.queue.async {
            let data = PlayerBridge.run(Bundle.main.executablePath, ["--transport","volume"])
            let level = data.flatMap { String(data: $0, encoding: .utf8) }.flatMap { Int($0) }
            DispatchQueue.main.async {
                self.reading = false
                guard self.revisions[id] == version else { return }
                self.levels[id] = level
                self.refresh(id, error: level == nil)
            }
        }
    }
    func mute(_ app: String) {
        guard let value = level(app) else { return }
        if value > 0 { previous[app] = value }
        set(app, value == 0 ? (previous[app] ?? 50) : 0)
    }
    func set(_ app: String, _ value: Int) {
        guard !app.isEmpty else { return }
        let level = min(100, max(0, value))
        levels[app] = level
        revisions[app,default: 0] += 1
        refresh(app)
        guard live, !pending.contains(app) else { return }
        pending.insert(app)
        submit(app)
    }
    private func submit(_ app: String) {
        guard let level = levels[app] else { return }
        let revision = revisions[app]
        Self.queue.async {
            let success: Bool
            if app == Self.music {
                success = PlayerBridge.run(Bundle.main.executablePath, ["--transport","set-volume",String(level)]) != nil
            } else if #available(macOS 14.2, *) {
                success = Mixer.shared.apply(app, level)
                if !success { _ = Mixer.shared.apply(app, 100) }
            } else { success = false }
            DispatchQueue.main.async {
                if self.revisions[app] != revision { self.submit(app); return }
                self.pending.remove(app)
                if !success { self.reset(app, failed: true) }
            }
        }
    }
}

final class VolumeBar: NSView {
    let speaker = NSButton()
    let slider = NSSlider()
    private let number = NSTextField(labelWithString: "")
    private(set) var app = ""
    private var errorToken = 0
    override init(frame: NSRect) {
        super.init(frame: frame)
        speaker.frame = NSRect(x: 0, y: 0, width: 25, height: 24)
        speaker.isBordered = false
        speaker.title = ""
        speaker.imagePosition = .imageOnly
        speaker.target = self
        speaker.action = #selector(mute)
        addSubview(speaker)
        slider.frame = NSRect(x: 30, y: 2, width: frame.width - 74, height: 20)
        slider.controlSize = .small
        slider.minValue = 0
        slider.maxValue = 100
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(change)
        addSubview(slider)
        number.frame = NSRect(x: frame.width - 43, y: 3, width: 43, height: 17)
        number.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        number.alignment = .right
        number.textColor = .secondaryLabelColor
        addSubview(number)
        AppVolumes.shared.attach(self)
    }
    required init?(coder: NSCoder) { nil }
    func bind(_ source: CardSource?) {
        app = source?.bundle ?? ""
        let hint = (source?.name ?? "") + (app == AppVolumes.music ? " · 播放器音量" : " · 整个应用的音量，100% 恢复原声")
        slider.setAccessibilityLabel(hint)
        slider.toolTip = hint
        refresh()
    }
    func refresh(error: Bool = false) {
        errorToken += 1
        let level = AppVolumes.shared.level(app)
        let value = level ?? 0
        var enabled = !app.isEmpty && level != nil
        if #unavailable(macOS 14.2) { enabled = enabled && app == AppVolumes.music }
        slider.isEnabled = enabled
        speaker.isEnabled = enabled
        slider.integerValue = value
        let name = value == 0 ? "speaker.slash.fill" : "speaker.wave." + (value < 34 ? "1" : value < 67 ? "2" : "3") + ".fill"
        speaker.image = NSImage(systemSymbolName: name, accessibilityDescription: value == 0 ? "恢复音量" : "静音")
        speaker.toolTip = value == 0 ? "恢复音量" : "静音"
        number.stringValue = enabled ? "\(value)%" : "—"
        number.toolTip = nil
        if error {
            let token = errorToken
            number.stringValue = "不可用"
            number.toolTip = app == AppVolumes.music ? "请检查控制「音乐」的自动化权限" : "请检查系统音频录制权限，确认应用正在播放且使用默认立体声输出"
            DispatchQueue.main.asyncAfter(deadline: .now()+4) { [weak self] in
                if self?.errorToken == token { self?.refresh() }
            }
        }
    }
    @objc private func change() { AppVolumes.shared.set(app, Int(slider.doubleValue.rounded())) }
    @objc private func mute() { AppVolumes.shared.mute(app) }
}
