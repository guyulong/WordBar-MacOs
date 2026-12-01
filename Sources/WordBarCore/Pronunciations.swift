import Foundation

/// 按拼写查询美式与英式 IPA。只在第一次查音时映射只读词表，后台线程也可直接调用。
public enum Pronunciations {
    private static let dictionary: Data? = {
        let embedded = Bundle.main.url(forResource: "WordBar_WordBarCore", withExtension: "bundle")
            .flatMap(Bundle.init(url:))
        let bundle = embedded ?? Bundle.module
        guard let url = bundle.url(forResource: "pronunciations", withExtension: "tsv") else {
            return nil
        }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }()

    /// 返回可直接显示的美式、英式音标，两项互相独立。先查完整词语或短语。
    /// 未收录的短语可逐词显示，以中点分隔；某口音有词缺失时，该口音返回 nil。
    public static func lookup(_ term: String) -> (us: String?, uk: String?) {
        let normalized = term.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "‐", with: "-")
            .replacingOccurrences(of: "‑", with: "-")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !normalized.isEmpty, let dictionary else { return (nil, nil) }

        let exact = entry(normalized, in: dictionary)
        if exact.us != nil && exact.uk != nil { return exact }

        // 保持完整短语的读音优先，只给缺少整条转写的口音尝试逐词查找。
        let words = normalized.split(whereSeparator: { $0 == " " || $0 == "-" })
        guard words.count > 1 else { return exact }
        let parts = words.map { entry(String($0), in: dictionary) }
        let american = parts.compactMap(\.us)
        let british = parts.compactMap(\.uk)
        var result = exact
        if result.us == nil && american.count == words.count {
            result.us = american.joined(separator: " · ")
        }
        if result.uk == nil && british.count == words.count {
            result.uk = british.joined(separator: " · ")
        }
        return result
    }

    /// 词表按词头的 UTF-8 字节排序。每次定位中间的一行，逐步缩小字节范围，
    /// 首次打开卡片也只需读取少量行，无需解析整张词表或建立常驻内存索引。
    private static func entry(_ key: String, in bytes: Data) -> (us: String?, uk: String?) {
        var lower = bytes.startIndex
        var upper = bytes.endIndex
        while lower < upper {
            var start = lower + (upper - lower) / 2
            while start > lower && bytes[start - 1] != 10 {
                start -= 1
            }
            var end = start
            while end < upper && bytes[end] != 10 {
                end += 1
            }
            let fields = String(decoding: bytes[start..<end], as: UTF8.self)
                .split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count == 4 else { return (nil, nil) }
            if fields[0] == key {
                let us = fields[1].isEmpty ? nil : String(fields[1])
                let uk = fields[2].isEmpty ? nil : String(fields[2])
                return (us, uk)
            }
            if fields[0].utf8.lexicographicallyPrecedes(key.utf8) {
                lower = end + 1
            } else {
                upper = start
            }
        }
        return (nil, nil)
    }
}
