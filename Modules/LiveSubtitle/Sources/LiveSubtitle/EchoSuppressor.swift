import AudioCapture
import Foundation

/// 两路串音去重：外放时对方的声音会串进麦克风；同处一室开会时，
/// 自己的声音也会经会议软件从系统音频回来。同一句话于是以「我」和「对方」各出现一次。
///
/// 两路的断句不同、定稿时刻可相差十几秒，所以双向比较：新定稿的句子若大部分内容
/// 已在另一路最近的定稿里出现过，就视为串音丢弃，保留先上屏的那条。
public struct EchoSuppressor {
    /// 只在这个时间窗内比较（秒）。两路断句长度不同，定稿时刻常差 10～20 秒。
    public static let window: TimeInterval = 20
    /// 本句的字符二元组被另一路覆盖到该比例即认为是串音。
    public static let threshold: Double = 0.6
    /// 归一化后少于这个字数不判断，避免误杀「好的」「对」。
    public static let minLength = 4

    private struct Entry {
        let channel: AudioChannel
        let bigrams: Set<String>
        let at: Date
    }

    private var recent: [Entry] = []

    public init() {}

    /// 判断这条定稿是否是另一路的串音；不是则记下，供之后比较。
    public mutating func isEcho(_ text: String, channel: AudioChannel, at date: Date = Date()) -> Bool {
        recent.removeAll { date.timeIntervalSince($0.at) > Self.window }
        let normalized = Self.normalize(text)
        let grams = Self.bigrams(normalized)
        if normalized.count >= Self.minLength {
            let pool = recent.reduce(into: Set<String>()) { pool, entry in
                if entry.channel != channel { pool.formUnion(entry.bigrams) }
            }
            if Self.coverage(grams, by: pool) >= Self.threshold { return true }
        }
        recent.append(Entry(channel: channel, bigrams: grams, at: date))
        return false
    }

    public mutating func reset() {
        recent.removeAll()
    }

    /// 只保留中日韩字符与字母数字，忽略标点和空格（两路识别的标点常不一样）。
    static func normalize(_ text: String) -> String {
        let kept = text.unicodeScalars.filter { scalar in
            CharacterSet.alphanumerics.contains(scalar) || (0x4E00...0x9FFF).contains(scalar.value)
        }
        return String(String.UnicodeScalarView(kept)).lowercased()
    }

    /// `text` 的二元组有多大比例出现在 `pool` 里。
    static func coverage(_ text: Set<String>, by pool: Set<String>) -> Double {
        guard !text.isEmpty else { return 0 }
        return Double(text.intersection(pool).count) / Double(text.count)
    }

    static func bigrams(_ text: String) -> Set<String> {
        let chars = Array(text)
        guard chars.count >= 2 else { return chars.isEmpty ? [] : [text] }
        return Set((0..<(chars.count - 1)).map { String(chars[$0...($0 + 1)]) })
    }
}
