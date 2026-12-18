import Carbon.HIToolbox
import AppKit
import ServiceManagement

private final class TestLogin: LoginService {
    var status: SMAppService.Status = .notRegistered
    var needsApproval = false
    var fail = false
    func register() throws {
        if fail { throw CocoaError(.fileWriteNoPermission) }
        status = needsApproval ? .requiresApproval : .enabled
    }
    func unregister() throws { status = .notRegistered }
}

@main struct Checks {
    static func main() async throws {
        let args = CommandLine.arguments
        checkVolumeKeys()
        let schedule = Timeline(rows: [Line(time: 2, text: "一"), Line(time: 4, text: "二", end: 6)])
        precondition(schedule.nextChange(after: 0) == 2 && schedule.nextChange(after: 2) == 4)
        precondition(schedule.nextChange(after: 5) == 6 && schedule.nextChange(after: 6) == nil)
        precondition(Timeline("").nextChange(after: 0) == nil)
        checkBrowser()
        let demo = Song(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269)
        let wrong: PlatformLyrics.Object = ["title":"晴天", "singer":[["name":"周杰伦"]], "interval":290]
        let good: PlatformLyrics.Object = ["song":"晴天", "singer":"周杰倫", "duration":269500]
        precondition((try? PlatformLyrics.qq.best([wrong], song: demo)) == nil)
        precondition((try? PlatformLyrics.kugou.best([good], song: demo)) != nil)
        precondition((try? PlatformLyrics.validated("[00:01]暂无歌词")) == nil)
        precondition(PlatformLyrics.qq.file(demo) != PlatformLyrics.kugou.file(demo))
        precondition(PlatformLyrics.qq.file(demo) != Library.file(demo, local: false))
        precondition(PanelLyrics.flags("lyrics-line-active", current:"", selected:false).active)
        precondition(!PanelLyrics.flags("lyrics-line-inactive", current:"", selected:false).active)
        precondition(!PanelLyrics.flags("playlist", current:"true", selected:true).lyrics)
        var panelFollow = PanelFollow()
        precondition(!panelFollow.receive("A", at: 1))
        precondition(!panelFollow.receive(nil, at: 2) && panelFollow.line == "A")
        precondition(panelFollow.receive(nil, at: 3) && panelFollow.line == nil)
        precondition(!panelFollow.receive("B", at: 4) && panelFollow.line == "B")
        precondition(!panelFollow.receive(nil, at: 5))
        precondition(!panelFollow.receive(nil, at: 6) && panelFollow.line == nil)
        print("OK: platform matching, cache isolation and lyric markers")
        if args.contains("--platforms") {
            for provider in [PlatformLyrics.qq, .kugou] {
                let raw = try await provider.online(demo)
                let count = Timeline(raw).lines.count
                print(provider.rawValue, count)
                precondition(count > 10)
            }
            return
        }
        if args.contains("--netease") {
            let yellow = Song(title: "Yellow", artist: "Coldplay", album: "Parachutes", duration: 267)
            let raw = try await NetEaseLyrics.online(yellow)
            let lines = Timeline(raw).lines
            precondition(lines.count > 10)
            let chinese = Song(title: "老街", artist: "李荣浩", album: "", duration: 319)
            let localLines = Timeline(try await NetEaseLyrics.online(chinese)).lines
            precondition(localLines.count > 10)
            print("NetEase synced rows (EN, ZH):", lines.count, localLines.count)
            if let state = NetEaseMedia.read(), let song = state.song {
                print("NetEase metadata present:", !song.artist.isEmpty, "duration:", song.duration, "playing:", state.playing, "position:", state.position)
            } else { print("No current NetEase session") }
            return
        }
        if args.contains("--lock") {
            _ = NSApplication.shared
            final class DragProbe: NSWindow {
                var drags = 0
                override func performDrag(with event: NSEvent) { drags += 1 }
            }
            let previous = prefs.object(forKey: "locked")
            let gesture = prefs.object(forKey: "settingsGesture")
            defer {
                prefs.set(previous, forKey: "locked")
                prefs.set(gesture, forKey: "settingsGesture")
            }
            let window = DragProbe(contentRect: NSRect(x: 0, y: 0, width: 400, height: 60),
                                   styleMask: .borderless, backing: .buffered, defer: false)
            let view = Overlay()
            window.contentView = view
            var opened = 0
            view.options = { opened += 1 }
            func click(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            prefs.set(SettingsGesture.optionShift.rawValue, forKey: "settingsGesture")
            view.display("故事的小黄花")
            prefs.set(true, forKey: "locked")
            view.mouseDown(with: click(.leftMouseDown))
            view.rightMouseDown(with: click(.rightMouseDown))
            precondition(opened == 0 && window.drags == 0)
            view.display("换行")
            precondition(!window.ignoresMouseEvents)
            view.rightMouseDown(with: click(.rightMouseDown, [.option, .shift]))
            precondition(opened == 1)
            prefs.set(false, forKey: "locked")
            view.mouseDown(with: click(.leftMouseDown))
            precondition(window.drags == 1)
            view.display("")
            precondition(window.ignoresMouseEvents)
            print("OK: drag lock, custom right click, line change, unlock and empty overlay")
            return
        }
        if args.count == 3, args[1] == "--check-audio-app", #available(macOS 14.2, *) {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            let id = args[2]
            let running = NowPlayingPanel.runningIDs()
            let snapshot = AudioTargets.snapshot(running)
            let suite = "lyra.check." + UUID().uuidString
            let isolated = UserDefaults(suiteName: suite)!
            defer { isolated.removePersistentDomain(forName: suite) }
            let keys = VolumeKeys(defaults: isolated, live: false)
            let menu = keys.menu(active: snapshot.playing, registered: snapshot.registered, running: Set(running))
            let title = CardSource.system(bundle: id, item: "").name
            let other = menu.item(withTitle: "其他运行中的应用")?.submenu
            let row = menu.item(withTitle: title) ?? other?.item(withTitle: title)
            let button = row!.submenu!.item(withTitle: "绑定 ⌃1 + 媒体键")!
            precondition(NSApp.sendAction(button.action!, to: button.target, from: button))
            let restored = VolumeKeys(defaults: isolated, live: false)
            let saved = restored.menu(active: [], registered: [id], running: [id])
            precondition(saved.items.filter { $0.title.hasPrefix(title) && $0.title.contains("⌃1") }.count == 1)
            print("OK:", title, "active:", snapshot.playing.contains(id), "registered:", snapshot.registered.contains(id),
                  "objects:", AudioTargets.processes(id).count, "isolated bind and reload")
            return
        }
        if args.contains("--live-safari"), #available(macOS 14.2, *) {
            _ = NSApplication.shared
            let safari = "com.apple.Safari"
            let active = AudioTargets.activeApps(NowPlayingPanel.runningIDs())
            let targets = AudioTargets.processes(safari)
            print("Safari active:", active.contains(safari), "audio objects:", targets)
            precondition(targets.allSatisfy { id in
                !AudioTargets.processes(AppVolumes.music).contains(id)
            })
            return
        }
        if args.contains("--live-list") {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            if #available(macOS 14.2, *) {
                let apps = AudioTargets.activeApps(NowPlayingPanel.runningIDs())
                print("Audio output apps:",apps.count,"Music:",apps.contains(AppVolumes.music),"Edge:",apps.contains("com.microsoft.edgemac"))
            }
            let live = NowPlayingPanel.collect(NowPlayingPanel.runningIDs())
            let card = NowPlayingPanel()
            card.loadCover = { _, _ in nil }
            card.showSessions(live, fallback: Playback())
            print("Real sessions:",live.count, "rows:",card.rows.count, "Music:",live.contains { $0.source.bundle == "com.apple.Music" }, "Edge:",live.contains { $0.source.bundle == "com.microsoft.edgemac" })
            if Set(live.map { $0.source.bundle }).count >= 2 { precondition(card.rows.count >= 2) }
            return
        }
        if args.contains("--live-card") {
            guard let item = PlayerBridge.systemItem(), let media = CardPlayback(item), let song = media.song else {
                print("No system session")
                return
            }
            precondition(PlayerBridge.matches(item, media.source, song))
            print("System media detected:", media.source.bundle, "timed:", media.position != nil)
            return
        }
        if args.contains("--card") {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            try checkCard()
            return
        }
        if args.contains("--appearance") {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            try checkAppearance()
            return
        }
        if args.contains("--shortcut") {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            checkVolumeBurst()
            checkShortcut()
            return
        }
        if args.count == 6, args[1] == "--apple-cache" {
            let song = Song(title: args[2], artist: args[3], album: args[4], duration: Double(args[5])!)
            let hit = await AppleLyrics.lookup(song)
            guard let lines = hit.timeline?.lines else { print("No matching Apple timed lyrics"); exit(1) }
            let update = await AppleLyrics.lookup(song, after: hit.lastID)
            print("Apple Music timed lines:", lines.count, "new data on second read:", update.timeline != nil)
            return
        }
        if CommandLine.arguments.contains("--online") {
            let yellow = Song(title: "Yellow", artist: "Coldplay", album: "Parachutes", duration: 267)
            let raw = try await Library.online(yellow)
            let timeline = Timeline(raw)
            precondition(timeline.lines.count > 10)
            print("Online OK: \(timeline.lines.count) timestamps")
            return
        }
        let json = #"[{"bundleIdentifier":"com.netease.163music","title":"晚风","artist":"歌手","album":"示例","durationMicros":209000000,"elapsedTimeMicros":22500000,"timestampEpochMicros":1000000000,"playing":true,"playbackRate":1.5}]"#
        var net = NetEaseMedia.decode(Data(json.utf8), now: 1002)!
        precondition(net.player == .netease && net.song?.duration == 209 && net.position == 25.5)
        precondition(net.seconds(now: net.timestamp + 2) == 28.5)
        let paused = json.replacingOccurrences(of: "true", with: "false")
        let frozen = NetEaseMedia.decode(Data(paused.utf8), now: 1003)!
        precondition(frozen.seconds(now: frozen.timestamp + 100) == 22.5)
        let otherApp = json.replacingOccurrences(of: "com.netease.163music", with: "com.example.browser")
        precondition(NetEaseMedia.decode(Data(otherApp.utf8)) == nil && NetEaseMedia.decode(Data("[]".utf8)) == nil)
        var routing = PlaybackRouter()
        var apple = Playback(song: Song(title: "月亮", artist: "歌手", album: "", duration: 240), playing: true)
        precondition(routing.receive(apple).player == .apple)
        precondition(routing.receive(net).player == .netease)
        precondition(routing.receive(apple).player == .netease)
        apple.playing = false
        precondition(routing.receive(apple).player == .netease)
        precondition(!routing.receive(frozen).playing)
        net.position = 5
        precondition(routing.receive(net).position == 5)
        apple.playing = true
        precondition(routing.receive(apple).player == .apple)
        precondition(routing.receive(net).player == .apple)
        precondition(routing.receive(Playback()).player == .netease)
        precondition(routing.receive(Playback(player: .netease)).song == nil)
        let spotify = Player.external(id: "com.spotify.client", names: [])!
        let qq = Player.external(id: "com.tencent.QQMusicMac", names: [])!
        precondition(qq.rawValue == "QQ 音乐")
        for name in ["酷狗音乐", "酷我音乐", "汽水音乐", "咪咕音乐", "TIDAL", "Amazon Music", "YouTube Music", "Deezer"] {
            precondition(Player.external(id: "test.music", names: [name])?.rawValue == name)
        }
        precondition(Player.external(id: "com.apple.Safari", names: ["Safari"]) == nil)
        precondition(Player.external(id: "com.microsoft.edgemac", names: ["Microsoft Edge"]) == nil)
        let spotifyJSON = json.replacingOccurrences(of: NetEaseMedia.bundleID, with: spotify.bundle)
        precondition(NetEaseMedia.decode(Data(spotifyJSON.utf8), player: qq) == nil)
        let noTime = spotifyJSON.replacingOccurrences(of: "elapsedTimeMicros", with: "unknown")
        precondition(NetEaseMedia.decode(Data(noTime.utf8), player: spotify) == nil)
        var third = NetEaseMedia.decode(Data(spotifyJSON.utf8), player: spotify, now: 1002)!
        precondition(CardPlayback(third).source.bundle == spotify.bundle && third.position == 25.5)
        _ = routing.receive(apple)
        _ = routing.receive(net)
        precondition(routing.receive(third).player == spotify)
        precondition(routing.receive(apple).player == spotify)
        third.playing = false
        precondition(routing.receive(third).player == .netease)
        precondition(routing.receive(Playback(player: .netease)).player == .apple)
        print("OK: music client matching, browser isolation, missing time and three-player switching")
        let result = #"{"result":{"songs":[{"id":10,"name":"晚风","artists":[{"name":"歌手"}],"duration":255000},{"id":11,"name":"晚风","artists":[{"name":"另一位"}],"duration":209000},{"id":12,"name":"晚风","artists":[{"name":"歌手"}],"duration":209100}]}}"#
        precondition(NetEaseLyrics.match(Data(result.utf8), song: net.song!) == 12)
        print("OK: NetEase routing, time units, speed, pause, seek, filtering and lyric matching")
        let loginService = TestLogin()
        let login = LoginItem(service: loginService)
        precondition(!login.checked)
        let enabled = try login.toggle()
        precondition(enabled == .updated && login.checked)
        let disabled = try login.toggle()
        precondition(disabled == .updated && !login.checked)
        loginService.needsApproval = true
        let pending = try login.toggle()
        precondition(pending == .needsApproval && !login.checked)
        loginService.status = .enabled
        precondition(login.checked)
        loginService.status = .notRegistered
        loginService.fail = true
        let failure = try? login.toggle()
        precondition(failure == nil && !login.checked)
        print("OK: login item on/off, approval, external changes and errors (mock service)")
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><head><metadata><text>翻译</text></metadata></head>
        <body><div>
        <p begin="2.00" end="6.00"><span begin="2.0s" end="3.2s">One</span> <span begin="3.2s" end="6s">line</span></p>
        <p begin="00:08.500" end="0:00:10.530"><span>晚</span><span>风</span></p>
        <p><span begin="12000ms" end="13.5">星光</span></p>
        </div></body></tt>
        """
        let official = TimedText.parse(xml)!
        precondition(official.lines.count == 3 && official.current(at: 2) == "One line")
        precondition(official.current(at: 6) == "One line" && official.current(at: 8.5) == "晚风")
        precondition(official.cue(at: 8.49, duration: 20) == ("One line", 1))
        precondition(official.current(at: 11) == "晚风" && official.current(at: 1.99).isEmpty)
        precondition(official.current(at: 12.5) == "星光" && official.current(at: 13.6).isEmpty)
        precondition(official.cue(at: 2.1, duration: 20).progress == 0)
        precondition(abs(official.cue(at: 4, duration: 20).progress - 0.5) < 0.001)
        precondition(official.cue(at: 5.9, duration: 20).progress == 1)
        precondition(TimedText.parse("<tt><body><p>不含时间</p></body></tt>") == nil)
        let meta: [String: Any] = ["name": "晚风", "artistName": "歌手", "durationInMillis": 213000, "albumName": "晴天"]
        let appleSong = Song(title: "晚风", artist: "歌手", album: "晴天", duration: 213)
        let different = Song(title: "星辰", artist: "歌手", album: "晴天", duration: 213)
        for key in ["ttml", "ttmlLocalizations"] {
            let item: [String: Any] = ["type": "songs", "attributes": meta,
                 "relationships": ["syllable-lyrics": ["data": [["attributes": [key: xml]]]]]]
            let json = try JSONSerialization.data(withJSONObject: ["data": [item]])
            precondition(AppleLyrics.Matcher(appleSong).decode(json)?.lines == official.lines)
            precondition(AppleLyrics.Matcher(different).decode(json) == nil)
        }
        print("OK: Apple Music metadata, TTML line and word timing, gaps, progress and mismatch rejection")
        let lrc = Timeline("""
        [ar:demo]
        [00:05][00:12.34]重复句
        [00:02.2]开头
        [00:02.20]Opening
        [00:04.000]
        [01:20.567]<01:20.57>最后
        [offset:+200]
        """)
        precondition(lrc.lines.count == 5 && lrc.lines.first?.text == "开头")
        precondition(lrc.current(at: 1.99).isEmpty)
        precondition(lrc.current(at: 2) == "开头")
        precondition(lrc.cue(at: 4, duration: 100) == ("开头", 1))
        let breaks = Timeline("[00:00]\n[00:02]前句\n[00:05]\n[00:15]\n[00:42]后句\n[00:45]")
        precondition(breaks.current(at: 1).isEmpty && breaks.current(at: 45).isEmpty)
        precondition(breaks.current(at: 42) == "后句")
        precondition(breaks.cue(at: 41.99, duration: 60) == ("前句", 1))
        precondition(breaks.current(at: 5) == "前句" && Timeline("").current(at: 5).isEmpty)
        print("OK: instrumental holds, multiple blank cues, seeks, intro and outro")
        precondition(lrc.current(at: 4.8) == "重复句")
        precondition(lrc.index(at: 1.99) == -1 && lrc.index(at: 2) == 0)
        precondition(lrc.index(at: 4) == 1 && lrc.lines[1].text.isEmpty)
        precondition(lrc.index(at: 4.8) == 2 && lrc.index(at: 12.15) == 3)
        precondition(lrc.lines[2].text == lrc.lines[3].text)
        precondition(lrc.index(at: 90) == 4 && lrc.lines[4].text == "最后")
        precondition(lrc.index(at: 2.5) == 0)
        precondition(Timeline("[00:05]").lines.isEmpty && Timeline("plain text").lines.isEmpty)
        let song = Song(title: "風", artist: "歌手", album: "藍", duration: 200)
        func match(_ title: String, _ album: String, _ length: Double) -> Match {
            Match(trackName: title, artistName: "歌手", albumName: album, duration: length,
                  syncedLyrics: "[00:02]示例", instrumental: nil)
        }
        let candidates = [match("风", "蓝", 210), match("风 (Live)", "蓝", 200), match("风", "红", 201), match("风", "蓝", 200)]
        precondition(Match.best(candidates, for: song)?.albumName == "蓝")
        precondition(Match.best(Array(candidates.prefix(2)), for: song) == nil)
        var sample = Playback(song: song, position: 4, playing: true, timestamp: 100)
        precondition(sample.seconds(now: 102.5) == 6.5)
        sample.playing = false
        precondition(sample.seconds(now: 120) == 4)
        sample.position = 2
        precondition(sample.seconds(now: 122) == 2)
        print("OK: LRC parser, offsets, seek, pause, matching")
        if CommandLine.arguments.contains("--render") {
            _ = NSApplication.shared
            prefs.register(defaults: ["size": 28])
            let oldCenter = prefs.string(forKey: "center")
            let oldHeight = prefs.object(forKey: "panelHeight")
            prefs.removeObject(forKey: "panelHeight")
            let oldWidth = prefs.object(forKey: "panelWidth")
            defer {
                prefs.set(oldCenter, forKey: "center")
                prefs.set(oldHeight, forKey: "panelHeight")
                prefs.set(oldWidth, forKey: "panelWidth")
            }
            prefs.removeObject(forKey: "panelWidth")
            prefs.removeObject(forKey: "center")
            let panel = FloatingPanel()
            let original = panel.frame
            let screen = NSScreen.main!.visibleFrame
            precondition(original.width == min(800, screen.width) && original.height == min(100, screen.height))
            panel.orderFrontRegardless()
            let target = NSPoint(x: screen.midX - original.width / 2 + 57, y: screen.midY - 38)
            panel.setFrameOrigin(target)
            try await Task.sleep(nanoseconds: 50_000_000)
            var moved = panel.frame
            precondition(moved != original)
            let saved = NSPointFromString(prefs.string(forKey: "center") ?? "")
            precondition(saved == NSPoint(x: moved.midX, y: moved.midY), "Did not save new coordinates")
            let widthControl = panel.widthControl()
            let widthSlider = widthControl.subviews.compactMap { $0 as? NSSlider }.first!
            let maximum = Int(screen.width.rounded(.down))
            precondition(widthSlider.minValue == 200 && widthSlider.maxValue == Double(maximum))
            precondition(widthSlider.doubleValue == Double(original.width))
            for requested in [200, maximum, 520, 670] {
                widthSlider.doubleValue = Double(requested)
                _ = widthSlider.sendAction(widthSlider.action, to: widthSlider.target)
                let adjusted = panel.frame
                precondition(adjusted.width == CGFloat(requested) && adjusted.height == moved.height)
                precondition(adjusted.midX == moved.midX && adjusted.midY == moved.midY)
                precondition(prefs.integer(forKey: "panelWidth") == requested)
                for text in ["短句", String(repeating: "很长的一句", count: 18), "", "下一句"] {
                    panel.lyrics.display(text)
                    precondition(panel.frame == adjusted && panel.lyrics.bounds.size == adjusted.size)
                }
                let recovered = FloatingPanel()
                precondition(recovered.frame == adjusted)
                let restoredSlider = recovered.widthControl().subviews.compactMap { $0 as? NSSlider }.first!
                precondition(restoredSlider.doubleValue == Double(requested))
            }
            let heightControl = panel.heightControl()
            let heights = heightControl.subviews.compactMap { $0 as? NSSlider }.first!
            precondition(heights.minValue == 20 && heights.maxValue == floor(screen.height))
            for h in [20, 72, 136] {
                heights.doubleValue = Double(h)
                _ = heights.sendAction(heights.action, to: heights.target)
                let rect = panel.frame
                precondition(rect.height == CGFloat(h) && rect.width == 670)
                precondition(rect.midX == moved.midX && rect.midY == moved.midY)
                precondition(FloatingPanel().frame == rect)
            }
            precondition(!panel.lyrics.showingHeight)
            print("OK: height slider, independent width and center, restored height")
            precondition(!panel.lyrics.showingWidth)
            moved = panel.frame
            print("OK: 200, max, 520 and 670 pt; unchanged center, fixed height, persistent width")
            for text in ["短句", String(repeating: "长句测试", count: 15), "", "回到短句"] {
                panel.lyrics.display(text)
                precondition(panel.frame == moved && panel.lyrics.bounds.size == moved.size)
                precondition(panel.ignoresMouseEvents == text.isEmpty)
            }
            panel.orderOut(nil)
            panel.orderFrontRegardless()
            precondition(panel.frame == moved)
            panel.orderOut(nil)
            let reopened = FloatingPanel()
            precondition(reopened.frame == moved, "New panel must recover the moved position")
            prefs.removeObject(forKey: "center")
            reopened.restorePosition()
            precondition(reopened.frame.width == moved.width && reopened.frame.midX == original.midX)
            precondition(reopened.frame.midY == original.midY)
            print("OK: fixed frame across long, short and empty lyrics, hide/show, move, reopen and reset")
            let shortcut = Shortcut {
                if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
            }
            print("Shortcut registered:", shortcut.label)
            if !shortcut.label.isEmpty {
                // Test the application's Carbon handler directly, without posting any system keystrokes.
                var id = EventHotKeyID(signature: 0x46754369, id: 1)
                var event: EventRef?
                precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                         GetCurrentEventTime(), 0, &event) == noErr)
                defer { ReleaseEvent(event) }
                precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id) == noErr)
                withExtendedLifetime(shortcut) {
                    for visible in [true, false, true, false] {
                        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
                        precondition(panel.isVisible == visible)
                    }
                }
                print("OK: shortcut handler toggled window four times")
            }
            let script = NSAppleScript(source: Monitor.source)!
            var info: NSDictionary?
            guard script.compileAndReturnError(&info) else { print(info as Any); exit(1) }
            let fixture = NSAppleScript(source: #"return {"song", "风", "歌手", "蓝", 210.5, true, 3.75}"#)!
            let reply = Monitor.sample(fixture)
            precondition(reply.song?.title == "风" && reply.song?.duration == 210.5 && reply.playing && reply.position == 3.75)
            print("AppleScript compiled, player response decoded")
            let overlay = Overlay(frame: NSRect(origin: .zero, size: FloatingPanel.defaultCanvas))
            overlay.display("故事的小黄花")
            precondition(overlay.textLayout().font.pointSize == 28)
            let short = overlay.textLayout()
            precondition(abs(short.origin.x + short.width / 2 - overlay.bounds.midX) < 1)
            let scrolling = Overlay(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
            let long = "故事的小黄花 · 故事的小黄花 · 故事的小黄花"
            let control = SizeControl { panel.lyrics.needsDisplay = true }
            let slider = control.subviews.compactMap { $0 as? NSSlider }.first!
            for size in [14, 64, 28] {
                slider.doubleValue = Double(size)
                _ = slider.sendAction(slider.action, to: slider.target)
                precondition(panel.frame == moved)
                precondition(lyricSize == size && overlay.textLayout().font.pointSize == CGFloat(size))
                for fraction in [0.0, 0.5, 0.5, 1, 0.25, 0] {
                    scrolling.display(long, progress: fraction)
                    let layout = scrolling.textLayout()
                    precondition(layout.font.pointSize == CGFloat(size) && layout.width > layout.viewport.width)
                    precondition(abs(layout.origin.x - (16 - (layout.width - 168) * fraction)) < 0.01)
                    precondition(scrolling.frame.width == 200)
                }
                scrolling.display("短句")
                let layout = scrolling.textLayout()
                precondition(abs(layout.origin.x + layout.width / 2 - 100) < 1)
            }
            print("OK: fixed 14/28/64 pt through overflow, pause, seek and recenter")
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1600, pixelsHigh: 200,
                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                        bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = overlay.bounds.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let flip = NSAffineTransform()
            flip.translateX(by: 0, yBy: overlay.bounds.height)
            flip.scaleX(by: 1, yBy: -1)
            flip.concat()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: NSGraphicsContext.current!.cgContext, flipped: true)
            overlay.draw(overlay.bounds)
            NSGraphicsContext.restoreGraphicsState()
            func checkTransparency(empty: Bool) {
                let pixels = rep.bitmapData!
                var ink = 0
                for y in 0..<rep.pixelsHigh {
                    for x in 0..<rep.pixelsWide where pixels[y * rep.bytesPerRow + x * 4 + 3] != 0 {
                        precondition(x > 510 && x < 1090 && y > 54 && y < 146, "Unexpected decoration or background")
                        ink += 1
                    }
                }
                precondition(empty ? ink == 0 : ink > 1000)
            }
            checkTransparency(empty: false)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Preview.png"))
            overlay.display("")
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            overlay.draw(overlay.bounds)
            NSGraphicsContext.restoreGraphicsState()
            checkTransparency(empty: true)
            print("OK: transparent margins, text only, blank between lyrics")
        }
    }

    @MainActor static func checkCard() throws {
        AppVolumes.shared.live = false
        let webKit = "com.apple.WebKit.GPU"
        precondition(AudioTargets.audioBundle(webKit) { "com.apple.Safari" } == "com.apple.Safari")
        precondition(AudioTargets.audioBundle(webKit) { "example.other" } == "example.other")
        precondition(AudioTargets.audioBundle(webKit) { nil } == nil)
        precondition(AudioTargets.audioBundle(webKit) { webKit } == nil)
        precondition(AudioTargets.audioBundle("com.apple.Music") { fatalError() } == "com.apple.Music")
        precondition(AudioTargets.belongs("com.microsoft.edgemac.helper", to: "com.microsoft.edgemac"))
        precondition(!AudioTargets.belongs("com.apple.Music", to: "com.microsoft.edgemac"))
        let card = NowPlayingPanel()
        let song = Song(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269)
        let demo = Playback(song: song, position: 59, playing: true, speed: 0)
        let icon = try Data(contentsOf: URL(fileURLWithPath: "Lyra.icns"))
        card.loadCover = { _,_ in icon }
        var commands = [Transport]()
        card.command = { command, player, track in
            precondition(player == .apple && song == track)
            commands.append(command)
        }
        let near = CommandLine.arguments.contains("--headphones") ? NSPoint(x: NSScreen.main!.visibleFrame.midX, y: NSScreen.main!.visibleFrame.maxY - 1) : NSEvent.mouseLocation
        card.present(demo, near: near)
        defer { card.dismiss() }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let view = card.contentView!
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/Card.png"))
        let buttons = view.subviews.compactMap { $0 as? NSButton }.sorted { $0.tag < $1.tag }
        let labels = view.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        precondition(labels.contains("00:59") && labels.contains("−03:30"))
        for button in buttons.prefix(3) { _ = button.sendAction(button.action, to: button.target) }
        let track = view.subviews.compactMap { $0 as? ProgressTrack }.first!
        track.drag?(0.25, false)
        precondition(commands == [.previous,.toggle,.next])
        track.drag?(0.5, true)
        precondition(commands.last == .seek(134.5))
        let video: [String: Any] = ["parentApplicationBundleIdentifier":"com.microsoft.edgemac",
            "bundleIdentifier":"com.example.helper", "title":"故事的小黄花 · 晴天", "contentItemIdentifier":"one",
            "playing":true, "playbackRate":1.5, "elapsedTimeMicros":10_000_000,
            "timestampEpochMicros":1_000_000_000, "durationMicros":5_000_000_000]
        let active = CardPlayback(video, now: 1002)!
        precondition(active.position == 13 && active.source.bundle == "com.microsoft.edgemac")
        precondition(NowPlayingPanel.clock(3661) == "1:01:01")
        var other = video
        other["contentItemIdentifier"] = "two"
        precondition(!PlayerBridge.matches(other, active.source, active.song!))
        card.update(active)
        precondition(card.accepts(active.source, active.song!) && track.enabled)
        var videoCommands = [Transport]()
        card.command = { command, source, song in
            precondition(source == active.source && song == active.song)
            videoCommands.append(command)
        }
        buttons[1].performClick(nil)
        track.drag?(0.25, true)
        precondition(videoCommands == [.toggle, .seek(1250)])
        var paused = video
        paused["playing"] = false
        let still = CardPlayback(paused)!
        card.update(still)
        precondition(still.seconds() == 10 && buttons[1].toolTip == "播放")
        let stream = CardPlayback(["bundleIdentifier":"com.apple.Safari", "playing":true])!
        card.update(stream)
        precondition(!track.enabled && buttons[1].isEnabled && !card.accepts(active.source, active.song!))
        print("OK: browser video, stale tab, speed, long duration, pause, controls, live streams")
        let music = CardPlayback(demo)
        var calls = [CardSource]()
        card.command = { _, source, _ in calls.append(source) }
        let top = card.frame.maxY
        card.showSessions([still, music, still], fallback: demo)
        precondition(card.rows.count == 2 && card.frame.maxY == top && card.frame.height == 204 + SoundStrip.height)
        precondition(card.rows[0].state.source == .apple && card.rows[1].state.source == still.source)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let sound = view.subviews.compactMap{$0 as? SoundStrip}.first!
        precondition(!sound.isHidden && sound.frame.minY == 204)
        let deviceButtons = sound.subviews.compactMap { $0 as? NSButton }
        precondition(deviceButtons.count == 1 && deviceButtons[0].title.hasPrefix(SystemSound.outputName))
        precondition(!sound.subviews.contains { $0 is NSSlider })
        print("OK: output name button without system volume controls")
        let musicBar = card.rows[0].volume
        let browserBar = card.rows[1].volume
        musicBar.slider.integerValue = 36
        _ = musicBar.slider.sendAction(musicBar.slider.action, to: musicBar.slider.target)
        precondition(musicBar.slider.integerValue == 36 && browserBar.slider.integerValue == 100)
        browserBar.slider.integerValue = 72
        _ = browserBar.slider.sendAction(browserBar.slider.action, to: browserBar.slider.target)
        browserBar.speaker.performClick(nil)
        precondition(browserBar.slider.integerValue == 0 && musicBar.slider.integerValue == 36)
        browserBar.speaker.performClick(nil)
        precondition(browserBar.slider.integerValue == 72)
        print("OK: separate application volume, mute and restore")
        let listImage = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: listImage)
        try listImage.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/List.png"))
        deviceButtons[0].performClick(nil)
        precondition(sound.expanded && card.isVisible && sound.extra > 0 && card.frame.maxY == top && sound.frame.minY == 0 && card.rows.allSatisfy { $0.isHiddenOrHasHiddenAncestor })
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        let expanded = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: expanded)
        try expanded.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/Outputs.png"))
        if CommandLine.arguments.contains("--headphones") {
            final class TestRoute: NSObject {
                @objc dynamic var deviceName = "AirPods"
            }
            let one = TestRoute(), two = TestRoute()
            precondition(AccessoryAudio.uniqueRoute([one,two],named:"AirPods") == nil)
            two.deviceName = "Speaker"
            precondition(AccessoryAudio.uniqueRoute([two,one],named:"AirPods") === one)
            let on:[UInt8] = [4,0,4,0,9,0,40,1,0,0,0]
            precondition(Array(on.prefix(8)).withUnsafeBufferPointer(ConversationLink.parse) == true)
            var invalid = Array(on.prefix(8))
            invalid[7] = 3
            precondition(invalid.withUnsafeBufferPointer(ConversationLink.parse) == nil)
            var off = on
            off[7] = 2
            precondition(on.withUnsafeBufferPointer(ConversationLink.parse) == true)
            precondition((on + off).withUnsafeBufferPointer(ConversationLink.parse) == false)
            precondition(Array(on.dropLast()).withUnsafeBufferPointer(ConversationLink.parse) == nil)
            func children(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(children) }
            guard let headset = children(sound).compactMap({ $0 as? NSButton }).first(where: { $0.toolTip?.contains("耳机调节") == true }) else {
                print("SKIP: no active Bluetooth headphones")
                return
            }
            precondition(!children(sound).contains { $0.identifier?.rawValue == "sync" })
            precondition(headset.tag == 0)
            let labels = children(sound).compactMap { ($0 as? NSTextField)?.stringValue }
            precondition(labels.contains("空间音频") && labels.contains("对话感知"))
            print("Accessory:", AccessoryAudio.Snapshot.read(SystemSound.current))
            func modes() -> [NSButton] { children(sound).compactMap { $0 as? NSButton }.filter { $0.identifier?.rawValue == "mode" } }
            let state = HeadphoneControls.read(SystemSound.current)
            precondition(modes().count == (state?.modes.count ?? 0))
            headset.performClick(nil)
            precondition(modes().isEmpty)
            deviceButtons[0].performClick(nil)
            deviceButtons[0].performClick(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            let controls = modes()
            precondition(controls.contains { $0.tag == Int(state?.value ?? 0) && ($0.accessibilityLabel() ?? "").contains("已选") } || state?.value == 1 || state == nil)
            print("OK: active headphones first, expanded on return, live modes",controls.count)
            let capture = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: capture)
            try capture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/Headphones.png"))
            precondition(card.isVisible && !children(sound).contains { $0.identifier?.rawValue == "sync" })
        }
        deviceButtons[0].performClick(nil)
        precondition(!sound.expanded && sound.extra == 0 && card.frame.height == 204 + SoundStrip.height)
        for row in card.rows {
            precondition(row.toggle.window === card && !row.toggle.isHiddenOrHasHiddenAncestor)
            row.toggle.performClick(nil)
            row.next.performClick(nil)
        }
        precondition(calls == [.apple, .apple, still.source, still.source])
        card.showSessions([active, music], fallback: demo)
        precondition(card.rows.count == 2 && card.rows[1].state.playing)
        card.showSessions([music], fallback: demo)
        precondition(card.rows.isEmpty && card.frame.height == 180 + SoundStrip.height && card.frame.maxY == top)
        deviceButtons[0].performClick(nil)
        precondition(sound.expanded && buttons[1].isHiddenOrHasHiddenAncestor && sound.frame.minY == 0)
        deviceButtons[0].performClick(nil)
        precondition(!sound.expanded && !buttons[1].isHiddenOrHasHiddenAncestor && card.frame.height == 180 + SoundStrip.height)
        print("OK: simultaneous media, stable rows, independent button targets and single-card recovery")
        card.update(CardPlayback(Playback()))
        precondition(!track.enabled && !buttons[1].isEnabled)
        var settings = false
        card.settings = { settings = true }
        buttons[3].performClick(nil)
        precondition(settings && !card.isVisible)
        precondition(!PlayerBridge.matches(["bundleIdentifier":"com.apple.Safari","title":song.title], .netease, song))
        precondition(PlayerBridge.matches(["bundleIdentifier":NetEaseMedia.bundleID,"title":song.title,"artist":song.artist], .netease, song))
        print("OK: playback panel, time labels, commands, seek, idle, settings, player matching")
    }

    @MainActor static func checkAppearance() throws {
        let keys = [LyricTransparency.key, "lyricSourcesCollapsed", "lyricDimensionsCollapsed", LyricFonts.key,"fadeIn", "fadeOut", "settingsGesture", "gradientDirection", "textRGB", "textEffect", "gradientEndRGB", "size", "panelWidth", "panelHeight", "center"]
        let original = keys.map { prefs.object(forKey: $0) }
        defer { for (key, value) in zip(keys, original) { prefs.set(value, forKey: key) } }
        for key in keys { prefs.removeObject(forKey: key) }
        prefs.set(30, forKey: "size")
        prefs.set(730, forKey: "panelWidth")
        let panel = FloatingPanel()
        prefs.set(false, forKey: "lyricSourcesCollapsed")
        prefs.set(false, forKey: "lyricDimensionsCollapsed")
        var actions = [String]()
        let editor = AppearancePanel(overlay: panel, shortcut: "⌃⌥L",
                                     settings: { NSMenu() }, shortcuts: { NSMenu() }, performAction: { actions.append($0) })
        defer { editor.dismiss() }
        let screen = NSScreen.main!.visibleFrame
        editor.present(near: NSPoint(x: screen.midX, y: screen.maxY))
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        let view = editor.contentView!
        func capture(_ name: String) throws {
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/" + name + ".png"))
        }
        let shortcutButton = view.subviews.first { $0.identifier?.rawValue == "shortcuts" } as! NSButton
        let eye = view.subviews.first { $0.identifier?.rawValue == "visible" } as! NSButton
        precondition(shortcutButton.title.contains("快捷键") && shortcutButton.image != nil && shortcutButton.frame.maxX < eye.frame.minX)
        editor.updateSources(player: "Apple Music", status: "歌词来自 Apple Music", hint: nil, enabled: ["online"])
        let display = view.subviews.first { $0.identifier?.rawValue == "dimensions" } as! NSButton
        precondition(view.subviews.compactMap { $0 as? SizeControl }.allSatisfy(\.isHidden) && editor.frame.height == 412)
        display.performClick(nil)
        try capture("Appearance")
        editor.appearance = NSAppearance(named: .aqua)
        try capture("AppearanceLight")
        editor.appearance = nil
        let rows = view.subviews.compactMap { $0 as? SizeControl }
        let fields = rows.map { $0.value }
        precondition(editor.isMovable)
        func target(_ x: CGFloat, _ y: CGFloat) -> NSView? {
            view.hitTest(view.convert(NSPoint(x: x, y: y), to: view.superview))
        }
        for (x, y) in [(36, 613), (178, 549), (8, 262), (34, 220)] {
            precondition(target(CGFloat(x), CGFloat(y)) === view, "Expected drag area at \(x), \(y)")
        }
        for control in (view.subviews + rows.flatMap { $0.subviews }).compactMap({ $0 as? NSControl }) {
            if control.isHidden { continue }; if let label = control as? NSTextField, !label.isEditable { continue }
            let rect = control.convert(control.bounds, to: view)
            let hit = target(rect.midX, rect.midY)
            precondition(hit === control || hit?.isDescendant(of: control) == true, "Blocked \(control)")
        }
        print("OK: draggable title, preview, empty space and labels, controls retain mouse input")
        func edit(_ index: Int, _ text: String, _ command: Selector?) {
            let field = fields[index]
            field.selectText(nil)
            let input = field.currentEditor() as! NSTextView
            input.insertText(text, replacementRange: input.selectedRange())
            if let command { input.doCommand(by: command) }
            else { editor.makeFirstResponder(nil) }
        }
        precondition(LyricTransparency.alpha == 1)
        edit(5, "35", nil)
        precondition(LyricTransparency.alpha == 0.65 && fields[5].stringValue == "35")
        try capture("Transparency")
        edit(5, "200", nil)
        precondition(LyricTransparency.alpha == 0)
        edit(5, "0", nil)
        precondition(LyricTransparency.alpha == 1)
        edit(0, "３１", #selector(NSResponder.insertNewline(_:)))
        precondition(lyricSize == 31)
        edit(1, "733", nil)
        precondition(panel.frame.width == 733 && prefs.integer(forKey: "panelWidth") == 733)
        edit(2, "83", #selector(NSResponder.insertNewline(_:)))
        precondition(panel.frame.height == 83 && panel.frame.width == 733 && FloatingPanel().frame.height == 83)
        edit(2, "142", #selector(NSResponder.cancelOperation(_:)))
        precondition(panel.frame.height == 83)
        edit(2, "100", nil)
        edit(1, "940", #selector(NSResponder.cancelOperation(_:)))
        precondition(panel.frame.width == 733 && fields[1].stringValue == "733")
        edit(0, "test", nil)
        precondition(lyricSize == 31 && fields[0].stringValue == "31")
        edit(0, "999", nil)
        precondition(lyricSize == 64 && fields[0].stringValue == "64")
        print("OK: Return, focus loss, exact width, Esc, invalid input and range limits")
        let buttons = view.subviews.compactMap { $0 as? NSButton }
        func click(_ key: String) {
            let button = buttons.first { $0.identifier?.rawValue == key }!
            _ = button.sendAction(button.action, to: button.target)
        }
        let centerButton = buttons.first { $0.identifier?.rawValue == "horizontalCenter" }!
        let gear = buttons.first { $0.identifier?.rawValue == "settings" }!
        for shortcut in ["⌘L","⌃⌥⇧⌘空格","","⌃⌥L"] {
            editor.updateVisibility(shortcut: shortcut)
            precondition(centerButton.frame.minX > shortcutButton.frame.maxX && centerButton.frame.maxX < eye.frame.minX)
            precondition(eye.frame.maxX < gear.frame.minX && centerButton.frame.midY == eye.frame.midY)
        }
        let centerAnchor = editor.convertToScreen(centerButton.frame)
        panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width / 2 + 43, y: screen.midY - 72))
        let beforeCenter = panel.frame
        click("horizontalCenter")
        let centered = panel.frame
        precondition(abs(centered.midX - NSScreen.main!.frame.midX) <= 0.5)
        precondition(centered.minY == beforeCenter.minY && centered.size == beforeCenter.size)
        precondition(FloatingPanel().frame == centered && editor.isVisible && !panel.isVisible)
        click("horizontalCenter")
        precondition(panel.frame == centered)
        print("OK: horizontal centering, preserved Y, size, hidden state and relaunch")
        let full = editor.frame
        let before = fields.map { $0.stringValue }
        let anchor = editor.convertToScreen(shortcutButton.frame)
        click("dimensions")
        precondition(editor.isVisible && rows.count == 6 && rows.allSatisfy(\.isHidden))
        precondition(editor.frame.height == full.height - 228 && editor.frame.maxY == full.maxY)
        precondition(editor.convertToScreen(shortcutButton.frame) == anchor)
        click("sources")
        let optionKeys = ["platformOnline", "panelLyrics", "neteaseOnline", "online"]
        editor.updateSources(player: "Apple Music", status: "歌词来自 Apple Music", hint: nil, enabled: Set(optionKeys))
        let toggles = view.subviews.flatMap { $0.subviews }.compactMap { $0 as? NSButton }.filter { optionKeys.contains($0.identifier?.rawValue ?? "") }
        precondition(toggles.count == 4 && editor.frame.height == full.height - 228 + 136)
        precondition(editor.convertToScreen(shortcutButton.frame) == anchor)
        precondition(editor.convertToScreen(centerButton.frame) == centerAnchor)
        precondition(target(centerButton.frame.midX, centerButton.frame.midY) === centerButton)
        try capture("SourcesExpanded")
        for toggle in toggles where toggle.isEnabled {
            let rect = toggle.convert(toggle.bounds, to: view)
            precondition(target(rect.midX, rect.midY) === toggle && toggle.state == .on)
            toggle.performClick(nil)
            precondition(actions.last == toggle.identifier?.rawValue && editor.isVisible)
        }
        click("sources")
        precondition(toggles.allSatisfy { $0.isHiddenOrHasHiddenAncestor })
        print("OK: first-level lyric source controls, toggles stay open and fold independently")
        try capture("AppearanceCollapsed")
        let reopened = AppearancePanel(overlay: panel, shortcut: "⌃⌥L", settings: {NSMenu()}, shortcuts: {NSMenu()}, performAction: {_ in})
        precondition(reopened.frame.height == editor.frame.height)
        click("dimensions")
        precondition(editor.frame == full && rows.allSatisfy { !$0.isHidden })
        precondition(fields.map { $0.stringValue } == before)
        print("OK: fold and reopen six rows, preserve top edge, state and values")
        for (name, rgb) in LyricStyle.presets {
            let button = buttons.first { $0.toolTip == name }!
            button.performClick(nil)
            precondition(panel.lyrics.style.rgb == rgb && LyricStyle.load().rgb == rgb)
        }
        click("picker")
        let picker = NSColorPanel.shared
        picker.color = LyricStyle(rgb: 0x78BAFE).color
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        precondition(LyricStyle.load().rgb == 0x78BAFE && editor.isVisible)
        picker.close()
        let segments = view.subviews.compactMap { $0 as? NSSegmentedControl }.first { $0.segmentCount == 5 }!
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 600, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let sample = "故事的小黄花"
        let font = NSFont.systemFont(ofSize: 44, weight: .semibold)
        let width = (sample as NSString).size(withAttributes: [.font: font]).width
        for (i, effect) in LyricEffect.allCases.enumerated() {
            segments.selectedSegment = i
            _ = segments.sendAction(segments.action, to: segments.target)
            precondition(panel.lyrics.style.effect == effect && LyricStyle.load().effect == effect)
            let y = CGFloat(510 - i * 120)
            panel.lyrics.style.draw(sample, font: font, at: NSPoint(x: 220, y: y), width: width, progress: 0.55)
        }
        NSGraphicsContext.restoreGraphicsState()
        for i in LyricEffect.allCases.indices {
            var ink = 0
            for y in (120*i)..<(120*i+120) {
                for x in 0..<rep.pixelsWide where rep.bitmapData![y * rep.bytesPerRow + x * 4 + 3] > 4 {
                    precondition(x > 175 && x < 625, "Effect escaped text margins")
                    ink += 1
                }
            }
            precondition(ink > 1000 && ink < 31000, "Missing text or opaque background")
        }
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/Effects.png"))
        segments.selectedSegment = 3
        _ = segments.sendAction(segments.action, to: segments.target)
        let stops = view.subviews.compactMap { $0 as? NSSegmentedControl }.first { $0.segmentCount == 2 }!
        precondition(!stops.isHidden)
        let previousEnd = panel.lyrics.style.resolvedEndRGB
        buttons.first { $0.toolTip == "晴空" }!.performClick(nil)
        precondition(LyricStyle.load().endRGB == previousEnd)
        stops.selectedSegment = 1
        _ = stops.sendAction(stops.action, to: stops.target)
        buttons.first { $0.toolTip == "樱粉" }!.performClick(nil)
        precondition(LyricStyle.load().endRGB == 0xFFA8D3 && LyricStyle.load().rgb == 0x80CDFF)
        edit(0, "30", nil)
        edit(1, "730", nil)
        let directions = view.subviews.compactMap { $0 as? NSPopUpButton }.first { $0.identifier?.rawValue != "lyricFont" }!
        precondition(!directions.isHidden && directions.numberOfItems == 8)
        var arrowImages = Set<Data>()
        for choice in GradientDirection.allCases {
            directions.selectItem(at: choice.rawValue)
            _ = directions.sendAction(directions.action, to: directions.target)
            precondition(LyricStyle.load().direction == choice)
            let icon = directions.selectedItem!.image!
            precondition(directions.selectedItem?.toolTip == choice.name)
            precondition(arrowImages.insert(icon.tiffRepresentation!).inserted)
            precondition(directions.image?.tiffRepresentation == icon.tiffRepresentation)
            if choice == .down { try capture("Down") }
            if choice == .downRight { try capture("Gradient") }
        }
        click("picker")
        picker.color = LyricStyle(rgb: 0xFFA0B1).color
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        precondition(LyricStyle.load().endRGB == 0xFFA0B1 && LyricStyle.load().rgb == 0x80CDFF)
        picker.close()
        let lyrics = panel.lyrics
        var opened = 0
        lyrics.options = { opened += 1 }
        for flags: NSEvent.ModifierFlags in [[], .option, .command] {
            lyrics.rightMouseDown(with: NSEvent.mouseEvent(with: .rightMouseDown, location: .zero,
                modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!)
            precondition(opened == (flags == .command ? 1 : 0))
        }
        lyrics.transition(to: "上句", progress: 0, now: 0)
        lyrics.transition(to: "上句", progress: 1, now: 1)
        precondition(lyrics.opacity == 1 && !lyrics.fading)
        lyrics.transition(to: "下句", progress: 0, now: 2)
        lyrics.transition(to: "下句", progress: 0, now: 2.045)
        precondition(lyrics.line == "上句" && abs(lyrics.opacity - 0.5) < 0.01)
        lyrics.transition(to: "下句", progress: 0, now: 2.16)
        precondition(lyrics.line == "下句" && abs(lyrics.opacity - 0.5) < 0.01)
        lyrics.transition(to: "跳转", progress: 0, now: 2.17)
        lyrics.transition(to: "跳转", progress: 0, now: 2.5)
        precondition(lyrics.line == "跳转" && lyrics.opacity == 1 && !lyrics.fading)
        print("OK: independent endpoints, Command-right-click, fade and seek")
        prefs.set(SettingsGesture.optionShift.rawValue, forKey: "settingsGesture")
        precondition(SettingsGesture.current.matches([.option,.shift]) && !SettingsGesture.current.matches(.command))
        let masks = SettingsGesture.allCases.map { $0.modifiers }
        precondition(Set(masks.map { $0.rawValue }).count == 16 && SettingsGesture.presets == [.control, .command, .disabled])
        let recorder = ShortcutEditor(shortcut: nil)
        @MainActor func gestureEvent(_ flags: NSEvent.ModifierFlags) {
            recorder.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: recorder.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(kVK_Control))!)
        }
        gestureEvent(.control)
        precondition(recorder.gesture == .control)
        gestureEvent([.control,.shift])
        gestureEvent(.control)
        gestureEvent([])
        recorder.record(.standard)
        precondition(recorder.gesture == .controlShift && recorder.gesture?.label == "⌃⇧ + 右键")
        gestureEvent(.option)
        precondition(recorder.gesture == .option)
        recorder.close()
        for gesture in SettingsGesture.allCases {
            precondition(masks.filter { gesture.matches($0) }.count == (gesture == .disabled ? 0 : 1))
            precondition(!gesture.matches([]))
        }
        print("OK: exact right-click gesture matching and disabled entry")
        edit(3, "400", nil)
        edit(4, "200", nil)
        lyrics.transition(to: "自定义", progress: 0, now: 3)
        lyrics.transition(to: "自定义", progress: 0, now: 3.1)
        precondition(lyrics.line == "跳转" && abs(lyrics.opacity - 0.5) < 0.001)
        lyrics.transition(to: "自定义", progress: 0, now: 3.4)
        precondition(lyrics.line == "自定义" && abs(lyrics.opacity - 0.5) < 0.001)
        edit(3, "0", nil)
        edit(4, "0", nil)
        lyrics.transition(to: "瞬间", progress: 0, now: 4)
        precondition(lyrics.line == "瞬间" && !lyrics.fading && lyrics.opacity == 1)
        print("OK: custom fade times, zero duration, eight directions and alternate right-click")
        precondition(!buttons.contains { $0.identifier?.rawValue == "resetStyle" })
        let popup = buttons.first { $0.identifier?.rawValue == "lyricFont" } as! NSPopUpButton
        let face = popup.itemArray.firstIndex { ($0.representedObject as? String ?? "") != "" }!
        popup.selectItem(at: face)
        _ = popup.sendAction(popup.action,to:popup.target)
        precondition(panel.lyrics.textLayout().font.fontName == LyricFonts.selected)
        click("visible")
        precondition(editor.isVisible)
        editor.resetStyle()
        precondition(LyricFonts.selected.isEmpty && editor.isVisible)
        let fontFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fontFolder) }
        try FileManager.default.createDirectory(at: fontFolder,withIntermediateDirectories: true)
        let source = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental")
        for ext in ["ttf","otf","ttc"] {
            let candidates = (try? FileManager.default.contentsOfDirectory(at: source,includingPropertiesForKeys:nil)) ?? []
            guard let file = candidates.first(where: { $0.pathExtension.lowercased() == ext }) else { continue }
            let id = try LyricFonts.add(file,folder:fontFolder)
            let same = try LyricFonts.add(file,folder:fontFolder)
            precondition(id == same && NSFont(name:id,size:22) != nil)
            print("OK: font import and deduplication",ext)
        }
        let invalid = fontFolder.appendingPathComponent("invalid.ttf")
        try Data("not a font".utf8).write(to: invalid)
        precondition((try? LyricFonts.add(invalid,folder:fontFolder)) == nil)
        print("OK: font selection, fixed panel and secondary reset")
        precondition(panel.lyrics.style == LyricStyle() && LyricStyle.load() == LyricStyle())
        print("OK: presets, continuous system color picker, effects, saving, reset")
    }

    @MainActor static func checkVolumeKeys() {
        let music = AppVolumes.music, edge = "com.microsoft.edgemac"
        var r = VolumeRouting([:])
        precondition(r.next == 1 && r.bind(music,1))
        precondition(r.next == 2 && r.bind(edge,2))
        precondition(!r.bind(edge,1))
        let suite = "local.fuci.keys." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(r.bindings,forKey:"volumeControlNumbers")
        r = VolumeRouting(defaults.dictionary(forKey:"volumeControlNumbers") as? [String:Int] ?? [:])
        let mixer = AppVolumes()
        mixer.live = false
        mixer.set(music,40)
        mixer.set(edge,65)
        var count = 0
        func send(_ code: Int, _ flags: NSEvent.ModifierFlags) -> Bool {
            r.consume(data:code,flags:flags) { app,key in
                mixer.adjust(app,VolumeCommand(rawValue: key.rawValue)!) { value in
                    count += 1
                    precondition(value == mixer.level(app))
                }
            }
        }
        precondition(!send(0x0a00,[]) && !send(0x0a00,[.command,.option]))
        precondition(!send(0x100a00,.control) && !send(0x0a00,.control))
        func digit(_ number: Int, _ down: Bool = true, _ flags: NSEvent.ModifierFlags = .control) -> Bool {
            r.digit(code:VolumeRouting.codes[number], down:down, repeating:false, flags:flags)
        }
        precondition(!digit(1,true,[]) && !digit(3) && !digit(2,true,[.control,.shift]))
        precondition(digit(1))
        for (code, expected) in [(16, Transport.toggle), (17, .next), (18, .previous), (19, .next), (20, .previous)] {
            var fired = 0
            func receive(_ app: String, _ key: PlayerKey) {
                precondition(app == music && key.transport == expected)
                fired += 1
            }
            let down = (code << 16) | 0x0a00
            precondition(r.consume(data:down, flags:[.control,.function], fire:receive))
            precondition(r.consume(data:down | 1, flags:.control, fire:receive))
            precondition(r.consume(data:down + 256, flags:[], fire:receive))
            precondition(fired == 1)
        }
        var calls = [[String]]()
        func record(_ path: String?, _ args: [String]) -> Data? { calls.append(args); return Data() }
        precondition(PlayerBridge.sendShortcut(.toggle, app: music, current: { fatalError() }, execute: record) == nil)
        precondition(PlayerBridge.sendShortcut(.next, app: edge, current: { ["bundleIdentifier":music] }, execute: record) != nil)
        precondition(calls == [["--transport","toggle-play-pause"]])
        if NetEaseMedia.executable != nil {
            precondition(PlayerBridge.sendShortcut(.previous, app: edge, current: {
                ["bundleIdentifier":"helper", "parentApplicationBundleIdentifier":edge]
            }, execute: record) == nil)
            precondition(calls.last == ["previous-track"])
        }
        print("OK: playback keys, skip aliases, repeat suppression, target isolation")
        precondition(send(0x0a00,[.control,.function,.capsLock]))
        precondition(send(0x0a01,.control) && mixer.level(music) == 50)
        precondition(send(0x0a01,[]) && send(0x0b00,[]) && count == 2)
        precondition(digit(1,false,[]) && !send(0x0a00,.control))
        precondition(digit(2))
        precondition(send(0x10a00,.control) && mixer.level(edge) == 60)
        precondition(send(0x70a00,.control) && send(0x70a01,.control))
        precondition(mixer.level(edge) == 0 && count == 4 && send(0x70b00,[]))
        precondition(send(0x70a00,.control) && mixer.level(edge) == 60)
        precondition(mixer.level(music) == 50 && digit(2,false) && r.bind(edge,nil) && r.next == 2 && !digit(2) && digit(1))
        mixer.set(music,98)
        precondition(send(0x0a00,.control) && mixer.level(music) == 100)
        print("OK: volume routing, conflicts, defaults reload, repeat, key-up, mute, clamp and pass-through")
    }

    static func checkBrowser() {
        let edge = "com.microsoft.edgemac"
        let other = ["bundleIdentifier":AppVolumes.music]
        let video: [String:Any] = ["bundleIdentifier":edge,"title":"晚风","playing":false]
        let item = CardPlayback(video)!
        precondition(BrowserMedia.titleMatches("(2) 晚风_哔哩哔哩", "晚风"))
        precondition(!BrowserMedia.titleMatches("晚风续集","晚风"))
        precondition(BrowserMedia.routes(for:edge,scripts:false,allowPanel:false) == [.page,.existingPanel])
        precondition(BrowserMedia.routes(for:edge,scripts:true,allowPanel:false) == [.page,.existingPanel,.script])
        precondition(BrowserMedia.routes(for:edge,scripts:true,allowPanel:true) == [.page,.existingPanel,.script,.openPanel])
        precondition(BrowserMedia.routes(for:"com.apple.Safari",scripts:true,allowPanel:true) == [.page,.script])
        precondition(BrowserMedia.mediaToolbar("控制你的音乐、视频等内容"))
        precondition(BrowserMedia.mediaToolbar("Control your music, videos, and more"))
        precondition(!BrowserMedia.mediaToolbar("播放列表"))
        precondition(BrowserMedia.sessionPanel("com.apple.Music",title:"视频",playing:true) != nil)
        precondition(BrowserMedia.sessionPanel(edge,title:"",playing:true) != nil)
        precondition(BrowserMedia.button("播放 (k)", playing:false))
        precondition(BrowserMedia.button("Pause (k)", playing:true))
        precondition(!BrowserMedia.button("播放列表", playing:false))
        precondition(BrowserMedia.target([item,item], source:nil, song:nil) == nil)
        var calls = 0
        func route(_ app: String, _ source: CardSource?, _ song: Song?) -> String? {
            precondition(app == edge && (source == nil || source == item.source && song == item.song))
            calls += 1
            return nil
        }
        if NetEaseMedia.executable != nil {
            precondition(PlayerBridge.sendShortcut(.toggle, app:edge, current:{other}, execute:{_,_ in fatalError()}, browser:route) == nil)
            precondition(calls == 1)
        }
        calls = 0
        precondition(PlayerBridge.send(.toggle, to:item.source, song:item.song!, current:{other}, execute:{_,_ in fatalError()}, browser:route) == nil)
        precondition(PlayerBridge.send(.next, to:item.source, song:item.song!, current:{other}, execute:{_,_ in fatalError()}, browser:route) != nil)
        precondition(PlayerBridge.send(.toggle, to:item.source, song:item.song!, current:{video}, execute:{_,args in
            precondition(args == ["toggle-play-pause"]); return Data()
        }, browser:route) == nil)
        precondition(calls == 1)
        print("OK: browser fallback, precise controls, no global misrouting, lyric wake schedule")
    }

    @MainActor static func checkVolumeBurst() {
        let mixer = AppVolumes()
        let id = AppVolumes.music
        let gate = DispatchSemaphore(value:0)
        var reads = 0
        var writes = [Int]()
        mixer.musicRequest = { value in
            guard let value else { reads += 1; return 40 }
            if writes.isEmpty { precondition(gate.wait(timeout:.now()+2) == .success) }
            writes.append(value)
            return value
        }
        var shown = [Int]()
        func press() { mixer.adjust(id,.up) { shown.append($0 ?? -1) } }
        func wait(_ done: () -> Bool) {
            let end = Date().addingTimeInterval(1)
            while !done() && Date() < end { RunLoop.main.run(until:Date().addingTimeInterval(0.005)) }
            precondition(done())
        }
        press()
        wait { shown == [45] }
        for _ in 0..<4 { press() }
        precondition(shown == [45,50,55,60,65])
        gate.signal()
        wait { MusicVolume.queue.sync { writes == [45,65] } }
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
        press()
        precondition(shown.last == 70)
        wait { MusicVolume.queue.sync { reads == 1 && writes == [45,65,70] } }
        print("OK: feedback before slow write, coalescing, one read per burst")
    }

    @MainActor static func checkShortcut() {
        let suite = "local.fuci.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var shortcut: Shortcut? = Shortcut(defaults: defaults) {}
        let previous = shortcut!.current!
        var routing = VolumeRouting([AppVolumes.music:1])
        precondition(routing.digit(code:kVK_ANSI_1,down:true,repeating:false,flags:.control))
        let media = NSEvent.otherEvent(with:.systemDefined,location:.zero,modifierFlags:.control,
            timestamp:0,windowNumber:0,context:nil,subtype:8,data1:0x10a00,data2:-1)!
        let converted = NSEvent(cgEvent:media.cgEvent!)!
        var triggered = false
        precondition(routing.consume(event:converted) { app,key in triggered = app == AppVolumes.music && key == .down })
        precondition(triggered)
        print("OK: system-defined volume event round trip without posting a real key")
        let volumeKeys = VolumeKeys(defaults:defaults,live:false)
        precondition(volumeKeys.menu(active:[]).items.count == 1)
        let discovery = volumeKeys.menu(active: [AppVolumes.music], registered: [AppVolumes.music, "example.short"],
                                        running: ["example.short", "example.quiet", "local.fuci.lyrics"])
        precondition(discovery.items.filter { $0.title == "Apple Music" }.count == 1)
        precondition(discovery.item(withTitle: "example.short")?.submenu != nil)
        let other = discovery.item(withTitle: "其他运行中的应用")!.submenu!
        precondition(other.items.map(\.title) == ["example.quiet"])
        precondition(other.items.first?.submenu?.item(withTitle: "绑定 ⌃1 + 媒体键") != nil)
        let menu = volumeKeys.menu(active:[AppVolumes.music])
        let music = menu.item(withTitle:"Apple Music")!.submenu!
        precondition((music.item(withTitle:"选择编号")!.view as! NSSegmentedControl).segmentCount == 10 && music.item(withTitle:"绑定 ⌃1 + 媒体键") != nil)
        for label in ["播放或暂停", "上一首", "下一首"] {
            precondition(music.items.contains { $0.title.hasPrefix(label) && $0.isEnabled })
        }
        precondition(menu.item(withTitle:"Microsoft Edge") == nil && menu.item(withTitle:"网易云音乐") == nil)
        func select(_ item: NSMenuItem) {
            precondition(item.isEnabled && NSApp.sendAction(item.action!,to:item.target,from:item))
        }
        select(music.item(withTitle:"绑定 ⌃1 + 媒体键")!)
        let restored = VolumeKeys(defaults:defaults,live:false)
        let next = restored.menu(active:[NetEaseMedia.bundleID])
        let offline = next.items.first { $0.title.contains("Apple Music") }!.submenu!
        let newApp = next.item(withTitle:"网易云音乐")!.submenu!
        precondition(newApp.item(withTitle:"绑定 ⌃2 + 媒体键") != nil)
        precondition(!(newApp.item(withTitle:"选择编号")!.view as! NSSegmentedControl).isEnabled(forSegment:0))
        let numbers = offline.item(withTitle:"更改编号")!.view as! NSSegmentedControl
        numbers.selectedSegment = 9
        precondition(numbers.sendAction(numbers.action,to:numbers.target))
        precondition(offline.items.allSatisfy { $0.submenu == nil })
        let changed = restored.menu(active:[])
        let saved = changed.items.first { $0.title.contains("⌃0") }!.submenu!
        select(saved.item(withTitle:"解除编号绑定")!)
        precondition(VolumeKeys(defaults:defaults,live:false).menu(active:[]).items.count == 1)
        print("OK: empty menu, first bind, app quit, reload, reserved numbers, change and unbind")
        for (key, code, name) in [(PlayerKey.down, kVK_ANSI_Q, "Q"), (.toggle, kVK_ANSI_T, "T"),
                                  (.previous, kVK_LeftArrow, "←"), (.next, kVK_RightArrow, "→")] {
            let action = music.items.first { $0.title.hasPrefix(key.label) }!
            let combo = KeyCombo(code:UInt32(code),flags:UInt32(cmdKey | optionKey | controlKey | shiftKey),name:name)
            let timer = Timer(timeInterval:0.1,repeats:false) { _ in
                let editor = NSApp.modalWindow as! ShortcutEditor
                precondition(editor.title == "Apple Music · " + key.label)
                editor.record(combo)
                editor.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "保存" }!.performClick(nil)
                if NSApp.modalWindow === editor { editor.close() }
            }
            RunLoop.main.add(timer,forMode:.modalPanel)
            select(action)
            precondition(defaults.stringArray(forKey:"volumeKeyboardApps") == [AppVolumes.music])
            let savedKeys = volumeKeys.menu(active:[]).items.first { $0.title.contains("Apple Music") }!.submenu!
            precondition(savedKeys.items.contains { $0.title.hasPrefix(key.label) && $0.title.contains(combo.label) })
            precondition(defaults.data(forKey: "volumeKey.\(key.rawValue).\(AppVolumes.music)") != nil)
        }
        print("OK: independent per-app playback and volume shortcut editors and preferences")
        let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
        let chosen = KeyCombo(code: UInt32(kVK_ANSI_J), flags: UInt32(controlKey | optionKey | shiftKey | cmdKey), name: "J")
        func press(_ window: NSWindow, _ code: Int, _ chars: String, _ modifiers: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: chars,
                                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))!
            window.sendEvent(event)
        }
        func edit(_ body: @escaping (NSWindow) -> Void) {
            let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
                guard let window = NSApp.modalWindow as? ShortcutEditor else { fatalError("Missing editor") }
                body(window)
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            let timeout = Timer(timeInterval: 3, repeats: false) { _ in fatalError("Editor did not close") }
            RunLoop.main.add(timeout, forMode: .modalPanel)
            shortcut!.edit()
            timeout.invalidate()
        }
        edit { w in
            @MainActor func modifiers(_ flags: NSEvent.ModifierFlags) {
                let event = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                    isARepeat: false, keyCode: UInt16(kVK_Control))!
                w.sendEvent(event)
            }
            @MainActor func shows(_ text: String) -> Bool {
                w.contentView!.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == text }
            }
            modifiers(.control)
            precondition(shows("⌃"))
            modifiers([.control,.option])
            precondition(shows("⌃⌥"))
            modifiers(.control)
            precondition(shows("⌃"))
            modifiers([])
            precondition(shows("请按下新的组合键"))
            press(w, kVK_ANSI_J, "j")
            precondition(shows("J"))
            let buttons = w.contentView!.subviews.compactMap { $0 as? NSButton }
            precondition(!buttons.first { $0.title == "保存" }!.isEnabled)
            press(w, kVK_ANSI_J, "j", flags)
            modifiers(.command)
            modifiers([])
            precondition(shows(chosen.label))
            precondition(buttons.first { $0.title == "保存" }!.isEnabled)
            modifiers(.option)
            precondition(shows("⌥") && !buttons.first { $0.title == "保存" }!.isEnabled)
            print("OK: live modifier preview, invalid key display, release retention and re-recording")
            press(w, kVK_Escape, "")
        }
        precondition(shortcut!.current == previous)
        edit { w in
            press(w, kVK_ANSI_J, "j", flags)
            press(w, kVK_Return, "\r")
        }
        precondition(shortcut!.current == chosen)
        shortcut = nil
        shortcut = Shortcut(defaults: defaults) {}
        precondition(shortcut!.current == chosen)
        let secondKey = KeyCombo(code: UInt32(kVK_ANSI_P), flags: chosen.flags, name: "P")
        var second: Shortcut? = Shortcut(defaults: defaults, forSettings: true) {}
        precondition(second!.current == nil && !second!.save(chosen))
        precondition(second!.save(secondKey), "Second hotkey failed")
        precondition(!shortcut!.save(secondKey) && shortcut!.current == chosen)
        second = nil
        var opened = false
        second = Shortcut(defaults: defaults, forSettings: true) { opened = true }
        precondition(second!.current == secondKey)
        var id = EventHotKeyID(signature: 0x46754373, id: 1)
        var event: EventRef?
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                 GetCurrentEventTime(), 0, &event) == noErr)
        defer { ReleaseEvent(event) }
        precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id) == noErr)
        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr && opened)
        var lock: Shortcut? = Shortcut(defaults: defaults, custom: Shortcut.lockBinding) {}
        let lockCombo = KeyCombo(code: UInt32(kVK_ANSI_U), flags: chosen.flags, name: "U")
        precondition(lock!.current == nil && lock!.save(lockCombo))
        precondition(!lock!.save(chosen) && !lock!.save(secondKey) && lock!.current == lockCombo)
        lock = nil
        lock = Shortcut(defaults: defaults, custom: Shortcut.lockBinding) {}
        precondition(lock!.current == lockCombo)
        lock!.clearOptionalKey()
        precondition(lock!.current == nil && defaults.data(forKey: "lockShortcut") == nil)
        precondition(second!.current == secondKey && shortcut!.current == chosen)
        print("OK: optional lyric lock shortcut, conflicts, reload and clear")
        second!.clearOptionalKey()
        precondition(second!.current == nil && defaults.data(forKey: "settingsShortcut") == nil)
        print("OK: independent global hotkeys, conflicts, dispatch, persistence and removal")
        var occupied: EventHotKeyRef?
        let reserved = EventHotKeyID(signature: 0x74657374, id: 8)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_K), chosen.flags, reserved, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &occupied)
        precondition(result == noErr)
        defer { if let occupied { UnregisterEventHotKey(occupied) } }
        edit { w in
            press(w, kVK_ANSI_K, "k", flags)
            press(w, kVK_Return, "\r")
            precondition(w.contentView!.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("已占用") })
            press(w, kVK_Escape, "")
        }
        precondition(shortcut!.current == chosen)
        edit { w in
            let reset = w.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "恢复默认" }!
            reset.performClick(nil)
            precondition(w.contentView!.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == KeyCombo.standard.label })
            press(w, kVK_Escape, "")
        }
        precondition(shortcut!.save(previous))
        print("OK: modal recorder, invalid input, cancel, save, reload, conflict retention, default button and restore")
    }
}
