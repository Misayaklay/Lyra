import AppKit

struct Player: Hashable, Codable {
    let bundle: String
    let rawValue: String
    static let apple = Player(bundle: "com.apple.Music", rawValue: "Apple Music")
    static let netease = Player(bundle: NetEaseMedia.bundleID, rawValue: "网易云音乐")

    // Store and standalone builds may have different IDs. Match exact application
    // names, never song titles, and query only the actual running bundle.
    private static let names = [
        "qq音乐": "QQ 音乐", "qqmusic": "QQ 音乐", "酷狗音乐": "酷狗音乐",
        "kugoumusic": "酷狗音乐", "kugou": "酷狗音乐", "酷我音乐": "酷我音乐",
        "kuwomusic": "酷我音乐", "汽水音乐": "汽水音乐", "汽水": "汽水音乐", "qishuimusic": "汽水音乐", "sodamusic": "汽水音乐",
        "咪咕音乐": "咪咕音乐", "migumusic": "咪咕音乐", "千千音乐": "千千音乐",
        "spotify": "Spotify", "tidal": "TIDAL", "deezer": "Deezer",
        "amazonmusic": "Amazon Music", "youtubemusic": "YouTube Music",
        "qobuz": "Qobuz", "foobar2000": "foobar2000", "vox": "VOX",
        "落雪音乐助手": "落雪音乐助手", "lxmusic": "落雪音乐助手",
        "yesplaymusic": "YesPlayMusic", "audirvānastudio": "Audirvāna Studio"
    ]
    static func external(id: String, names candidates: [String]) -> Player? {
        guard !id.isEmpty, id != apple.bundle else { return nil }
        switch id.lowercased() {
        case netease.bundle.lowercased(): return .netease
        case "com.spotify.client": return Player(bundle: id, rawValue: "Spotify")
        case "com.tencent.qqmusicmac": return Player(bundle: id, rawValue: "QQ 音乐")
        default:
            for candidate in candidates {
                let key = candidate.lowercased().filter { !$0.isWhitespace && $0 != "-" }
                if let name = names[key] { return Player(bundle: id, rawValue: name) }
            }
            return nil
        }
    }
}

struct PlaybackRouter {
    private var latest: [Player: Playback] = [:]
    private var recent: [Player] = []
    private var selected: Player = .apple

    mutating func receive(_ state: Playback) -> Playback {
        let player = state.player
        let previous = latest[player]
        latest[player] = state
        if state.song == nil {
            recent.removeAll { $0 == player }
            if player != .apple { latest[player] = nil }
        } else if state.playing && (previous?.playing != true || previous?.song != state.song) {
            recent.removeAll { $0 == player }
            recent.insert(player, at: 0)
            selected = player
        } else if !recent.contains(player) {
            recent.append(player)
        }
        if latest[selected]?.playing != true {
            if let active = recent.first(where: { latest[$0]?.playing == true }) {
                selected = active
            } else if latest[selected]?.song == nil {
                selected = recent.first ?? .apple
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

    static func decode(_ data: Data, player: Player = .netease, now: Double = Date().timeIntervalSince1970) -> Playback? {
        guard let snapshots = try? JSONDecoder().decode([Snapshot].self, from: data) else { return nil }
        let tracks = snapshots.filter {
            ($0.bundleIdentifier == player.bundle || $0.parentApplicationBundleIdentifier == player.bundle)
            && !($0.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && ($0.elapsedTimeMicros != nil || $0.elapsedTimeNowMicros != nil)
        }
        guard let track = tracks.first(where: { $0.playing == true }) ?? tracks.first,
              let name = track.title else { return nil }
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
                        playing: playing, player: player, speed: speed)
    }

    static func read(_ player: Player = .netease) -> Playback? {
        guard let executable else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["get", "--bundle-id=" + player.bundle, "--no-artwork", "--micros", "--now"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
            if process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return decode(data, player: player)
    }
}

final class MusicSessionReader {
    private var timer: Timer?
    private var misses: [Player: Int] = [:]
    private var pending: Set<Player> = []
    var update: ((Playback) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var players: Set<Player> = []
    private var idleUntil: [Player: Date] = [:]

    func start() {
        guard observers.isEmpty, NetEaseMedia.executable != nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                self?.refreshApps()
            })
        }
        refreshApps()
    }
    func stop() {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
        timer?.invalidate()
        timer = nil
        players.removeAll()
    }
    private func refreshApps() {
        let found = Set(NSWorkspace.shared.runningApplications.compactMap { app -> Player? in
            guard !app.isTerminated, let id = app.bundleIdentifier, app.activationPolicy == .regular else { return nil }
            return Player.external(id: id, names: [app.localizedName, app.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0 })
        })
        guard found != players else { return }
        players = found
        idleUntil = idleUntil.filter { found.contains($0.key) }
        if found.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: 0.85, repeats: true) { [weak self] _ in self?.poll() }
            timer.tolerance = 0.1
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        poll()
    }
    private func poll() {
        for player in Set(misses.keys).subtracting(players) {
            misses[player] = nil
            update?(Playback(player: player))
        }
        for player in players where (idleUntil[player] ?? .distantPast) <= Date() && pending.insert(player).inserted {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let state = NetEaseMedia.read(player)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pending.remove(player)
                    guard self.players.contains(player) else { return }
                    self.idleUntil[player] = state == nil && self.misses[player] == nil ? Date().addingTimeInterval(2.3) : nil
                    if let state {
                        self.misses[player] = 0
                        self.update?(state)
                    } else if let count = self.misses[player] {
                        if count >= 2 {
                            self.misses[player] = nil
                            self.update?(Playback(player: player))
                        } else { self.misses[player] = count + 1 }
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
