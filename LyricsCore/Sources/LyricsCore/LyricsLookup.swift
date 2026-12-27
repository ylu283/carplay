import Foundation

/// Reads the LRC time-axis format: `[mm:ss.xx]text`, one or more time tags per line.
public enum LRC {
    public static func parse(_ text: String) -> SyncedLyrics {
        var lines: [LyricLine] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var rest = rawLine.drop(while: isPadding)
            var starts: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                guard let start = seconds(rest[rest.index(after: rest.startIndex)..<close]) else { break }
                starts.append(start)
                rest = rest[rest.index(after: close)...].drop(while: isPadding)
            }
            guard !starts.isEmpty else { continue }
            let lyric = withoutWordTimings(rest).trimmingCharacters(in: .whitespaces)
            lines += starts.map { LyricLine(start: $0, text: lyric) }
        }
        return SyncedLyrics(lines: lines)
    }

    /// Whitespace, or the byte order mark some files start with.
    private static func isPadding(_ character: Character) -> Bool {
        character.isWhitespace || character == "\u{FEFF}"
    }

    /// `mm:ss`, `mm:ss.xx`, `mm:ss.xxx` or `mm:ss:xx` as seconds; nil for anything else (such as `ar:Name`).
    private static func seconds(_ tag: Substring) -> TimeInterval? {
        var parts = tag.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3 {
            // Some files write the fraction after a second colon.
            parts = [parts[0], parts[1] + "." + parts[2]]
        }
        guard parts.count == 2,
              parts[0].allSatisfy(\.isASCIIDigit), !parts[0].isEmpty, let minutes = Double(parts[0]),
              parts[1].allSatisfy({ $0.isASCIIDigit || $0 == "." }), let seconds = Double(parts[1])
        else { return nil }
        return minutes * 60 + seconds
    }

    /// Removes `<mm:ss.xx>` word-level time tags, which this app does not use.
    private static func withoutWordTimings(_ text: Substring) -> String {
        var result = ""
        var rest = text
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            let afterOpen = rest.index(after: open)
            if let close = rest[afterOpen...].firstIndex(of: ">"), seconds(rest[afterOpen..<close]) != nil {
                rest = rest[rest.index(after: close)...]
            } else {
                result.append("<")
                rest = rest[afterOpen...]
            }
        }
        return result + rest
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

/// The LRCLIB lyrics service: how to ask it for a track and how to read its answers.
public enum LRCLIB {
    /// Lyrics whose length differs from the track's by more than this are for a different recording.
    static let durationTolerance: TimeInterval = 2

    /// The address that returns the single record matching the track exactly.
    public static func exactMatchURL(for track: Track) -> URL {
        url(path: "/api/get", [
            URLQueryItem(name: "track_name", value: track.name),
            URLQueryItem(name: "artist_name", value: track.artists.first ?? ""),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))),
        ])
    }

    /// The address that searches by title and artist, for when there is no exact match.
    public static func searchURL(for track: Track) -> URL {
        url(path: "/api/search", [
            URLQueryItem(name: "track_name", value: searchTitle(for: track)),
            URLQueryItem(name: "artist_name", value: track.artists.first ?? ""),
        ])
    }

    /// The address that searches by title alone, for when the artist's name is written differently
    /// (Spotify romanises some names the lyrics service stores natively). The length of the track
    /// is then the only thing telling recordings apart.
    public static func titleOnlySearchURL(for track: Track) -> URL {
        url(path: "/api/search", [URLQueryItem(name: "track_name", value: searchTitle(for: track))])
    }

    /// The title without what Spotify appends to it: " - Remastered 2011", " (feat. X)", "（Live）".
    private static func searchTitle(for track: Track) -> String {
        var title = Substring(track.name)
        for marker in [" - ", " (", "(", "（"] {
            if let range = title.range(of: marker) { title = title[..<range.lowerBound] }
        }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? track.name : trimmed
    }

    /// 同步歌词 from one LRCLIB record, or nil when it has none or is for a different recording.
    public static func lyrics(fromRecord data: Data, for track: Track) throws -> SyncedLyrics? {
        lyrics(from: try JSONDecoder().decode(Record.self, from: data), for: track)
    }

    /// 同步歌词 from the first search result that fits the track.
    public static func lyrics(fromSearchResults data: Data, for track: Track) throws -> SyncedLyrics? {
        try JSONDecoder().decode([Record].self, from: data).lazy.compactMap { lyrics(from: $0, for: track) }.first
    }

    /// 同步歌词 from the search result that fits the track and is least chopped into fragments;
    /// the earlier result when two are equal.
    public static func leastFragmentedLyrics(fromSearchResults data: Data, for track: Track) throws -> SyncedLyrics? {
        let fitting = try JSONDecoder().decode([Record].self, from: data).compactMap { lyrics(from: $0, for: track) }
        // `min` keeps the first of equal elements.
        return fitting.min { $0.fragmentShare < $1.fragmentShare }
    }

    private static func lyrics(from record: Record, for track: Track) -> SyncedLyrics? {
        guard let duration = record.duration, abs(duration - track.duration) <= durationTolerance,
              let synced = record.syncedLyrics else { return nil }
        let lyrics = LRC.parse(synced)
        return lyrics.lines.isEmpty ? nil : lyrics
    }

    private static func url(path: String, _ query: [URLQueryItem]) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = query
        // URLComponents leaves "+" alone, but servers read it as a space in a query.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    private struct Record: Decodable {
        let duration: Double?
        let syncedLyrics: String?
    }
}

extension SyncedLyrics {
    /// A sung line that is over sooner than this is a fragment: gone before it can be read on the card.
    static let fragmentDuration: TimeInterval = 1.5

    /// The share of sung lines that are fragments. Some records give every phrase its own line.
    var fragmentShare: Double {
        var sung = 0
        var fragments = 0
        for (line, next) in zip(lines, lines.dropFirst()) where !line.text.isEmpty {
            sung += 1
            if next.start - line.start < Self.fragmentDuration { fragments += 1 }
        }
        return sung == 0 ? 0 : Double(fragments) / Double(sung)
    }

    /// True when so many lines are fragments that another record of the same track is worth looking for.
    public var isFragmented: Bool { fragmentShare > 0.2 }
}
