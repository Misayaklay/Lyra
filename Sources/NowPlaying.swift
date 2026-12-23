import AppKit

enum Transport: Equatable {
    case previous, toggle, next, seek(Double)

    var apple: String {
        switch self {
        case .previous: return "previous track"
        case .toggle: return "playpause"
        case .next: return "next track"
        case .seek(let value): return "set player position to " + String(value)
        }
    }
    var media: [String] {
        switch self {
        case .previous: return ["previous-track"]
        case .toggle: return ["toggle-play-pause"]
        case .next: return ["next-track"]
        case .seek(let value): return ["seek", String(value)]
        }
    }
}

// Keep system media out of the lyrics router and online song matching.
enum CardSource: Equatable {
    case apple, netease
    case system(bundle: String, item: String)

    var bundle: String {
        switch self {
        case .apple: return "com.apple.Music"
        case .netease: return NetEaseMedia.bundleID
        case .system(let id, _): return id
        }
    }
    var name: String {
        switch self {
        case .apple: return Player.apple.rawValue
        case .netease: return Player.netease.rawValue
        case .system:
            return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.localizedName
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.deletingPathExtension().lastPathComponent
                ?? bundle
        }
    }
}

struct CardPlayback {
    let source: CardSource
    let song: Song?
    let playing: Bool
    let position: Double?
    let speed: Double
    let timestamp: Double

    init(_ music: Playback) {
        if music.player == .apple { source = .apple }
        else if music.player == .netease { source = .netease }
        else { source = .system(bundle: music.player.bundle, item: music.song?.title ?? "") }
        song = music.song
        playing = music.playing
        position = music.position
        speed = music.speed
        timestamp = music.timestamp
    }

    init?(_ item: [String: Any], now: Double = Date().timeIntervalSince1970) {
        func text(_ key: String) -> String {
            (item[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func seconds(_ key: String) -> Double? {
            guard let n = (item[key] as? NSNumber)?.doubleValue, n.isFinite, n >= 0 else { return nil }
            return n / 1e6
        }
        let parent = text("parentApplicationBundleIdentifier")
        let id = parent.isEmpty ? text("bundleIdentifier") : parent
        guard !id.isEmpty else { return nil }
        let identity = text("contentItemIdentifier")
        source = .system(bundle: id, item: identity.isEmpty ? ((item["uniqueIdentifier"] as? NSNumber)?.stringValue ?? text("title")) : identity)
        let duration = seconds("durationMicros") ?? 0
        let title = text("title")
        song = Song(title: title.isEmpty ? "正在播放" : title, artist: text("artist"),
                    album: text("album"), duration: duration < 31_536_000 ? duration : 0)
        let rate = (item["playbackRate"] as? NSNumber)?.doubleValue ?? 1
        playing = item["playing"] as? Bool ?? (rate > 0)
        speed = rate > 0 && rate.isFinite ? rate : 1
        var elapsed = seconds("elapsedTimeMicros") ?? seconds("elapsedTimeNowMicros")
        if playing {
            if let measured = seconds("elapsedTimeNowMicros") { elapsed = measured }
            else if let last = seconds("timestampEpochMicros"), last > 0, let at = elapsed {
                elapsed = at + max(0, now - last) * speed
            }
        }
        position = elapsed
        timestamp = ProcessInfo.processInfo.systemUptime
    }

    func seconds() -> Double {
        (position ?? 0) + (playing ? max(0, ProcessInfo.processInfo.systemUptime - timestamp) * speed : 0)
    }
}

enum PlayerBridge {
    static let queue = DispatchQueue(label: "local.fuci.transport", qos: .userInitiated)

    // Run Apple events on the main thread of a short-lived helper, as with Monitor.
    static func appleHelper(_ args: [String]) -> Bool {
        guard let verb = args.first else { return false }
        let statement: String
        switch verb {
        case "volume": statement = "return sound volume"
        case "set-volume":
            guard args.count == 2, let value = Int(args[1]), (0...100).contains(value) else { return false }
            statement = "set sound volume to " + String(value)
        case "artwork": statement = "return raw data of artwork 1 of current track"
        case "previous-track": statement = Transport.previous.apple
        case "next-track": statement = Transport.next.apple
        case "toggle-play-pause": statement = Transport.toggle.apple
        case "seek":
            guard args.count == 2, let value = Double(args[1]), value.isFinite, value >= 0 else { return false }
            statement = Transport.seek(value).apple
        default: return false
        }
        let source = """
        if application id "com.apple.Music" is not running then error number -600
        tell application id "com.apple.Music"
            \(statement)
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return false }
        var error: NSDictionary?
        let reply = script.executeAndReturnError(&error)
        guard error == nil else { return false }
        if verb == "volume" { FileHandle.standardOutput.write(Data(String(reply.int32Value).utf8)) }
        if verb == "artwork" { FileHandle.standardOutput.write(reply.data) }
        return true
    }

    static func run(_ path: String?, _ args: [String]) -> Data? {
        run(path, args, input: nil)
    }

    static func run(_ path: String?, _ args: [String], input: Data?) -> Data? {
        guard let path else { return nil }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        let stdin = input.map { _ in Pipe() }
        if let stdin { p.standardInput = stdin }
        do { try p.run() } catch { return nil }
        if let input, let stdin {
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
            if p.isRunning { p.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    static func systemItem(artwork: Bool = false) -> [String: Any]? {
        var args = ["get", "--allow-missing-title", "--micros", "--now"]
        if !artwork { args.append("--no-artwork") }
        guard let data = run(NetEaseMedia.executable, args) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func matches(_ item: [String: Any], _ player: CardSource, _ song: Song) -> Bool {
        if case .system = player {
            guard let live = CardPlayback(item) else { return false }
            return live.source == player && live.song?.title == song.title && live.song?.artist == song.artist
        }
        let id = player.bundle
        return (item["bundleIdentifier"] as? String == id || item["parentApplicationBundleIdentifier"] as? String == id)
            && (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == song.title
            && (song.artist.isEmpty || item["artist"] as? String == song.artist)
    }

    static func sessions(for id: String, artwork: Bool = false) -> [[String: Any]] {
        var args = ["get", "--bundle-id=" + id, "--allow-missing-title", "--micros", "--now"]
        if !artwork { args.append("--no-artwork") }
        guard let data = run(NetEaseMedia.executable, args),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return items
    }

    static func artwork(_ player: CardSource, _ song: Song) -> Data? {
        let id = player.bundle
        let list = sessions(for: id, artwork: true)
        if let raw = list.first(where: { matches($0, player, song) })?["artworkData"] as? String,
           let image = Data(base64Encoded: raw), !image.isEmpty { return image }
        guard id == "com.apple.Music" else { return nil }
        return run(Bundle.main.executablePath, ["--transport", "artwork"])
    }

    // A numbered shortcut targets an app even if its track changed since opening the menu.
    // Never send a global command to a different Now Playing owner.
    static func sendShortcut(_ command: Transport, app: String,
                             current: () -> [String: Any]? = { systemItem() },
                             execute: (String?, [String]) -> Data? = run,
                             browser: (String, CardSource?, Song?) -> String? = BrowserMedia.toggle) -> String? {
        if app == AppVolumes.music {
            return execute(Bundle.main.executablePath, ["--transport"] + command.media) == nil
                ? "请检查音乐自动化权限" : nil
        }
        guard let tool = NetEaseMedia.executable else { return "需要 media-control" }
        guard let item = current(), CardPlayback(item)?.source.bundle == app else {
            if command == .toggle && BrowserMedia.ids.contains(app) { return browser(app, nil, nil) }
            return "请先在该应用中播放"
        }
        return execute(tool, command.media) == nil ? "播放控制不可用" : nil
    }

    static func send(_ command: Transport, to player: CardSource, song: Song,
                     current: () -> [String: Any]? = { systemItem() },
                     execute: (String?, [String]) -> Data? = run,
                     browser: (String, CardSource?, Song?) -> String? = BrowserMedia.toggle) -> String? {
        if player.bundle == "com.apple.Music" {
            if case .system = player, !sessions(for: player.bundle).contains(where: { matches($0, player, song) }) {
                return "当前曲目已变化"
            }
            return execute(Bundle.main.executablePath, ["--transport"] + command.media) == nil ? "请检查音乐自动化权限" : nil
        }
        guard let item = current(), matches(item, player, song) else {
            if command == .toggle && BrowserMedia.ids.contains(player.bundle) {
                return browser(player.bundle, player, song)
            }
            return "请先在播放器中操作"
        }
        return execute(NetEaseMedia.executable, command.media) == nil ? "播放控制不可用" : nil
    }
}

final class ProgressTrack: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }
    var drag: ((Double, Bool) -> Void)?
    var generation = 0
    var enabled = false
    override func draw(_ dirtyRect: NSRect) {
        let rect = NSRect(x: 0, y: bounds.midY - 2, width: bounds.width, height: 4)
        let path = NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2)
        NSColor.labelColor.withAlphaComponent(0.13).setFill()
        path.fill()
        path.addClip()
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: rect.minY, width: rect.width * fraction, height: 4),
                     xRadius: 2, yRadius: 2).fill()
    }
    override func mouseDown(with event: NSEvent) {
        guard enabled, let window else { return }
        let initialGeneration = generation
        var current = event
        while enabled && initialGeneration == generation {
            let final = current.type == .leftMouseUp
            let x = convert(current.locationInWindow, from: nil).x
            drag?(min(1, max(0, x / bounds.width)), final)
            guard !final, let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { break }
            current = next
        }
    }
}

final class MediaRow: NSView {
    let cover = NSImageView(), badge = NSImageView()
    let title = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: "")
    let toggle = NSButton(), next = NSButton()
    static let height: CGFloat = 102
    let volume = VolumeBar(frame: NSRect(x: 14, y: 8, width: 300, height: 24))
    var state: CardPlayback
    var action: ((Transport, CardSource, Song) -> Void)?
    private var originalDetail = ""

    init(_ media: CardPlayback, load: @escaping (CardSource, Song) -> Data?) {
        state = media
        super.init(frame: NSRect(x: 0, y: 0, width: 328, height: Self.height))
        cover.frame = NSRect(x: 15, y: 44, width: 42, height: 42)
        cover.imageScaling = .scaleProportionallyUpOrDown
        cover.wantsLayer = true
        cover.layer?.cornerRadius = 9
        cover.layer?.masksToBounds = true
        addSubview(cover)
        badge.frame = NSRect(x: 39, y: 40, width: 22, height: 22)
        badge.imageScaling = .scaleProportionallyUpOrDown
        let app = media.source.name
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: media.source.bundle) {
            cover.image = NSWorkspace.shared.icon(forFile: url.path)
            badge.image = cover.image
        } else { cover.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: app) }
        badge.isHidden = true
        badge.toolTip = app
        addSubview(badge)
        for label in [title, detail] {
            label.frame = NSRect(x: 71, y: label === title ? 64 : 46, width: 174, height: 19)
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.font = .systemFont(ofSize: label === title ? 13 : 12, weight: .semibold)
            label.textColor = label === title ? .labelColor : .secondaryLabelColor
            addSubview(label)
        }
        for b in [toggle, next] {
            b.frame = NSRect(x: b === toggle ? 246 : 282, y: 45, width: 36, height: 40)
            b.isBordered = false
            b.title = ""
            b.imagePosition = .imageOnly
            b.target = self
            b.action = #selector(tap(_:))
            addSubview(b)
        }
        volume.bind(media.source)
        addSubview(volume)
        icon(next, "forward.fill", "下一项")
        update(media, initial: true)
        if let song = media.song {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let data = load(media.source, song)
                DispatchQueue.main.async { [weak self] in
                    guard let self, let data, let image = NSImage(data: data) else { return }
                    self.cover.image = image
                    self.badge.isHidden = false
                }
            }
        }
    }
    required init?(coder: NSCoder) { nil }
    private func icon(_ button: NSButton, _ symbol: String, _ hint: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)?
            .withSymbolConfiguration(.init(pointSize: button === toggle ? 19 : 16, weight: .bold))
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = state.source.name + " · " + hint
        button.setAccessibilityLabel(button.toolTip)
    }
    func update(_ media: CardPlayback, initial: Bool = false) {
        let changed = initial || state.playing != media.playing
        state = media
        if changed { icon(toggle, media.playing ? "pause.fill" : "play.fill", media.playing ? "暂停" : "播放") }
        if initial {
            title.stringValue = media.song?.title ?? ""
            title.toolTip = title.stringValue
            originalDetail = [media.song?.artist,media.song?.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " – ")
            if originalDetail.isEmpty { originalDetail = media.source.name }
            detail.stringValue = originalDetail
            detail.toolTip = originalDetail
        }
    }
    @objc private func tap(_ button: NSButton) {
        if let song = state.song { action?(button === toggle ? .toggle : .next, state.source, song) }
    }
    func failed(_ message: String) {
        detail.stringValue = message
        DispatchQueue.main.asyncAfter(deadline: .now()+2) { [weak self] in
            guard let self else { return }
            self.detail.stringValue = self.originalDetail
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        if frame.minY > 0 {
            NSColor.separatorColor.setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        }
    }
}

final class NowPlayingPanel: NSPanel, NSWindowDelegate {
    private let sound = SoundStrip()
    private let volume = VolumeBar(frame: NSRect(x: 14, y: 9, width: 300, height: 24))
    private let cover = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let artist = NSTextField(labelWithString: "")
    private let elapsed = NSTextField(labelWithString: "")
    private let remaining = NSTextField(labelWithString: "")
    private let track = ProgressTrack()
    private let back = NSButton(), play = NSButton(), next = NSButton()
    private var state = CardPlayback(Playback())
    var musicFallback: (() -> Playback)?
    private var polling = false
    private var nextPoll = Date.distantPast
    private var session = 0

    private let list = NSScrollView()
    private let stack = NSView()
    private(set) var rows: [MediaRow] = []
    private var scanned = Date.distantPast
    private var known = Set<String>()

    static func runningIDs() -> [String] {
        let apps = NSWorkspace.shared.runningApplications
        return Set(apps.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleIdentifier })
            .subtracting(["com.apple.finder","local.fuci.lyrics"]).sorted()
    }

    static func collect(_ ids: [String]) -> [CardPlayback] {
        var values: [CardPlayback] = []
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: min(4, ids.count)) { worker in
            for index in stride(from: worker, to: ids.count, by: 4) {
                let found = PlayerBridge.sessions(for: ids[index]).compactMap { CardPlayback($0) }
                lock.lock()
                values.append(contentsOf: found)
                lock.unlock()
            }
        }
        if let item = PlayerBridge.systemItem(), let current = CardPlayback(item),
           !values.contains(where: { $0.source == current.source ||
               ($0.source.bundle == current.source.bundle && $0.song?.title == current.song?.title) }) {
            values.append(current)
        }
        return values
    }

    func poll() {
        guard !sound.expanded, let fallback = musicFallback, !polling, isVisible, Date() >= nextPoll else { return }
        guard NetEaseMedia.executable != nil else {
            nextPoll = Date().addingTimeInterval(0.5)
            update(CardPlayback(fallback()))
            return
        }
        polling = true
        let token = session
        let full = Date().timeIntervalSince(scanned) > 3
        if full { scanned = Date() }
        let ids = full ? Self.runningIDs() : Array(known)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let media = Self.collect(ids)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.session == token else { return }
                self.polling = false
                self.nextPoll = Date().addingTimeInterval(0.7)
                guard self.isVisible else { return }
                self.known = Set(media.map { $0.source.bundle })
                self.showSessions(media, fallback: fallback())
            }
        }
    }

    func showSessions(_ media: [CardPlayback], fallback: Playback) {
        var items: [CardPlayback] = []
        for value in media where !items.contains(where: { $0.source == value.source }) {
            items.append(value)
        }
        let music = CardPlayback(fallback)
        if music.song != nil && !items.contains(where: { $0.source.bundle == music.source.bundle }) {
            items.append(music)
        }
        items.sort {
            let a = $0.source.bundle, b = $1.source.bundle
            if a == b { return ($0.song?.title ?? "") < ($1.song?.title ?? "") }
            if a == "com.apple.Music" { return true }
            if b == "com.apple.Music" { return false }
            return a < b
        }
        guard items.count > 1 else {
            let switching = !rows.isEmpty
            if switching {
                rows.forEach { $0.removeFromSuperview() }
                rows = []
                list.isHidden = true
                contentView?.subviews.filter { $0 !== list && $0 !== sound }.forEach { $0.isHidden = false }
                resizeCard(180)
            }
            update(items.first ?? music, force: switching)
            return
        }
        if rows.isEmpty {
            generation += 1
            track.generation = generation
            contentView?.subviews.filter { $0 !== list && $0 !== sound }.forEach { $0.isHidden = true }
            list.isHidden = false
        }
        let old = rows
        rows = items.map { item in
            if let row = old.first(where: { $0.state.source == item.source && $0.state.song?.title == item.song?.title && $0.state.song?.artist == item.song?.artist && $0.state.song?.album == item.song?.album }) {
                row.update(item)
                return row
            }
            let row = MediaRow(item, load: loadCover)
            row.action = { [weak self] in self?.command?($0,$1,$2) }
            return row
        }
        if old == rows { return }
        for row in old where !rows.contains(row) { row.removeFromSuperview() }
        let height = CGFloat(rows.count) * MediaRow.height
        resizeCard(min(510, height))
        list.frame = NSRect(x:0,y:0,width:328,height:min(510,height))
        stack.frame = NSRect(x: 0, y: 0, width: 328, height: height)
        for (i,row) in rows.enumerated() {
            if row.superview == nil { stack.addSubview(row) }
            row.setFrameOrigin(NSPoint(x: 0, y: height - CGFloat(i+1) * MediaRow.height))
            row.needsDisplay = true
        }
        if old.isEmpty { stack.scroll(NSPoint(x: 0, y: height - list.bounds.height)) }
    }

    private func resizeCard(_ mediaHeight: CGFloat) {
        let mediaHeight = sound.expanded ? 0 : mediaHeight
        for view in contentView?.subviews ?? [] where view !== sound {
            view.isHidden = sound.expanded || (view === list ? rows.isEmpty : !rows.isEmpty)
        }
        let height = mediaHeight + SoundStrip.height + sound.extra
        defer { sound.frame = NSRect(x: 0, y: mediaHeight, width: 328, height: SoundStrip.height + sound.extra) }
        guard frame.height != height else { return }
        var rect = frame
        rect.origin.y = frame.maxY - height
        rect.size.height = height
        setFrame(rect, display: true)
    }

    func accepts(_ source: CardSource, _ song: Song) -> Bool {
        guard isVisible else { return false }
        if !rows.isEmpty { return rows.contains { $0.state.source == source && $0.state.song == song } }
        return state.source == source && state.song == song
    }
    private var timer: Timer?
    private var scrubbing = false
    private var pendingUntil = Date.distantPast
    private var generation = 0
    var loadCover: (CardSource, Song) -> Data? = PlayerBridge.artwork
    var settings: (() -> Void)?
    var command: ((Transport, CardSource, Song) -> Void)?
    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 328, height: 180 + SoundStrip.height),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        title = "Lyra · 正在播放"
        delegate = self
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        bg.material = .popover
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 18
        bg.layer?.masksToBounds = true
        bg.layer?.borderWidth = 0.7
        bg.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        contentView = bg
        list.drawsBackground = false
        list.hasVerticalScroller = true
        list.scrollerStyle = .overlay
        list.autohidesScrollers = true
        list.documentView = stack
        list.isHidden = true
        bg.addSubview(sound)
        sound.resize = { [weak self] in
            guard let self else { return }
            let media: CGFloat = self.rows.isEmpty ? 180 : min(510, CGFloat(self.rows.count) * MediaRow.height)
            self.resizeCard(media)
            self.list.frame = NSRect(x: 0, y: 0, width: 328, height: media)
        }
        bg.addSubview(list)
        bg.addSubview(volume)
        cover.frame = NSRect(x: 15, y: 47, width: 118, height: 118)
        cover.imageScaling = .scaleProportionallyUpOrDown
        cover.wantsLayer = true
        cover.layer?.cornerRadius = 9
        cover.layer?.masksToBounds = true
        cover.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.18).cgColor
        bg.addSubview(cover)
        func label(_ field: NSTextField, _ x: Int, _ y: Int, _ w: Int, _ size: CGFloat) {
            field.frame = NSRect(x: x, y: y, width: w, height: 19)
            field.font = size == 11 ? .monospacedDigitSystemFont(ofSize: size, weight: .medium)
                                   : .systemFont(ofSize: size, weight: .semibold)
            field.textColor = field === nameField ? .labelColor : .secondaryLabelColor
            field.maximumNumberOfLines = 1
            field.lineBreakMode = .byTruncatingTail
            bg.addSubview(field)
        }
        label(nameField, 146, 144, 145, 14)
        label(artist, 146, 127, 145, 12)
        label(elapsed, 146, 42, 78, 11)
        label(remaining, 236, 42, 78, 11)
        remaining.alignment = .right
        track.frame = NSRect(x: 148, y: 58, width: 164, height: 16)
        track.toolTip = "点击或拖动以调整播放进度"
        track.drag = { [weak self] value, final in
            guard let self, let song = self.state.song, song.duration > 0 else { return }
            self.scrubbing = !final
            self.render(value * song.duration)
            if final {
                self.pendingUntil = Date().addingTimeInterval(0.85)
                self.command?(.seek(value * song.duration), self.state.source, song)
            }
        }
        bg.addSubview(track)
        for (i, button) in [back, play, next, NSButton()].enumerated() {
            button.tag = i
            button.isBordered = false
            button.title = ""
            button.frame = i == 3 ? NSRect(x: 290, y: 133, width: 26, height: 30)
                                  : NSRect(x: 147 + i * 62, y: 79, width: 42, height: 40)
            button.target = self
            button.action = #selector(tap(_:))
            setSymbol(button, ["backward.fill","play.fill","forward.fill","waveform"][i],
                      ["上一首","播放","下一首","歌词设置"][i])
            bg.addSubview(button)
        }
    }

    private func setSymbol(_ b: NSButton, _ symbol: String, _ hint: String) {
        let size: CGFloat = b.tag == 3 ? 14 : (b === play ? 20 : 16)
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
        b.imagePosition = .imageOnly
        b.contentTintColor = b.tag == 3 ? .secondaryLabelColor : .labelColor
        b.toolTip = hint
        b.setAccessibilityLabel(hint)
    }

    @objc private func tap(_ sender: NSButton) {
        if sender.tag == 3 { dismiss(); settings?(); return }
        guard let song = state.song else { return }
        command?([Transport.previous, .toggle, .next][sender.tag], state.source, song)
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, min(seconds, 31_536_000)))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func render(_ seconds: Double) {
        let duration = state.song?.duration ?? 0
        let time = max(0, duration > 0 ? min(seconds, duration) : seconds)
        elapsed.stringValue = Self.clock(time)
        remaining.stringValue = duration > 0 ? "−" + Self.clock(ceil(duration - time)) : "−−:−−"
        track.fraction = duration > 0 ? time / duration : 0
    }

    private func refreshTime() {
        guard rows.isEmpty, !scrubbing && Date() >= pendingUntil else { return }
        if state.position == nil {
            track.fraction = 0
            elapsed.stringValue = "−−:−−"
            remaining.stringValue = "−−:−−"
        } else { render(state.seconds()) }
    }

    func update(_ value: CardPlayback, force: Bool = false) {
        let changed = force || state.source != value.source || state.song?.title != value.song?.title
            || state.song?.artist != value.song?.artist || state.song?.album != value.song?.album
        let playingChanged = force || state.playing != value.playing
        state = value
        if changed || playingChanged {
            setSymbol(play, value.playing ? "pause.fill" : "play.fill", value.playing ? "暂停" : "播放")
        }
        track.enabled = (value.song?.duration ?? 0) > 0 && value.position != nil
        if changed {
            generation += 1
            track.generation = generation
            pendingUntil = .distantPast
            scrubbing = false
            let song = value.song
            volume.bind(song == nil ? nil : value.source)
            nameField.stringValue = song?.title ?? "暂无播放"
            let detail = [song?.artist, song?.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " – ")
            artist.stringValue = song == nil ? "等待播放器" : (detail.isEmpty ? value.source.name : detail)
            artist.toolTip = artist.stringValue
            nameField.toolTip = nameField.stringValue
            for b in [back,play,next] { b.isEnabled = song != nil }
            cover.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "暂无封面")?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .medium))
            if case .system = value.source, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: value.source.bundle) {
                cover.image = NSWorkspace.shared.icon(forFile: url.path)
            }
            if let song {
                let token = generation
                let load = loadCover
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let data = load(value.source, song)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == token, let data, let image = NSImage(data: data) else { return }
                        self.cover.image = image
                    }
                }
            }
        }
        refreshTime()
    }

    func failed(_ source: CardSource, _ message: String) {
        if let row = rows.first(where: { $0.state.source == source }) { row.failed(message); return }
        pendingUntil = .distantPast
        artist.stringValue = message
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.generation == token else { return }
            self.artist.stringValue = self.artist.toolTip ?? ""
        }
    }

    func showOutputDevices() { sound.expand() }
    func present(_ value: Playback, near point: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        setFrameOrigin(NSPoint(x: min(max(bounds.minX, point.x - frame.width/2), bounds.maxX - frame.width),
                               y: min(bounds.maxY - frame.height, max(bounds.minY, point.y - frame.height - 5))))
        session += 1
        sound.refresh(force: true)
        scanned = .distantPast
        polling = false
        nextPoll = .distantPast
        update(CardPlayback(musicFallback != nil && NetEaseMedia.executable != nil ? Playback() : value), force: true)
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        poll()
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.sound.refresh()
            guard self?.sound.expanded == false else { return }
            self?.refreshTime(); self?.poll(); AppVolumes.shared.readMusic() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }
    func dismiss() {
        session += 1
        generation += 1
        timer?.invalidate()
        timer = nil
        orderOut(nil)
        sound.collapse()
        if !rows.isEmpty { showSessions([], fallback: Playback()) }
    }
    func windowDidResignKey(_ notification: Notification) { dismiss() }
    override func cancelOperation(_ sender: Any?) { dismiss() }
}
