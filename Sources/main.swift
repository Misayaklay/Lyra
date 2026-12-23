import AppKit
import UniformTypeIdentifiers

if CommandLine.arguments.contains("--monitor") { Monitor.run(); exit(0) }

if CommandLine.arguments.dropFirst().first == "--transport" {
    exit(PlayerBridge.appleHelper(Array(CommandLine.arguments.dropFirst(2))) ? 0 : 1)
}

prefs.register(defaults: ["size": 28])

final class App: NSObject, NSApplicationDelegate {
    private var screenObserver: NSObjectProtocol?
    private var iconObservation: NSKeyValueObservation?
    private var status: NSStatusItem?
    private var panel: FloatingPanel!
    private let nowPlaying = NowPlayingPanel()
    private var appearance: AppearancePanel?
    private let reader = MusicReader()
    private let loginItem = LoginItem()
    private let sessions = MusicSessionReader()
    private var router = PlaybackRouter()
    private var neteaseOnline: Bool {
        prefs.object(forKey: "neteaseOnline") as? Bool ?? prefs.bool(forKey: "online")
    }
    private var playback = Playback()
    private var timeline = Timeline("")
    private var loading: Task<Void, Never>?
    private var watchingLyrics: Task<Void, Never>?
    private var follow = PanelFollow()
    private var platformOnline: Bool {
        prefs.object(forKey: "platformOnline") as? Bool ?? prefs.bool(forKey: "online")
    }
    private var panelEnabled: Bool { prefs.object(forKey: "panelLyrics") as? Bool ?? true }
    private var waitingForPlayback = false
    private var note = "正在连接「音乐」…" { didSet { refreshSources() } }
    private var source = "" {
        didSet {
            // The borderless panel has no visible title bar. Expose the source to VoiceOver.
            refreshSources()
            panel?.title = source.isEmpty ? "Lyra" : "Lyra · " + source
        }
    }
    private var shortcut: Shortcut?
    private var settingsKey: Shortcut?
    private var lockKey: Shortcut?
    private var volumeKeys: VolumeKeys?
    private var adjustment = 0
    private var offset: Int {
        get { adjustment }
        set {
            adjustment = max(-300, min(300, newValue))
            if let song = playback.song { prefs.set(adjustment, forKey: "offset." + song.key) }
        }
    }
    private var timer: Timer?
    private var asking = false
    private var lastError: Int?
    private var first = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        ConversationLink.shared.start()
        panel = FloatingPanel()
        panel.lyrics.options = { [weak self] in self?.openAppearance(at: NSEvent.mouseLocation) }
        #if !MISAYA
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status?.button?.image = LyraMark.menuIcon()
        iconObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { app, _ in
            if let icon = LyraMark.icon(for: app.effectiveAppearance) { app.applicationIconImage = icon }
        }
        #endif
        shortcut = Shortcut { [weak self] in self?.toggleVisibility() }
        settingsKey = Shortcut(forSettings: true) { [weak self] in
            guard NSApp.modalWindow == nil else { return }
            self?.openAppearance(at: NSEvent.mouseLocation)
        }
        lockKey = Shortcut(custom: Shortcut.lockBinding) { [weak self] in
            self?.performAction("locked")
        }
        volumeKeys = VolumeKeys()
        status?.button?.toolTip = "Lyra · 左键播放控制，右键歌词设置 · 显示或隐藏歌词 " + (shortcut?.label ?? "")
        nowPlaying.musicFallback = { [weak self] in self?.playback ?? Playback() }
        nowPlaying.command = { [weak self] command, player, song in
            PlayerBridge.queue.async {
                let failure = PlayerBridge.send(command, to: player, song: song)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.nowPlaying.accepts(player, song) else { return }
                    if let failure { self.nowPlaying.failed(player, failure) }
                }
            }
        }
        status?.button?.target = self
        status?.button?.action = #selector(statusClick(_:))
        status?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.panel.restorePosition() }
        panel.orderFrontRegardless()
        reader.update = { [weak self] state in self?.receive(state) }
        sessions.update = reader.update
        reader.start()
        sessions.start()
        tick()
    }

    func applicationDidResignActive(_ notification: Notification) {
        if nowPlaying.isVisible { nowPlaying.dismiss() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        timer?.invalidate()
        panel?.orderOut(nil)
        ConversationLink.shared.stop()
        shortcut = nil
        settingsKey = nil
        lockKey = nil
        volumeKeys = nil
        reader.stop()
        sessions.stop()
        watchingLyrics?.cancel()
        loading?.cancel()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    private func receive(_ event: Playback) {
        let state = router.receive(event)
        let changed = state.player != playback.player || state.song != playback.song || state.error != lastError || first
        first = false
        lastError = state.error
        playback = state
        if changed { load() }
        else if state.playing && waitingForPlayback && !asking { load() }
        tick()
    }
    private func load(bypassCache: Bool = false) {
        adjustment = playback.song.map { prefs.integer(forKey: "offset." + $0.key) } ?? 0
        loading?.cancel()
        watchingLyrics?.cancel()
        waitingForPlayback = false
        follow = PanelFollow()
        timeline = Timeline("")
        source = ""
        guard let song = playback.song else {
            switch playback.error {
            case -1743, -1744: note = "请在「隐私与安全性 → 自动化」中允许 \(productName) 访问「音乐」"
            case nil, -1728, -600: note = "请在支持的音乐播放器中播放歌曲"
            case let code?: note = "暂时无法读取「音乐」(\(code))，正在重试"
            }
            return
        }
        if playback.player == .netease {
            loadNetEase(song, bypassCache: bypassCache)
            return
        }
        if let provider = PlatformLyrics(playback.player) {
            loadPlatform(provider, song, bypassCache: bypassCache)
            return
        }
        if playback.player != .apple {
            loadFallback(song, bypassCache: bypassCache)
            return
        }
        note = "正在读取 Apple Music 同步歌词…"
        watchingLyrics = Task { @MainActor [weak self] in
            var lastID: Int64 = 0
            var pass = 0
            while !Task.isCancelled {
                let match = await AppleLyrics.lookup(song, after: lastID)
                guard !Task.isCancelled, let self, self.playback.song == song else { return }
                if let apple = match.timeline {
                    self.loading?.cancel()
                    self.waitingForPlayback = false
                    self.timeline = apple
                    self.source = AppleLyrics.source
                    self.tick()
                    return
                }
                lastID = match.lastID
                // Allow Music a short interval to finish loading a newly selected song.
                if pass == 1 {
                    self.loadFallback(song, bypassCache: bypassCache)
                    self.tick()
                }
                pass += 1
                let seconds = pass == 1 ? 0.65 : (pass < 4 ? 1.5 : 4.0)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    private func loadPlatform(_ provider: PlatformLyrics, _ song: Song, bypassCache: Bool) {
        let player = playback.player
        if let local = try? Library.read(Library.file(song, local: true)) {
            timeline = local
            source = "本地 LRC"
            return
        }
        note = "正在读取" + player.rawValue + "歌词…"
        if provider.usesPanel {
            guard panelEnabled && AXIsProcessTrusted() else {
                loadFallback(song, bypassCache: bypassCache)
                return
            }
            watchingLyrics = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    let line = await Task.detached(priority: .utility) { PanelLyrics.line(player) }.value
                    guard !Task.isCancelled, let self, self.playback.player == player, self.playback.song == song else { return }
                    let hadLine = self.follow.line != nil
                    if self.follow.receive(line, at: self.playback.seconds()) {
                        self.loadFallback(song, bypassCache: bypassCache)
                    }
                    self.tick()
                    if hadLine != (self.follow.line != nil) { self.refreshSources() }
                    let delay: UInt64 = self.playback.playing && self.follow.misses < 3 ? 350_000_000 : 1_800_000_000
                    try? await Task.sleep(nanoseconds: delay)
                }
            }
            return
        }
        let url = provider.file(song)
        if !bypassCache, let cached = try? Library.read(url) {
            timeline = cached
            source = player.rawValue + "缓存"
            return
        }
        guard platformOnline else {
            loadFallback(song, bypassCache: bypassCache)
            return
        }
        loading = Task { @MainActor [weak self] in
            do {
                let raw = try await provider.online(song)
                guard !Task.isCancelled, let self, self.playback.player == player, self.playback.song == song else { return }
                self.timeline = Timeline(raw)
                self.source = player.rawValue
                self.tick()
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? raw.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                guard !Task.isCancelled, let self, self.playback.player == player, self.playback.song == song else { return }
                self.loadFallback(song, bypassCache: bypassCache)
                self.tick()
            }
        }
    }

    private func loadNetEase(_ song: Song, bypassCache: Bool) {
        if let local = try? Library.read(Library.file(song, local: true)) {
            timeline = local
            source = "本地 LRC"
            return
        }
        let url = NetEaseLyrics.file(song)
        if !bypassCache, let cached = try? Library.read(url) {
            timeline = cached
            source = "网易云音乐缓存"
            return
        }
        guard neteaseOnline else {
            loadFallback(song, bypassCache: bypassCache)
            return
        }
        note = "正在匹配网易云音乐歌词…"
        loading = Task { @MainActor [weak self] in
            do {
                let raw = try await NetEaseLyrics.online(song)
                guard !Task.isCancelled, let self, self.playback.player == .netease,
                      self.playback.song == song else { return }
                self.timeline = Timeline(raw)
                self.source = NetEaseLyrics.source
                self.tick()
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? raw.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                guard !Task.isCancelled, let self, self.playback.player == .netease,
                      self.playback.song == song else { return }
                self.loadFallback(song, bypassCache: bypassCache)
                self.tick()
            }
        }
    }

    private func loadFallback(_ song: Song, bypassCache: Bool) {
        if let local = try? Library.read(Library.file(song, local: true)) {
            timeline = local
            source = "本地 LRC"
            return
        }
        if !bypassCache, let cached = try? Library.read(Library.file(song, local: false)) {
            timeline = cached
            source = "LRCLIB 缓存"
            return
        }
        if prefs.object(forKey: "online") == nil && !asking && playback.playing {
            asking = true
            let alert = NSAlert()
            alert.messageText = "允许 \(productName) 在线匹配歌词吗？"
            alert.informativeText = "网易云、QQ 音乐和酷狗曲目会向各自平台查询歌词。没有播放器同步歌词或本地歌词时，将把歌名和歌手发送给 LRCLIB。可随时在菜单里更改。"
            alert.addButton(withTitle: "在线匹配")
            alert.addButton(withTitle: "只用本地")
            NSApp.activate(ignoringOtherApps: true)
            let allowed = alert.runModal() == .alertFirstButtonReturn
            if prefs.object(forKey: "neteaseOnline") == nil { prefs.set(allowed, forKey: "neteaseOnline") }
            prefs.set(allowed, forKey: "online")
            asking = false
            if !Task.isCancelled && playback.song == song { load() }
            return
        }
        guard prefs.bool(forKey: "online") else {
            waitingForPlayback = prefs.object(forKey: "online") == nil
            note = waitingForPlayback ? "开始播放后可匹配歌词" : "本地模式 · 从菜单导入 LRC 歌词"
            return
        }
        note = "正在匹配 LRCLIB 歌词…"
        loading = Task { @MainActor [weak self] in
            do {
                let raw = try await Library.online(song)
                guard !Task.isCancelled, let self else { return }
                self.timeline = Timeline(raw)
                self.source = "LRCLIB"
                self.tick()
                try? Library.save(raw, for: song, local: false)
            } catch {
                guard !Task.isCancelled, let self else { return }
                switch error {
                case LyricsError.instrumental: self.note = "纯音乐"
                case LyricsError.noMatch: self.note = "没有匹配的同步歌词 · 可从菜单导入 LRC"
                default: self.note = "无法连接歌词服务 · 可在菜单里重新匹配"
                }
            }
        }
    }
    private func tick() {
        timer?.invalidate()
        timer = nil
        guard panel.isVisible else { return }
        let time = playback.seconds() + Double(offset) / 10
        let cue = timeline.cue(at: time, duration: playback.song?.duration ?? 0)
        panel.lyrics.transition(to: follow.line ?? cue.text, progress: follow.line == nil ? cue.progress : follow.progress(at: playback.seconds()))
        let delay: Double
        if panel.lyrics.fading || (playback.playing && panel.lyrics.animatingProgress) {
            delay = 1.0 / 30
        } else if playback.playing, follow.line == nil, let next = timeline.nextChange(after: time) {
            delay = max(0.01, (next - time) / max(playback.speed, 0.01))
        } else { return }
        let wake = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.tick() }
        wake.tolerance = min(0.01, delay / 10)
        timer = wake
        RunLoop.main.add(wake, forMode: .common)
    }

    private func show() {
        panel.orderFrontRegardless()
        tick()
    }

    private func toggleVisibility() {
        if panel.isVisible { panel.orderOut(nil); timer?.invalidate(); timer = nil } else { show() }
        appearance?.updateVisibility()
    }

    @objc private func statusClick(_ sender: NSStatusBarButton) {
        let point = sender.window?.convertPoint(toScreen: sender.convert(NSPoint(x: sender.bounds.midX, y: sender.bounds.maxY), to: nil))
        let anchor = point ?? NSEvent.mouseLocation
        if NSApp.currentEvent?.type == .rightMouseUp {
            openAppearance(at: anchor)
        } else if nowPlaying.isVisible {
            nowPlaying.dismiss()
        } else {
            appearance?.dismiss()
            nowPlaying.settings = { [weak self] in self?.openAppearance(at: anchor) }
            nowPlaying.present(playback, near: anchor)
        }
    }

    private func openAppearance(at point: NSPoint) {
        if nowPlaying.isVisible { nowPlaying.dismiss() }
        if let appearance, appearance.isVisible { appearance.dismiss(); return }
        let editor = AppearancePanel(overlay: panel, shortcut: shortcut?.label ?? "",
                                     settings: { [weak self] in self?.settingsMenu() ?? NSMenu() },
                                     shortcuts: { [weak self] in self?.shortcutsMenu() ?? NSMenu() },
                                     performAction: { [weak self] in self?.performAction($0) })
        appearance = editor
        editor.present(near: point)
        refreshSources()
    }

    private func refreshSources() {
        guard let appearance, appearance.isVisible else { return }
        let displayed = follow.line == nil ? source : playback.player.rawValue + "歌词面板"
        var hint: String?
        if NetEaseMedia.executable == nil { hint = "第三方播放器需要 media-control" }
        else if PlatformLyrics(playback.player)?.usesPanel == true && panelEnabled && follow.line == nil {
            hint = AXIsProcessTrusted() ? "请打开同步歌词面板" : "需要辅助功能权限"
        }
        var enabled = Set<String>()
        if platformOnline { enabled.insert("platformOnline") }
        if panelEnabled { enabled.insert("panelLyrics") }
        if neteaseOnline { enabled.insert("neteaseOnline") }
        if prefs.bool(forKey: "online") { enabled.insert("online") }
        appearance.updateSources(player: playback.song == nil ? nil : playback.player.rawValue,
                                 status: displayed.isEmpty ? note : "歌词来自 " + displayed,
                                 hint: hint, enabled: enabled)
    }

    private func settingsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult
        func item(_ title: String, _ key: String, checked: Bool = false, enabled: Bool = true, into parent: NSMenu? = nil) -> NSMenuItem {
            menuItem(title, key, checked: checked, enabled: enabled, into: parent ?? menu)
        }
        if playback.error == -1743 || playback.error == -1744 {
            item("打开自动化权限设置…", "permission")
        }
        let settings = menu
        item("锁定歌词位置", "locked", checked: prefs.bool(forKey: "locked"), into: settings)
        item("移回屏幕底部", "center", into: settings)
        item("允许网页脚本后备控制", "controlBrowserTabs", checked: prefs.bool(forKey: "controlBrowserTabs"), into: settings)
        item("允许弹出 Edge 媒体面板", "allowEdgeMediaPanel", checked: prefs.bool(forKey:"allowEdgeMediaPanel"), into: settings)
        settings.addItem(.separator())
        if playback.song != nil {
            if source != AppleLyrics.source {
                if playback.player == .apple {
                    item("在「音乐」中打开歌词面板可载入官方歌词", "", enabled: false, into: settings)
                }
                item("重新匹配歌词", "refresh", into: settings)
                item("为本曲导入 LRC…", "import", into: settings)
                if source == "本地 LRC" { item("移除本曲导入的副本…", "remove", into: settings) }
            }
            let timing = NSMenu()
            let text = offset == 0 ? "本曲时间校准" : String(format: "本曲歌词%@ %.1f 秒", offset > 0 ? "提前" : "延后", abs(Double(offset)) / 10)
            item(text, "timing", into: settings).submenu = timing
            item("提前 0.2 秒", "early", into: timing)
            item("延后 0.2 秒", "late", into: timing)
            item("恢复原始时间", "reset", into: timing)
        }
        menu.addItem(.separator())
        item("恢复默认字体、颜色与特效", "resetStyle")
        item(loginItem.title, "login", checked: loginItem.checked)
        menu.addItem(.separator())
        item("退出 " + productName, "quit")
        return menu
    }

    @discardableResult
    private func menuItem(_ title: String, _ key: String, checked: Bool = false, enabled: Bool = true, into menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(action(_:)), keyEquivalent: "")
        item.representedObject = key
        item.target = self
        item.state = checked ? .on : .off
        item.isEnabled = enabled
        menu.addItem(item)
        return item
    }

    private func shortcutsMenu() -> NSMenu {
        let running = NowPlayingPanel.runningIDs()
        var audio = AudioTargets.Snapshot()
        if #available(macOS 14.2, *) { audio = AudioTargets.snapshot(running) }
        var active = audio.playing
        if playback.song != nil {
            active.insert(CardPlayback(playback).source.bundle)
        }
        let keys = NSMenu()
        keys.autoenablesItems = false
        menuItem("显示或隐藏歌词    " + (shortcut?.current?.label ?? "未设置") + "…", "shortcut", into: keys)
        menuItem("锁定或解锁歌词    " + (lockKey?.current?.label ?? "未设置") + "…", "lockKey", into: keys)
        menuItem("打开或关闭设置    " + (settingsKey?.current?.label ?? "未设置") + "…", "settingsKey", into: keys)
        let gestures = NSMenu()
        gestures.autoenablesItems = false
        let current = SettingsGesture.current
        menuItem("在歌词上打开设置    " + current.label, "gestureMenu", into: keys).submenu = gestures
        menuItem("录入修饰键…", "recordGesture", into: gestures)
        gestures.addItem(.separator())
        for gesture in SettingsGesture.presets {
            if gesture == .disabled { gestures.addItem(.separator()) }
            menuItem(gesture.label, "gesture", checked: gesture == current, into: gestures).tag = gesture.rawValue
        }
        if let volumeKeys {
            keys.addItem(.separator())
            _ = volumeKeys.menu(active: active, registered: audio.registered, running: Set(running), into: keys)
        }
        return keys
    }

    @objc private func action(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        if key == "gesture" { prefs.set(sender.tag, forKey: "settingsGesture"); return }
        performAction(key)
    }

    private func performAction(_ key: String) {
        switch key {
        case "sources": refreshSources(); return
        case "controlBrowserTabs", "allowEdgeMediaPanel": prefs.set(!prefs.bool(forKey: key), forKey: key); return
        case "login": loginItem.handleSelection(); return
        case "quit": NSApp.terminate(nil)
        case "permission": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        case "visible": toggleVisibility(); return
        case "resetStyle": appearance?.resetStyle(); return
        case "recordGesture": SettingsGesture.edit(); return
        case "lockKey": lockKey?.edit(); return
        case "settingsKey": settingsKey?.edit(); return
        case "shortcut":
            shortcut?.edit()
            appearance?.updateVisibility(shortcut: shortcut?.label ?? "")
            status?.button?.toolTip = "Lyra · 左键播放控制，右键歌词设置 · 显示或隐藏歌词 " + (shortcut?.label ?? "")
            return
        case "center":
            prefs.removeObject(forKey: "center")
            panel.restorePosition()
            show()
        case "locked":
            prefs.set(!prefs.bool(forKey: key), forKey: key)
        case "early": offset += 2
        case "late": offset -= 2
        case "reset": offset = 0
        case "import": importLyrics()
        case "remove": removeCopy()
        case "neteaseOnline":
            prefs.set(!neteaseOnline, forKey: key)
            if playback.player == .netease { load() }
        case "platformOnline":
            prefs.set(!platformOnline, forKey: key)
            if PlatformLyrics(playback.player)?.usesPanel == false { load() }
        case "panelLyrics":
            prefs.set(!panelEnabled, forKey: key)
            if PlatformLyrics(playback.player)?.usesPanel == true { load() }
        case "online":
            if prefs.object(forKey: "platformOnline") == nil { prefs.set(platformOnline, forKey: "platformOnline") }
            if prefs.object(forKey: "neteaseOnline") == nil { prefs.set(neteaseOnline, forKey: "neteaseOnline") }
            prefs.set(!prefs.bool(forKey: key), forKey: key)
            if source != AppleLyrics.source { load() }
        case "refresh": load(bypassCache: true)
        default: return
        }
        refreshSources()
        tick()
    }

    private func importLyrics() {
        guard let song = playback.song else { return }
        let picker = NSOpenPanel()
        picker.message = "为《\(song.title)》选择带时间戳的 UTF-8 歌词"
        picker.allowedContentTypes = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
        picker.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            _ = try Library.read(url)
            try Library.save(String(contentsOf: url, encoding: .utf8), for: song, local: true)
            if playback.song == song { load() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法导入歌词"
            alert.informativeText = "请使用小于 2 MB、带有 [00:01.00] 时间戳的 UTF-8 LRC 文件。"
            alert.runModal()
        }
    }

    private func removeCopy() {
        guard let song = playback.song else { return }
        let alert = NSAlert()
        alert.messageText = "移除《\(song.title)》的本地歌词副本？"
        alert.informativeText = "原始文件将保留。"
        alert.addButton(withTitle: "移除副本")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            do { try FileManager.default.removeItem(at: Library.file(song, local: true)) }
            catch { NSAlert(error: error).runModal() }
            if playback.song == song { load() }
        }
    }
}

#if MISAYA
// Keep the standalone app and Misaya on the same playback, panel and key paths.
extension App {
    var lyraState: LyraState {
        LyraState(visible: panel.isVisible, locked: prefs.bool(forKey: "locked"),
                  track: playback.song?.title, toggle: shortcut?.label, lock: lockKey?.label,
                  editor: settingsKey?.label)
    }

    func closeLyraPanels() {
        appearance?.dismiss()
        if nowPlaying.isVisible { nowPlaying.dismiss() }
    }

    func runLyra(_ action: LyraAction, near point: NSPoint) {
        switch action {
        case .playback, .sound:
            closeLyraPanels()
            nowPlaying.settings = { [weak self] in self?.openAppearance(at: point) }
            nowPlaying.present(playback, near: point)
            if action == .sound { nowPlaying.showOutputDevices() }
        case .appearance: openAppearance(at: point)
        case .toggle: toggleVisibility()
        case .lock: performAction("locked")
        case .center: panel.centerHorizontally()
        case .shortcuts: shortcutsMenu().popUp(positioning: nil, at: point, in: nil)
        case .match: performAction("refresh")
        case .importLyrics: importLyrics()
        }
    }
}
#endif

let app = NSApplication.shared
#if MISAYA
let delegate = MisayaHost()
#else
let delegate = App()
#endif
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
