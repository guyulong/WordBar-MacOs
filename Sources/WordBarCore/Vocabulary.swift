import Foundation

/// 加载随应用分发的词库，并将用户的两列词表转换成可学习的词库。
public enum Vocabulary {
    /// 读取日常英语、四级和六级词库；六级先学新增词，再接着学四级基础词。
    /// 单元测试和命令行启动时从 SwiftPM 资源包读取，缺少词表时给出对应库名。
    public static func builtInDecks() throws -> [WordDeck] {
        let embeddedBundle = Bundle.main
            .url(forResource: "WordBar_WordBarCore", withExtension: "bundle")
            .flatMap(Bundle.init(url:))
        let bundle = embeddedBundle ?? Bundle.module
        /// 读取一份内置资源并保留原文件顺序，资源缺失时显示面向用户的库名。
        func loadWords(_ id: String, name: String) throws -> [WordEntry] {
            guard let url = bundle.url(forResource: id, withExtension: "tsv") else {
                let englishName = AppLanguage.english.builtInDeckName(id) ?? id
                throw AppTextError("找不到内置词库「\(name)」。", "The built-in deck “\(englishName)” is missing.")
            }
            return try readWords(Data(contentsOf: url), separator: "\t")
        }

        let dailyWords = try loadWords("daily", name: "日常英语")
        let basicWords = try loadWords("cet4", name: "四级词汇")
        var advancedWords = try loadWords("cet6", name: "六级词汇")

        // 新增词优先，重复词沿用新增词中的释义，两个词库共享同一拼写的进度。
        var wordIDs = Set(advancedWords.map(\.id))
        for word in basicWords {
            if wordIDs.insert(word.id).inserted {
                advancedWords.append(word)
            }
        }
        return [
            WordDeck(id: "daily", name: "日常英语", words: dailyWords),
            WordDeck(id: "cet4", name: "四级词汇", words: basicWords),
            WordDeck(id: "cet6", name: "六级词汇", words: advancedWords)
        ]
    }

    /// 将 UTF-8 编码的 CSV 或 TSV 解析为一个词库。文件名决定分隔符和词库名称。
    /// 忽略空行和同词同义的重复行；字段缺失、引号错误或同词异义时报告行号，整份导入取消。
    public static func parse(_ data: Data, fileName: String) throws -> WordDeck {
        let url = URL(fileURLWithPath: fileName)
        let separator: Character
        switch url.pathExtension.lowercased() {
        case "csv":
            separator = ","
        case "tsv":
            separator = "\t"
        default:
            throw AppTextError("请选择 UTF-8 编码的 .csv 或 .tsv 两列词表。",
                               "Choose a two-column UTF-8 .csv or .tsv file.")
        }
        let name = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = name.precomposedStringWithCanonicalMapping.lowercased()
        let words = try readWords(data, separator: separator)
        return WordDeck(id: "import:\(key)", name: name, words: words)
    }

    /// 根据指定分隔符读取英文与释义。记录物理行号，以便引号字段跨行时也能定位错误。
    private static func readWords(_ data: Data, separator: Character) throws -> [WordEntry] {
        guard var contents = String(data: data, encoding: .utf8) else {
            throw AppTextError("词表不是有效的 UTF-8 文本，请用 UTF-8 编码重新导出。",
                               "The file is not valid UTF-8 text. Export it again using UTF-8 encoding.")
        }
        if contents.first == "\u{feff}" {
            contents.removeFirst()
        }
        contents = contents.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var words: [WordEntry] = []
        var termToMeaning: [String: String] = [:]
        var fields: [String] = []
        var field = ""
        var state = FieldState.unquoted
        var recordLine = 1
        var line = 1
        var isFirstRecord = true

        /// 只在一整条记录读完后接收词条，保留原拼写和源文件的顺序。
        func finishRecord() throws {
            fields.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
            defer {
                fields.removeAll(keepingCapacity: true)
                field = ""
                state = .unquoted
            }
            if fields.count == 1 && fields[0].isEmpty {
                return
            }
            guard fields.count == 2 else {
                throw AppTextError("第 \(recordLine) 行有 \(fields.count) 列，需要英文和释义两列。",
                                   "Expected two columns on line \(recordLine) (term and meaning). Found \(fields.count).")
            }
            if isFirstRecord {
                isFirstRecord = false
                let terms = ["英文", "词语", "单词", "英文单词", "word", "term", "english"]
                let meanings = ["释义", "中文", "中文释义", "meaning", "definition", "translation", "chinese"]
                if terms.contains(fields[0].lowercased()) && meanings.contains(fields[1].lowercased()) {
                    return
                }
            }
            guard !fields[0].isEmpty && !fields[1].isEmpty else {
                throw AppTextError("第 \(recordLine) 行的英文或释义为空。",
                                   "Line \(recordLine) has an empty term or meaning.")
            }
            let word = WordEntry(term: fields[0], meaning: fields[1])
            if let previousMeaning = termToMeaning[word.id] {
                if previousMeaning != word.meaning {
                    throw AppTextError("第 \(recordLine) 行的「\(word.term)」有多个释义，请合并到同一行。",
                                       "Line \(recordLine) repeats “\(word.term)” with a different meaning. Combine the meanings on one line.")
                }
                return
            }
            termToMeaning[word.id] = word.meaning
            words.append(word)
        }

        for character in contents {
            if state == .quoted {
                if character == "\"" {
                    state = .afterQuote
                } else {
                    field.append(character)
                    if character == "\n" {
                        line += 1
                    }
                }
                continue
            }

            if character == separator {
                fields.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
                field = ""
                state = .unquoted
            } else if character == "\n" {
                try finishRecord()
                line += 1
                recordLine = line
            } else if character == "\"" {
                if state == .afterQuote {
                    // 连续两个双引号表示字段内的一个双引号。
                    field.append(character)
                } else if !field.isEmpty {
                    throw AppTextError("第 \(line) 行有未转义的双引号。",
                                       "Line \(line) contains an unescaped double quote.")
                }
                state = .quoted
            } else if state == .afterQuote {
                throw AppTextError("第 \(line) 行的结束引号后需要分隔符或换行。",
                                   "The closing quote on line \(line) must be followed by a separator or a line break.")
            } else {
                field.append(character)
            }
        }
        guard state != .quoted else {
            throw AppTextError("第 \(recordLine) 行的双引号未闭合。",
                               "The quoted field starting on line \(recordLine) is missing its closing quote.")
        }
        try finishRecord()
        guard !words.isEmpty else {
            throw AppTextError("词表中没有可导入的词条。",
                               "The file contains no words to import.")
        }
        return words
    }

    /// 区分普通文本、引号内文本和结束引号，避免把释义里的逗号当作分列。
    private enum FieldState {
        case unquoted, quoted, afterQuote
    }
}
