import AppKit
import UniformTypeIdentifiers

if CommandLine.arguments.contains("--monitor") { Monitor.run(); exit(0) }

if CommandLine.arguments.dropFirst().first == "--transport" {
    exit(PlayerBridge.appleHelper(Array(CommandLine.arguments.dropFirst(2))) ? 0 : 1)
}

prefs.register(defaults: ["size": 28])

final class App: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private var panel: FloatingPanel!
    private let nowPlaying = NowPlayingPanel()
    private var appearance: AppearancePanel?
    private let reader = MusicReader()
    private let loginItem = LoginItem()
    private let netease = NetEaseReader()
    private var router = PlaybackRouter()
    private var neteaseOnline: Bool {
        prefs.object(forKey: "neteaseOnline") as? Bool ?? prefs.bool(forKey: "online")
    }
    private var playback = Playback()
    private var timeline = Timeline("")
    private var loading: Task<Void, Never>?
    private var watchingApple: Task<Void, Never>?
    private var waitingForPlayback = false
    private var note = "正在连接「音乐」…"
    private var source = "" {
        didSet {
            // The borderless panel has no visible title bar. Expose the source to VoiceOver.
            panel?.title = source.isEmpty ? "Lyra" : "Lyra · " + source
        }
    }
    private var shortcut: Shortcut?
    private var settingsKey: Shortcut?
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
        panel = FloatingPanel()
        panel.lyrics.options = { [weak self] in self?.openAppearance(at: NSEvent.mouseLocation) }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = LyraMark.menuIcon()
        shortcut = Shortcut { [weak self] in self?.toggleVisibility() }
        settingsKey = Shortcut(forSettings: true) { [weak self] in
            guard NSApp.modalWindow == nil else { return }
            self?.openAppearance(at: NSEvent.mouseLocation)
        }
        volumeKeys = VolumeKeys()
        status.button?.toolTip = "Lyra · 左键播放控制，右键歌词设置 · 显示或隐藏歌词 " + (shortcut?.label ?? "")
        nowPlaying.musicFallback = { [weak self] in self?.playback ?? Playback() }
        nowPlaying.command = { [weak self] command, player, song in
            PlayerBridge.queue.async {
                let success = PlayerBridge.send(command, to: player, song: song)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.nowPlaying.accepts(player, song) else { return }
                    if !success { self.nowPlaying.failed(player) }
                }
            }
        }
        status.button?.target = self
        status.button?.action = #selector(statusClick(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.panel.restorePosition() }
        panel.orderFrontRegardless()
        reader.update = { [weak self] state in self?.receive(state) }
        netease.update = reader.update
        reader.start()
        netease.start()
        tick()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self, self.panel.isVisible else { return }
            if self.playback.playing || self.panel.lyrics.fading { self.tick() }
        }
        timer.tolerance = 0.002
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationDidResignActive(_ notification: Notification) {
        if nowPlaying.isVisible { nowPlaying.dismiss() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcut = nil
        settingsKey = nil
        volumeKeys = nil
        reader.stop()
        netease.stop()
        watchingApple?.cancel()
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
        watchingApple?.cancel()
        waitingForPlayback = false
        timeline = Timeline("")
        source = ""
        guard let song = playback.song else {
            switch playback.error {
            case -1743, -1744: note = "请在「隐私与安全性 → 自动化」中允许 Lyra 访问「音乐」"
            case nil, -1728, -600: note = "请在 Apple Music 或网易云音乐中播放歌曲"
            case let code?: note = "暂时无法读取「音乐」(\(code))，正在重试"
            }
            return
        }
        if playback.player == .netease {
            loadNetEase(song, bypassCache: bypassCache)
            return
        }
        note = "正在读取 Apple Music 同步歌词…"
        watchingApple = Task { @MainActor [weak self] in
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
            alert.messageText = "允许 Lyra 在线匹配歌词吗？"
            alert.informativeText = "网易云曲目会向网易云查询歌词。没有播放器同步歌词或本地歌词时，将把歌名和歌手发送给 LRCLIB。可随时在菜单里更改。"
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
        let time = playback.seconds() + Double(offset) / 10
        let cue = timeline.cue(at: time, duration: playback.song?.duration ?? 0)
        panel.lyrics.transition(to: cue.text, progress: cue.progress)
    }

    private func show() {
        tick()
        panel.orderFrontRegardless()
    }

    private func toggleVisibility() {
        if panel.isVisible { panel.orderOut(nil) } else { show() }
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
        item("锁定并穿透鼠标", "locked", checked: prefs.bool(forKey: "locked"), into: settings)
        item("移回屏幕底部", "center", into: settings)
        settings.addItem(.separator())
        if playback.song != nil {
            item("正在跟随 " + playback.player.rawValue, "", enabled: false, into: settings)
        }
        item(source.isEmpty ? note : "歌词来自 " + source, "", enabled: false, into: settings)
        if NetEaseMedia.executable == nil {
            item("网易云需要安装 media-control", "", enabled: false, into: settings)
        } else {
            item("为网易云曲目查询网易云歌词", "neteaseOnline", checked: neteaseOnline, into: settings)
        }
        item("官方歌词缺失时使用 LRCLIB", "online", checked: prefs.bool(forKey: "online"), into: settings)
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
        item("退出 Lyra", "quit")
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
        var active = Set<String>()
        if #available(macOS 14.2, *) {
            active = AudioTargets.activeApps(NowPlayingPanel.runningIDs())
        }
        if playback.song != nil {
            active.insert(CardPlayback(playback).source.bundle)
        }
        let keys = volumeKeys?.menu(active: active) ?? NSMenu()
        keys.autoenablesItems = false
        keys.addItem(.separator())
        menuItem("显示或隐藏歌词    " + (shortcut?.current?.label ?? "未设置") + "…", "shortcut", into: keys)
        menuItem("打开或关闭设置    " + (settingsKey?.current?.label ?? "未设置") + "…", "settingsKey", into: keys)
        keys.addItem(.separator())
        menuItem("在歌词上打开设置", "", enabled: false, into: keys)
        for gesture in SettingsGesture.allCases {
            menuItem(gesture.label, "gesture", checked: gesture == .current, into: keys).tag = gesture.rawValue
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
        case "login": loginItem.handleSelection(); return
        case "quit": NSApp.terminate(nil)
        case "permission": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        case "visible": toggleVisibility(); return
        case "resetStyle": appearance?.resetStyle(); return
        case "settingsKey": settingsKey?.edit(); return
        case "shortcut":
            shortcut?.edit()
            appearance?.updateVisibility(shortcut: shortcut?.label ?? "")
            status.button?.toolTip = "Lyra · 左键播放控制，右键歌词设置 · 显示或隐藏歌词 " + (shortcut?.label ?? "")
            return
        case "center":
            prefs.removeObject(forKey: "center")
            panel.restorePosition()
            show()
        case "locked":
            prefs.set(!prefs.bool(forKey: key), forKey: key)
            panel.lyrics.updateMouseHandling()
        case "early": offset += 2
        case "late": offset -= 2
        case "reset": offset = 0
        case "import": importLyrics()
        case "remove": removeCopy()
        case "neteaseOnline":
            prefs.set(!neteaseOnline, forKey: key)
            if playback.player == .netease { load() }
        case "online":
            if prefs.object(forKey: "neteaseOnline") == nil { prefs.set(neteaseOnline, forKey: "neteaseOnline") }
            prefs.set(!prefs.bool(forKey: key), forKey: key)
            if source != AppleLyrics.source { load() }
        case "refresh": load(bypassCache: true)
        default: return
        }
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

let app = NSApplication.shared
let delegate = App()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
