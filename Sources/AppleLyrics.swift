import Foundation
import SQLite3

// Music.app supplies the response. Read only the catalog song records containing
// lyrics, without accessing request headers, account data or Apple's network APIs.
enum AppleLyrics {
    static let source = "Apple Music"
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.apple.Music")
    }

    struct Result {
        var timeline: Timeline?
        var lastID: Int64
    }

    static func lookup(_ song: Song, after id: Int64 = 0, root: URL = directory) async -> Result {
        var result = Result(lastID: id)
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(root.appendingPathComponent("Cache.db").path, &handle,
                                     SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        defer { if let handle { sqlite3_close(handle) } }
        guard status == SQLITE_OK, let db = handle else { return result }
        sqlite3_busy_timeout(db, 100)
        let sql = """
        SELECT r.entry_ID, d.isDataOnFS, d.receiver_data
        FROM cfurl_cache_response r JOIN cfurl_cache_receiver_data d USING(entry_ID)
        WHERE r.entry_ID > ? AND r.request_key LIKE 'https://amp-api.music.apple.com/v1/catalog/%/songs%'
          AND (r.request_key LIKE '%lyric%' OR r.request_key LIKE '%ttml%')
        ORDER BY r.entry_ID DESC
        """
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else { return result }
        defer { sqlite3_finalize(query) }
        sqlite3_bind_int64(query, 1, id)
        let matcher = Matcher(song)
        while !Task.isCancelled && sqlite3_step(query) == SQLITE_ROW {
            let entry = sqlite3_column_int64(query, 0)
            result.lastID = max(result.lastID, entry)
            let data: Data
            if sqlite3_column_int(query, 1) != 0 {
                guard let name = sqlite3_column_text(query, 2) else { continue }
                let filename = String(cString: name)
                guard UUID(uuidString: filename) != nil else { continue }
                let url = root.appendingPathComponent("fsCachedData").appendingPathComponent(filename)
                guard let info = try? url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey]),
                      info.isSymbolicLink != true, (info.fileSize ?? 0) <= 4_000_000,
                      let file = try? Data(contentsOf: url) else { continue }
                data = file
            } else {
                let size = Int(sqlite3_column_bytes(query, 2))
                guard size > 0, size <= 4_000_000, let pointer = sqlite3_column_blob(query, 2) else { continue }
                data = Data(bytes: pointer, count: size)
            }
            if let timeline = autoreleasepool(invoking: { matcher.decode(data) }) {
                result.timeline = timeline
                break
            }
        }
        return result
    }

    struct Matcher {
        private let title: String, artist: String, album: String
        private let duration: Double
        init(_ song: Song) {
            title = Match.normalized(song.title)
            artist = Match.normalized(song.artist)
            album = Match.normalized(song.album)
            duration = song.duration
        }

        func decode(_ data: Data) -> Timeline? {
            typealias Object = [String: Any]
            guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
                  let songs = json["data"] as? [Object], !title.isEmpty, !artist.isEmpty else { return nil }
            for item in songs {
                guard item["type"] as? String == "songs",
                      let meta = item["attributes"] as? Object,
                      let name = meta["name"] as? String,
                      let performer = meta["artistName"] as? String,
                      let ms = meta["durationInMillis"] as? Double,
                      duration > 0, abs(ms / 1000 - duration) <= 2,
                      Match.normalized(name) == title, Match.normalized(performer) == artist,
                      let relations = item["relationships"] as? Object else { continue }
                if let record = meta["albumName"] as? String, !album.isEmpty,
                   !record.isEmpty, Match.normalized(record) != album { continue }
                for kind in ["syllable-lyrics", "lyrics"] {
                    guard let relation = relations[kind] as? Object,
                          let entries = relation["data"] as? [Object] else { continue }
                    for entry in entries {
                        guard let attrs = entry["attributes"] as? Object else { continue }
                        for key in ["ttml", "ttmlLocalizations"] {
                            if let xml = attrs[key] as? String, let timeline = TimedText.parse(xml) {
                                return timeline
                            }
                        }
                    }
                }
            }
            return nil
        }
    }
}

final class TimedText: NSObject, XMLParserDelegate {
    private var inBody = false, inLine = false
    private var text = ""
    private var start: Double?, end: Double?
    private var rows: [Line] = []

    static func parse(_ xml: String) -> Timeline? {
        guard !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return nil }
        let reader = TimedText()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse(), !reader.rows.isEmpty else { return nil }
        return Timeline(rows: reader.rows)
    }

    static func seconds(_ raw: String?) -> Double? {
        guard var raw else { return nil }
        let millis = raw.hasSuffix("ms")
        if millis { raw.removeLast(2) } else if raw.hasSuffix("s") { raw.removeLast() }
        let fields = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var time = 0.0
        for part in fields {
            guard let n = Double(part), n.isFinite, n >= 0 else { return nil }
            time = time * 60 + n
        }
        return millis ? time / 1000 : time
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String]) {
        if name == "body" { inBody = true }
        guard inBody else { return }
        if name == "p" {
            inLine = true
            start = Self.seconds(attrs["begin"])
            end = Self.seconds(attrs["end"])
            if let start, end == nil, let duration = Self.seconds(attrs["dur"]) { end = start + duration }
            text = ""
        } else if name == "span" && inLine {
            if start == nil { start = Self.seconds(attrs["begin"]) }
            if let spanEnd = Self.seconds(attrs["end"]) { end = max(end ?? 0, spanEnd) }
        } else if name == "br" && inLine { text += " " }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inLine { text += string }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if name == "body" { inBody = false }
        guard name == "p", inLine else { return }
        inLine = false
        let value = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard let start, !value.isEmpty else { return }
        rows.append(Line(time: start, text: value, end: end.flatMap { $0 > start ? $0 : nil }))
    }
}
