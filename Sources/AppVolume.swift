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
    // WebKit XPC services share bundle IDs across unrelated host apps.
    // Resolve the optional system symbol at runtime and skip unknown owners.
    private typealias ResponsiblePID = @convention(c) (pid_t) -> pid_t
    private static let responsiblePID: ResponsiblePID? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                 "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsiblePID.self)
    }()

    static func audioBundle(_ id: String, owner: () -> String?) -> String? {
        guard id == "com.apple.WebKit.GPU" || id == "com.apple.WebKit.WebContent" else { return id }
        guard let host = owner(), !host.isEmpty, !host.hasPrefix("com.apple.WebKit.") else { return nil }
        return host
    }

    @available(macOS 14.2, *)
    private static func audioBundle(for process: AudioObjectID) -> String? {
        let id = string(process, kAudioProcessPropertyBundleID) ?? ""
        if id.isEmpty {
            var pid: pid_t = 0
            guard property(process, kAudioProcessPropertyPID, &pid, 4), pid > 1,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular
            else { return nil }
            return app.bundleIdentifier
        }
        return audioBundle(id) {
            var pid: pid_t = 0
            guard property(process, kAudioProcessPropertyPID, &pid, 4), pid > 0,
                  let host = responsiblePID?(pid), host > 1, host != pid else { return nil }
            return NSRunningApplication(processIdentifier: host)?.bundleIdentifier
        }
    }

    @available(macOS 14.2, *)
    private static func processIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(UInt32(kAudioObjectSystemObject), &address, 0, nil, &bytes) == noErr, bytes > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(bytes)/4)
        guard AudioObjectGetPropertyData(UInt32(kAudioObjectSystemObject), &address, 0, nil, &bytes, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(bytes)/4))
    }
    struct Snapshot {
        var registered = Set<String>()
        var playing = Set<String>()
    }

    // Snapshot only when the menu opens. A short utterance may already be over.
    @available(macOS 14.2, *)
    static func snapshot(_ running: [String]) -> Snapshot {
        var result = Snapshot()
        let known = Set(running)
        for process in processIDs() {
            guard let id = audioBundle(for: process),
                  let app = known.contains(id) ? id : running.first(where: { belongs(id, to: $0) }) else { continue }
            result.registered.insert(app)
            if isOutputRunning(process) { result.playing.insert(app) }
        }
        return result
    }
    @available(macOS 14.2, *)
    static func activeApps(_ running: [String]) -> Set<String> { snapshot(running).playing }

    @available(macOS 14.2, *)
    static func isOutputRunning(_ process: AudioObjectID) -> Bool {
        var output: UInt32 = 0
        return property(process, kAudioProcessPropertyIsRunningOutput, &output, 4) && output != 0
    }

    @available(macOS 14.2, *)
    static func processes(_ app: String) -> [AudioObjectID] {
        processIDs().filter { belongs(audioBundle(for: $0) ?? "", to: app) }.sorted()
    }
}

@available(macOS 14.2, *)
private final class VolumeRoute {
    let ids: [AudioObjectID]
    let output: String
    let gain: OpaquePointer
    var waitingSince: TimeInterval?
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
    func apply(_ app: String, _ level: Int, rescan: Bool = false) -> Bool {
        if level == 100 {
            routes[app] = nil
            levels[app] = nil
            return true
        }
        // The watchdog checks process and output changes independently of key repeat.
        if !rescan, let route = routes[app], FCGainStatus(route.gain) >= 0 {
            FCGainSet(route.gain, Float(level)/100)
            levels[app] = level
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
            } else if route.ids == ids {
                // A silent app can have a valid tap with no buffers yet.
                if FCGainStatus(route.gain) == 0 && ids.contains(where: AudioTargets.isOutputRunning) {
                    let now = ProcessInfo.processInfo.systemUptime
                    if let start = route.waitingSince {
                        if now - start >= 2 { stop(app, failed: true) }
                    } else { route.waitingSince = now }
                } else { route.waitingSince = nil }
            } else {
                AppVolumes.queue.async {
                    guard self.levels[app] == level else { return }
                    if !self.apply(app, level, rescan: true) { self.stop(app, failed: true) }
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
    private var feedback: [String:(Int?) -> Void] = [:]
    private var waiting: [VolumeCommand] = []
    private var reading = false
    private var musicWrittenAt = -Double.infinity
    var musicRequest: (Int?) -> Int? = MusicVolume.request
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
    func adjust(_ app: String, _ command: VolumeCommand, feedback report: @escaping (Int?) -> Void) {
        feedback[app] = report
        if app == Self.music && live && !pending.contains(app) &&
           (levels[app] == nil || ProcessInfo.processInfo.systemUptime - musicWrittenAt > 0.45) {
            waiting.append(command)
            readMusic()
            return
        }
        applyCommands(app,[command])
    }
    private func applyCommands(_ app: String, _ commands: [VolumeCommand]) {
        guard var value = level(app) else { feedback.removeValue(forKey:app)?(nil); return }
        for key in commands {
            switch key {
            case .up: value = min(100,value + 5)
            case .down: value = max(0,value - 5)
            case .mute:
                if value > 0 { previous[app] = value; value = 0 }
                else { value = previous[app] ?? 50 }
            }
        }
        if level(app) == value {
            feedback[app]?(value)
            if !pending.contains(app) { feedback[app] = nil }
            return
        }
        set(app,value,fromKey:true)
        // Report the requested level now. Only issue a correction if the write fails.
        feedback[app]?(value)
        if !live { feedback[app] = nil }
    }
    func readMusic() {
        let id = Self.music
        guard live, !reading, !pending.contains(id), !waiting.isEmpty || (Date().timeIntervalSince(lastRead) > 1.2 &&
              views.allObjects.contains(where: { $0.app == id && $0.window?.isVisible == true && !$0.isHiddenOrHasHiddenAncestor }))
              else { return }
        lastRead = Date()
        reading = true
        let version = revisions[id]
        MusicVolume.queue.async {
            let level = self.musicRequest(nil)
            DispatchQueue.main.async {
                self.reading = false
                guard self.revisions[id] == version else {
                    if !self.waiting.isEmpty { self.readMusic() }
                    return
                }
                self.levels[id] = level
                self.refresh(id, error: level == nil)
                if !self.waiting.isEmpty {
                    let commands = self.waiting
                    self.waiting.removeAll()
                    self.applyCommands(id,commands)
                }
            }
        }
    }
    func mute(_ app: String) {
        guard let value = level(app) else { return }
        if value > 0 { previous[app] = value }
        set(app, value == 0 ? (previous[app] ?? 50) : 0)
    }
    func set(_ app: String, _ value: Int, fromKey: Bool = false) {
        if !fromKey {
            feedback[app] = nil
            if app == Self.music { waiting.removeAll() }
        }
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
        let queue = app == Self.music ? MusicVolume.queue : Self.queue
        queue.async {
            let success: Bool
            if app == Self.music {
                success = self.musicRequest(level) != nil
            } else if #available(macOS 14.2, *) {
                success = Mixer.shared.apply(app, level)
                if !success { _ = Mixer.shared.apply(app, 100) }
            } else { success = false }
            DispatchQueue.main.async {
                if self.revisions[app] != revision { self.submit(app); return }
                self.pending.remove(app)
                let report = self.feedback.removeValue(forKey:app)
                if !success {
                    self.reset(app, failed: true)
                    report?(nil)
                } else if app == Self.music {
                    self.musicWrittenAt = ProcessInfo.processInfo.systemUptime
                }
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
