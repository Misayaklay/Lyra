import Foundation
import CryptoKit

struct Song: Codable, Equatable {
    let title: String
    let artist: String
    let album: String
    let duration: Double

    var key: String {
        let identity = [title, artist, album, String(Int(duration.rounded()))].joined(separator: "\u{1f}")
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct Line: Equatable {
    let time: Double
    let text: String
    var end: Double? = nil
}

struct Timeline {
    let lines: [Line]
    private let lastLyricIndex: Int
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,4}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
    private static let offset = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#)

    init(_ raw: String) {
        let offsetMatch = Self.offset.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw))
        let shift = offsetMatch.flatMap { Double((raw as NSString).substring(with: $0.range(at: 1))) } ?? 0
        var rows: [Line] = []
        for row in raw.components(separatedBy: .newlines) {
            let str = row as NSString
            let tags = Self.stamp.matches(in: row, range: NSRange(location: 0, length: str.length))
            guard let last = tags.last else { continue }
            let text = str.substring(from: NSMaxRange(last.range))
                .replacingOccurrences(of: #"<\d+:\d+(?:\.\d+)?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for tag in tags {
                func field(_ i: Int) -> String {
                    let range = tag.range(at: i)
                    return range.location == NSNotFound ? "0" : str.substring(with: range)
                }
                guard let m = Double(field(1)), let s = Double(field(2)), s < 60 else { continue }
                let fraction = Double("0." + field(3)) ?? 0
                rows.append(Line(time: m * 60 + s + fraction - shift / 1000, text: text))
            }
        }
        self.init(rows: rows)
    }

    init(rows: [Line]) {
        var result: [Line] = []
        for row in rows.sorted(by: { $0.time < $1.time }) {
            if let last = result.last, last.time == row.time {
                // Prefer the first nonempty lyric when a translation shares its timestamp.
                if last.text.isEmpty { result[result.count - 1] = row }
            } else { result.append(row) }
        }
        lastLyricIndex = result.lastIndex { !$0.text.isEmpty } ?? -1
        lines = lastLyricIndex >= 0 ? result : []
    }

    func current(at time: Double) -> String {
        cue(at: time, duration: 0).text
    }

    // Derive the scroll position from playback, including seeks and pauses.
    func cue(at time: Double, duration: Double) -> (text: String, progress: Double) {
        var i = index(at: time)
        // Keep the preceding line during instrumental breaks, even after a seek.
        // A trailing blank still marks the end of the lyrics.
        guard i <= lastLyricIndex else { return ("", 0) }
        while i >= 0 && lines[i].text.isEmpty { i -= 1 }
        guard i >= 0 else { return ("", 0) }
        let line = lines[i]
        if let end = line.end, time >= end {
            return i < lastLyricIndex ? (line.text, 1) : ("", 0)
        }
        let next = i + 1 < lines.count ? lines[i + 1].time : (duration > line.time ? duration : line.time + 8)
        let window = max(0.01, min(line.end ?? min(next, line.time + 10), next) - line.time)
        let hold = min(0.48, window * 0.13)
        let progress = (time - line.time - hold) / (window - 2 * hold)
        return (line.text, min(1, max(0, progress)))
    }

    func nextChange(after time: Double) -> Double? {
        let i = index(at: time)
        let next = i + 1 < lines.count ? lines[i + 1].time : nil
        if i >= 0, i == lastLyricIndex, let end = lines[i].end, end > time {
            return min(next ?? end, end)
        }
        return next
    }

    func index(at time: Double) -> Int {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= time { low = mid + 1 } else { high = mid }
        }
        return low - 1
    }
}

struct Match: Decodable {
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double?
    let syncedLyrics: String?
    let instrumental: Bool?

    static func simplified(_ s: String) -> String {
        s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s
    }
    static func normalized(_ s: String) -> String {
        simplified(s).folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                              locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
    static func best(_ matches: [Match], for song: Song) -> Match? {
        let title = normalized(song.title), artist = normalized(song.artist), album = normalized(song.album)
        var best: Match?, score = -Double.infinity
        for match in matches {
            let delta = abs((match.duration ?? 0) - song.duration)
            guard song.duration == 0 || delta <= 4, normalized(match.trackName) == title else { continue }
            let performer = normalized(match.artistName)
            let exact = performer == artist
            guard exact || (min(performer.count, artist.count) >= 2 &&
                              (performer.hasPrefix(artist) || artist.hasPrefix(performer))) else { continue }
            let synced = !(match.syncedLyrics ?? "").isEmpty
            guard synced || match.instrumental == true else { continue }
            let rank = (synced ? 20.0 : 0) + (exact ? 6.0 : 0) +
                (normalized(match.albumName ?? "") == album ? 2.0 : 0) - (song.duration == 0 ? 0 : delta)
            if rank > score { score = rank; best = match }
        }
        return best
    }
}

enum LyricsError: Error { case noMatch, instrumental, invalidFile, service }

enum Library {
    static func file(_ song: Song, local: Bool) -> URL {
        let base: FileManager.SearchPathDirectory = local ? .applicationSupportDirectory : .cachesDirectory
        return FileManager.default.urls(for: base, in: .userDomainMask)[0]
            .appendingPathComponent("local.fuci.lyrics").appendingPathComponent(song.key + ".lrc")
    }
    static func save(_ raw: String, for song: Song, local: Bool) throws {
        let url = file(song, local: local)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try raw.write(to: url, atomically: true, encoding: .utf8)
    }
    static func read(_ url: URL) throws -> Timeline {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000 else {
            throw LyricsError.invalidFile
        }
        let timeline = Timeline(try String(contentsOf: url, encoding: .utf8))
        guard !timeline.lines.isEmpty else { throw LyricsError.invalidFile }
        return timeline
    }
    static func online(_ song: Song) async throws -> String {
        guard !song.artist.isEmpty else { throw LyricsError.noMatch }
        var variants = [(song.title, song.artist)]
        let simple = (Match.simplified(song.title), Match.simplified(song.artist))
        if simple != variants[0] { variants.append(simple) }
        if let first = song.artist.components(separatedBy: CharacterSet(charactersIn: "&、,，/")).first?
            .trimmingCharacters(in: .whitespaces), !first.isEmpty, first != song.artist {
            variants.append((simple.0, Match.simplified(first)))
        }
        for (title, artist) in variants {
            try Task.checkCancellation()
            var parts = URLComponents(string: "https://lrclib.net/api/search")!
            parts.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            guard let url = parts.url else { throw LyricsError.service }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            req.setValue("Lyra/1.15.0 (macOS desktop lyrics)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw LyricsError.service }
            let candidates = try JSONDecoder().decode([Match].self, from: data)
            if let match = Match.best(candidates, for: song) {
                if let text = match.syncedLyrics, !Timeline(text).lines.isEmpty { return text }
                if match.instrumental == true { throw LyricsError.instrumental }
            }
        }
        throw LyricsError.noMatch
    }
}
