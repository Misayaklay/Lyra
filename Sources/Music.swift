import AppKit

struct Playback: Codable {
    var song: Song?
    var position: Double = 0
    var playing = false
    var timestamp = ProcessInfo.processInfo.systemUptime
    var error: Int?
    var player: Player = .apple
    var speed: Double = 1
    func seconds(now: Double = ProcessInfo.processInfo.systemUptime) -> Double {
        position + (playing ? max(0, now - timestamp) * speed : 0)
    }
}

// Use a separate process so permission prompts and a busy Music app never block drawing.
enum Monitor {
    static let source = """
    if application id "com.apple.Music" is not running then return {"closed"}
    tell application id "com.apple.Music"
        set playStatus to player state
        if playStatus is stopped then return {"idle"}
        set thisTrack to current track
        set songTitle to name of thisTrack
        set songArtist to ""
        set songAlbum to ""
        set songDuration to 0
        try
            set songArtist to artist of thisTrack
        end try
        try
            set songAlbum to album of thisTrack
        end try
        try
            set songDuration to duration of thisTrack
        end try
        return {"song", songTitle, songArtist, songAlbum, songDuration, playStatus is playing, player position}
    end tell
    """
    static func sample(_ script: NSAppleScript) -> Playback {
        var info: NSDictionary?
        let reply = script.executeAndReturnError(&info)
        if let n = info?[NSAppleScript.errorNumber] as? Int { return Playback(error: n) }
        guard reply.numberOfItems == 7, let name = reply.atIndex(2)?.stringValue, !name.isEmpty else {
            return Playback()
        }
        let song = Song(title: name, artist: reply.atIndex(3)?.stringValue ?? "",
                        album: reply.atIndex(4)?.stringValue ?? "", duration: reply.atIndex(5)?.doubleValue ?? 0)
        return Playback(song: song, position: reply.atIndex(7)?.doubleValue ?? 0,
                        playing: reply.atIndex(6)?.booleanValue ?? false)
    }
    static func run() {
        guard let script = NSAppleScript(source: source) else { exit(1) }
        let parent = getppid()
        while getppid() == parent && parent != 1 {
            let delay: Double = autoreleasepool {
                let state = sample(script)
                if var data = try? JSONEncoder().encode(state) {
                    data.append(10)
                    try? FileHandle.standardOutput.write(contentsOf: data)
                }
                if state.error == -1743 { return 5 }
                return state.playing ? 0.8 : (state.song == nil ? 1.8 : 1.0)
            }
            Thread.sleep(forTimeInterval: delay)
        }
    }
}

final class MusicReader {
    private var worker: Process?
    var update: ((Playback) -> Void)?
    func start() {
        guard worker == nil else { return }
        let p = Process(), pipe = Pipe()
        p.executableURL = Bundle.main.executableURL
        p.arguments = ["--monitor"]
        p.standardOutput = pipe
        worker = p
        do { try p.run() } catch {
            worker = nil
            update?(Playback(error: -1))
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            Self.consume(pipe.fileHandleForReading) { state in
                DispatchQueue.main.async { [weak self] in
                    if self?.worker === p { self?.update?(state) }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.worker === p else { return }
                self.worker = nil
                self.update?(Playback(error: -1))
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() }
            }
        }
    }

    static func consume(_ input: FileHandle, onUpdate: (Playback) -> Void) {
        var buffer = Data()
        let decoder = JSONDecoder()
        // The reader task lives as long as the monitor. Drain Foundation's
        // temporary pipe buffers on each read, even when no frame is complete.
        while true {
            let hasData = autoreleasepool {
                let data = input.availableData
                guard !data.isEmpty else { return false }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 10) {
                    if let state = try? decoder.decode(Playback.self, from: buffer[..<newline]) {
                        onUpdate(state)
                    }
                    buffer.removeSubrange(...newline)
                }
                return true
            }
            if !hasData { break }
        }
    }

    func stop() {
        if let worker, worker.isRunning { worker.terminate() }
        worker = nil
    }
}
