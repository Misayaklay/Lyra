import AppKit

enum PlatformLyrics: String {
    case qq, kugou, spotify, soda

    init?(_ player: Player) {
        switch player.rawValue {
        case "QQ 音乐": self = .qq
        case "酷狗音乐": self = .kugou
        case "Spotify": self = .spotify
        case "汽水音乐": self = .soda
        default: return nil
        }
    }
    var usesPanel: Bool { self == .spotify || self == .soda }
    func file(_ song: Song) -> URL {
        Library.file(song, local: false).deletingLastPathComponent().appendingPathComponent(rawValue + "-" + song.key + ".lrc")
    }

    typealias Object = [String: Any]
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 7
        return URLSession(configuration: config)
    }()
    private func request(_ endpoint: String, _ params: [String: String]) async throws -> Object {
        try Task.checkCancellation()
        var url = URLComponents(string: endpoint)!
        url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let target = url.url else { throw LyricsError.service }
        var request = URLRequest(url: target)
        if self == .qq { request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer") }
        let (data, response) = try await Self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000,
              let json = try JSONSerialization.jsonObject(with: data) as? Object else { throw LyricsError.service }
        return json
    }

    func best(_ rows: [Object], song: Song) throws -> Object {
        let title = Match.normalized(song.title), artist = Match.normalized(song.artist)
        guard !title.isEmpty, !artist.isEmpty else { throw LyricsError.noMatch }
        var winner: Object?, score = -Double.infinity
        for row in rows {
            let name = (row["title"] ?? row["name"] ?? row["song"]) as? String ?? ""
            guard Match.normalized(name) == title else { continue }
            let performers = (row["singer"] as? [Object])?.compactMap { $0["name"] as? String }
                ?? (row["singer"] as? String ?? "").components(separatedBy: CharacterSet(charactersIn: "、/，,&"))
            let artists = performers.map(Match.normalized).filter { !$0.isEmpty }
            let exact = artists.joined() == artist
            guard exact || artists.contains(artist) else { continue }
            guard let duration = (row[self == .qq ? "interval" : "duration"] as? NSNumber)?.doubleValue else { continue }
            let delta = song.duration > 0 ? abs(song.duration - duration / (self == .qq ? 1 : 1000)) : 0
            guard delta <= 4 else { continue }
            let album = (row["album"] as? Object)?["name"] as? String ?? ""
            let rank = (exact ? 6.0 : 0) + (!album.isEmpty && Match.normalized(album) == Match.normalized(song.album) ? 3 : 0) - delta
            if rank > score { winner = row; score = rank }
        }
        guard let winner else { throw LyricsError.noMatch }
        return winner
    }

    static func validated(_ raw: String) throws -> String {
        let lines = Timeline(raw).lines.filter { !$0.text.isEmpty }
        guard lines.count > 1, lines.last!.time > lines.first!.time,
              !lines.contains(where: { $0.text.contains("暂无歌词") || $0.text.contains("纯音乐，请欣赏") })
            else { throw LyricsError.noMatch }
        return raw
    }

    func online(_ song: Song) async throws -> String {
        guard !song.artist.isEmpty else { throw LyricsError.noMatch }
        let query = Match.simplified(song.artist + " " + song.title)
        switch self {
        case .qq:
            let search: Object = ["req": ["module":"music.search.SearchCgiService", "method":"DoSearchForQQMusicDesktop",
                "param":["query":query, "num_per_page":12, "page_num":1, "search_type":0]] as Object]
            let body = String(decoding: try JSONSerialization.data(withJSONObject: search), as: UTF8.self)
            var result = try await request("https://u.y.qq.com/cgi-bin/musicu.fcg", ["data":body])
            for key in ["req","data","body","song"] { result = result[key] as? Object ?? [:] }
            let row = try best(result["list"] as? [Object] ?? [], song: song)
            guard let mid = row["mid"] as? String, !mid.isEmpty else { throw LyricsError.noMatch }
            let reply = try await request("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
                                          ["format":"json","songmid":mid,"nobase64":"1"])
            guard var raw = reply["lyric"] as? String else { throw LyricsError.noMatch }
            for (escaped, decoded) in [("&#10;","\n"),("&#13;","\r"),("&#39;","'"),("&quot;","\""),("&apos;","'"),("&lt;","<"),("&gt;",">"),("&amp;","&")] {
                raw = raw.replacingOccurrences(of: escaped, with: decoded)
            }
            return try Self.validated(raw)
        case .kugou:
            let result = try await request("https://lyrics.kugou.com/search", ["ver":"1","man":"yes","client":"pc",
                "keyword":query,"duration":String(Int(song.duration * 1000))])
            let row = try best(result["candidates"] as? [Object] ?? [], song: song)
            guard let id = row["id"] as? String, let key = row["accesskey"] as? String else { throw LyricsError.noMatch }
            let reply = try await request("https://lyrics.kugou.com/download", ["ver":"1","client":"pc","id":id,
                "accesskey":key,"fmt":"lrc","charset":"utf8"])
            guard let content = reply["content"] as? String, let data = Data(base64Encoded: content),
                  let raw = String(data: data, encoding: .utf8) else { throw LyricsError.noMatch }
            return try Self.validated(raw)
        default: throw LyricsError.noMatch
        }
    }
}

// Only accept an explicitly active row inside the player's own lyric view.
// Never infer the line from screen coordinates or search other applications.
struct PanelFollow {
    private(set) var line: String?
    private(set) var misses = 0
    private var startedFallback = false
    private var since = 0.0

    // Ignore a transient missing highlight between lines. Start LRCLIB only once.
    mutating func receive(_ text: String?, at time: Double) -> Bool {
        if let text {
            if line != text { since = time }
            line = text
            misses = 0
        } else {
            misses += 1
            if misses >= 2 {
                line = nil
                if !startedFallback {
                    startedFallback = true
                    return true
                }
            }
        }
        return false
    }
    func progress(at time: Double) -> Double {
        min(1, max(0, (time - since) / max(3, Double(line?.count ?? 0) / 6)))
    }
}

enum PanelLyrics {
    static func flags(_ marker: String, current: String, selected: Bool) -> (lyrics: Bool, active: Bool) {
        let marker = marker.lowercased()
        let lyrics = marker.contains("lyric") || marker.contains("歌词") || marker.contains("歌詞")
        let active = selected || ["true","time","step","1"].contains(current.lowercased()) ||
            marker.range(of: #"(^|[-_ .])(active|highlighted|current|playing)([-_ .]|$)"#, options: .regularExpression) != nil
        return (lyrics, active)
    }

    static func line(_ player: Player) -> String? {
        guard PlatformLyrics(player)?.usesPanel == true, AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: player.bundle).first else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.08)
        var windows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &windows) == .success,
              let list = windows as? [AXUIElement] else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.15
        var stack = list.reversed().map { ($0, false, false) }
        let keys = ["AXChildren","AXIdentifier","AXDOMIdentifier","AXDOMClassList","AXClassList",
                    "AXCurrent","AXSelected","AXRole","AXTitle","AXDescription"] as CFArray
        for _ in 0..<600 {
            guard let (node, inside, highlighted) = stack.popLast(),
                  ProcessInfo.processInfo.systemUptime < deadline else { break }
            var response: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, keys, [], &response) == .success,
                  let attrs = response as? [Any], attrs.count == 10 else { continue }
            let labels = [1,2,3,4,8,9].map { i in
                (attrs[i] as? String) ?? (attrs[i] as? [String])?.joined(separator: " ") ?? ""
            }.joined(separator: " ")
            let flags = flags(labels, current: attrs[5] as? String ?? "", selected: attrs[6] as? Bool == true)
            let lyrics = inside || flags.lyrics
            let active = highlighted || (lyrics && flags.active)
            let role = attrs[7] as? String
            if active && role == "AXStaticText" {
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(node, kAXValueAttribute as CFString, &value) == .success,
                   let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty, text.count <= 500, !text.contains("\n"),
                   !["lyrics","歌词","歌詞"].contains(text.lowercased()) { return text }
            }
            if let children = attrs[0] as? [AXUIElement] {
                for child in children.prefix(600).reversed() { stack.append((child, lyrics, active)) }
            }
        }
        return nil
    }
}
