import AppKit

enum Player: String, Codable {
    case apple = "Apple Music"
    case netease = "网易云音乐"
}

// Only a playback start or a track change takes priority over an already playing source.
struct PlaybackRouter {
    private var latest: [Player: Playback] = [:]
    private var selected: Player = .apple

    mutating func receive(_ state: Playback) -> Playback {
        let player = state.player
        let previous = latest[player]
        latest[player] = state
        let other: Player = player == .apple ? .netease : .apple
        if state.song != nil && state.playing &&
            (previous?.playing != true || previous?.song != state.song) {
            selected = player
        } else if latest[selected]?.playing != true {
            if latest[other]?.playing == true { selected = other }
            else if state.playing && state.song != nil { selected = player }
            else if latest[selected]?.song == nil {
                if state.song != nil { selected = player }
                else if latest[other]?.song != nil { selected = other }
                else { selected = .apple }
            }
        }
        return latest[selected] ?? Playback()
    }
}

enum NetEaseMedia {
    static let bundleID = "com.netease.163music"
    static let executable = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    private struct Snapshot: Decodable {
        let bundleIdentifier: String?
        let parentApplicationBundleIdentifier: String?
        let title: String?
        let artist: String?
        let album: String?
        let playing: Bool?
        let playbackRate: Double?
        let elapsedTimeMicros: Double?
        let elapsedTimeNowMicros: Double?
        let timestampEpochMicros: Double?
        let durationMicros: Double?
    }

    static func decode(_ data: Data, now: Double = Date().timeIntervalSince1970) -> Playback? {
        guard let snapshots = try? JSONDecoder().decode([Snapshot].self, from: data) else { return nil }
        let tracks = snapshots.filter {
            ($0.bundleIdentifier == bundleID || $0.parentApplicationBundleIdentifier == bundleID)
            && !($0.title ?? "").isEmpty
        }
        guard let track = tracks.first(where: { $0.playing == true }) ?? tracks.first,
              let name = track.title, track.elapsedTimeMicros != nil || track.elapsedTimeNowMicros != nil else { return nil }
        let duration = (track.durationMicros ?? 0) / 1e6
        let rate = track.playbackRate ?? 1
        let playing = track.playing ?? (rate > 0)
        let speed = rate > 0 ? rate : 1
        var position = (track.elapsedTimeMicros ?? track.elapsedTimeNowMicros ?? 0) / 1e6
        if playing {
            if let measured = track.elapsedTimeNowMicros { position = measured / 1e6 }
            else if let stamp = track.timestampEpochMicros, stamp > 0 {
                position += max(0, now - stamp / 1e6) * speed
            }
        }
        guard duration >= 0, duration < 86400, position >= 0, position < 86400 else { return nil }
        let song = Song(title: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        artist: track.artist ?? "", album: track.album ?? "", duration: duration)
        return Playback(song: song, position: duration > 0 ? min(duration, position) : position,
                        playing: playing, player: .netease, speed: speed)
    }

    static func read() -> Playback? {
        guard let executable else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["get", "--bundle-id=" + bundleID, "--no-artwork", "--micros", "--now"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
            if process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return decode(data)
    }
}

final class NetEaseReader {
    private var timer: Timer?
    private var inFlight = false
    private var misses = 0
    private var hadSong = false
    var update: ((Playback) -> Void)?

    func start() {
        guard timer == nil, NetEaseMedia.executable != nil else { return }
        let timer = Timer(timeInterval: 0.85, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 0.1
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        poll()
    }
    func stop() { timer?.invalidate(); timer = nil }
    private func poll() {
        guard !inFlight else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: NetEaseMedia.bundleID).isEmpty else {
            if hadSong { update?(Playback(player: .netease)); hadSong = false }
            return
        }
        inFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = NetEaseMedia.read()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.timer != nil else { return }
                self.inFlight = false
                if let state {
                    self.misses = 0
                    self.hadSong = true
                    self.update?(state)
                } else if self.hadSong {
                    self.misses += 1
                    if self.misses >= 3 {
                        self.hadSong = false
                        self.update?(Playback(player: .netease))
                    }
                }
            }
        }
    }
}

enum NetEaseLyrics {
    static let source = "网易云音乐"
    static func file(_ song: Song) -> URL {
        Library.file(song, local: false).deletingLastPathComponent().appendingPathComponent("netease-" + song.key + ".lrc")
    }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config)
    }()
    private static func request(_ path: String, _ params: [String: String]) async throws -> Data {
        try Task.checkCancellation()
        var parts = URLComponents(string: "https://music.163.com/api/" + path)!
        parts.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw LyricsError.service }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { throw LyricsError.service }
        return data
    }

    static func match(_ data: Data, song: Song) -> Int? {
        typealias Object = [String: Any]
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
              let results = json["result"] as? Object, let list = results["songs"] as? [Object] else { return nil }
        let title = Match.normalized(song.title), artist = Match.normalized(song.artist), album = Match.normalized(song.album)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        var best: Int?, bestScore = -Double.infinity
        for row in list {
            guard let id = row["id"] as? Int, id > 0,
                  let name = row["name"] as? String, Match.normalized(name) == title,
                  let artists = row["artists"] as? [Object], let millis = row["duration"] as? Double else { continue }
            let performers = artists.compactMap { ($0["name"] as? String).map(Match.normalized) }.filter { !$0.isEmpty }
            let exact = performers.joined() == artist
            guard exact || performers.contains(artist) else { continue }
            let delta = song.duration > 0 ? abs(song.duration - millis / 1000) : 0
            guard delta <= 4 else { continue }
            let record = (row["album"] as? Object)?["name"] as? String ?? ""
            let score = (exact ? 6.0 : 0) + (!album.isEmpty && Match.normalized(record) == album ? 3.0 : 0) - delta
            if score > bestScore { best = id; bestScore = score }
        }
        return best
    }

    static func online(_ song: Song) async throws -> String {
        guard !song.artist.isEmpty else { throw LyricsError.noMatch }
        let lead = song.artist.components(separatedBy: CharacterSet(charactersIn: "/、,，&")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? song.artist
        var queries = [song.title + " " + lead]
        let simple = Match.simplified(queries[0])
        if simple != queries[0] { queries.append(simple) }
        var matched: Int?
        for query in queries {
            let search = try await request("search/get/web", ["s": query, "type":"1", "offset":"0", "limit":"15"])
            if let id = match(search, song: song) { matched = id; break }
        }
        guard let id = matched else { throw LyricsError.noMatch }
        let response = try await request("song/lyric", ["id": String(id), "lv":"1", "kv":"1", "tv":"-1"])
        guard let obj = try JSONSerialization.jsonObject(with: response) as? [String: Any],
              let raw = (obj["lrc"] as? [String: Any])?["lyric"] as? String,
              !Timeline(raw).lines.isEmpty else { throw LyricsError.noMatch }
        return raw
    }
}
