import LyricsCore

/// Built-in 同步歌词 used until real lyrics are wired in. Original filler text, not a real song.
enum SampleLyrics {
    static let song = SyncedLyrics(lines: [
        LyricLine(start: 4, text: "示例歌词第一行"),
        LyricLine(start: 8, text: "The second line is in English"),
        LyricLine(start: 12, text: "第三行稍微长一点用来看换行的效果怎么样"),
        LyricLine(start: 17, text: "A longer English line to check how two rows of text look on the card"),
        LyricLine(start: 22, text: "短句"),
        LyricLine(start: 26, text: "最后一行，唱完后从头再来"),
    ])
}
