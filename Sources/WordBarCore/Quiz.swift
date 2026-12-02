import Foundation
import SQLite3

/// 题目来自刚学完的一轮、本地当天评分过的词，或全部历史评分词。
public enum QuizScope: Hashable, CaseIterable {
    case round, today, history
}

/// 已打乱选项的双向选择题。asksForWord 为真时看中文选英文，反之看英文选中文。
public struct QuizQuestion: Identifiable, Equatable {
    public let id: UUID
    public let word: WordEntry
    public let asksForWord: Bool
    public let choices: [String]
    public let correctIndex: Int

    /// 为重测生成独立题号，并将原题正确答案随机插回打乱的干扰项中。
    public func shuffledForRetry() -> QuizQuestion {
        var options = choices
        let answer = options.remove(at: correctIndex)
        options.shuffle()
        let index = Int.random(in: 0...options.count)
        options.insert(answer, at: index)
        return QuizQuestion(id: UUID(), word: word, asksForWord: asksForWord, choices: options, correctIndex: index)
    }
}

/// 同一拼写的评分摘要；旧记录没有词语快照时从实际词库回查释义。
struct QuizReviewSummary {
    let wordID: String
    let againCount: Int
    let snapshot: WordEntry?
}

extension LearningDatabase {
    /// 从原始 FSRS 日志批量取得实际评分时间、遗忘次数与最后一次有效评分的词条快照。
    func quizHistory(scope: QuizScope, roundWords: [WordEntry], now: Date) throws -> [QuizReviewSummary] {
        // 旧版和新版日志都使用 JSONEncoder 默认的 2001 年参考日期，而不是 Unix 时间。
        var arguments = [String(now.timeIntervalSinceReferenceDate)]
        var wordFilter = ""
        if scope == .round {
            // 一次传入本轮所有词，由 reviews 的词语主键查找，避免每结束一轮都扫描整段历史。
            wordFilter = "AND word_id IN (SELECT value FROM json_each(?))"
            let ids = Set(roundWords.map(\.id))
            arguments.append(String(decoding: try JSONEncoder().encode(ids), as: UTF8.self))
        }
        var sql = """
            WITH graded AS (
                SELECT word_id, CASE WHEN json_type(payload, '$.word') = 'object' THEN revision END AS snapshot_revision,
                       json_extract(payload, '$.log.rating') AS rating,
                       json_extract(payload, '$.log.review') AS reviewed_at
                FROM reviews
                WHERE json_extract(payload, '$.log.review') <= CAST(? AS REAL) \(wordFilter)
            ), summary AS (
                SELECT word_id, MAX(snapshot_revision) AS last_snapshot, MAX(reviewed_at) AS last_review,
                       SUM(CASE WHEN rating = 1 THEN 1 ELSE 0 END) AS again_count
                FROM graded GROUP BY word_id
            )
            SELECT summary.word_id, summary.again_count, COALESCE(json_extract(reviews.payload, '$.word'), '')
            FROM summary LEFT JOIN reviews ON reviews.word_id = summary.word_id AND reviews.revision = summary.last_snapshot
            """
        if scope == .today {
            let midnight = Calendar.current.startOfDay(for: now)
            sql += " WHERE summary.last_review >= CAST(? AS REAL)"
            arguments.append(String(midnight.timeIntervalSinceReferenceDate))
        }
        var history: [QuizReviewSummary] = []
        let decoder = JSONDecoder()
        try self.run(sql, arguments) { row in
            let id = String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self)
            let again = Int(sqlite3_column_int64(row, 1))
            let data = try LearningDatabase.data(row, column: 2)
            var word: WordEntry?
            if !data.isEmpty {
                word = try decoder.decode(WordEntry.self, from: data)
            }
            history.append(QuizReviewSummary(wordID: id, againCount: again, snapshot: word))
        }
        return history
    }
}

/// 整理可用题干和已知释义，按范围抽题，再从完整词库中取互不混淆的选项。
func makeQuizQuestions(scope: QuizScope, roundWords: [WordEntry], decks: [WordDeck],
                       history: [QuizReviewSummary], limit: Int) -> [QuizQuestion] {
    if (scope == .round && roundWords.isEmpty) || (scope != .round && history.isEmpty) {
        return []
    }
    var wordByID: [String: WordEntry] = [:]
    var meaningsBySpelling: [String: Set<String>] = [:]
    let allWords = decks.flatMap(\.words) + roundWords + history.compactMap(\.snapshot)
    for word in allWords {
        let id = word.id
        guard !id.isEmpty, !word.meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
        if wordByID[id] == nil { wordByID[id] = word }
        // 同一个英文可能在不同词库里有不同的释义，排除干扰项时要考虑所有已知词义。
        meaningsBySpelling[id.lowercased(), default: []].insert(word.meaning)
    }
    let distractors = wordByID.values.shuffled()
    guard distractors.count >= 2 else { return [] }
    let senseKeysBySpelling = meaningsBySpelling.mapValues { meanings in
        var keys = Set<String>()
        for meaning in meanings {
            keys.formUnion(quizMeaningKeys(meaning))
        }
        return keys
    }

    let reviewByWordID = Dictionary(uniqueKeysWithValues: history.map { ($0.wordID, $0) })
    var candidates: [WordEntry]
    if scope == .round {
        candidates = roundWords
    } else {
        candidates = history.compactMap { $0.snapshot ?? wordByID[$0.wordID] }
    }
    var repeatedLapses: [WordEntry] = []
    var others: [WordEntry] = []
    var candidateIDs = Set<String>()
    for word in candidates.shuffled() {
        guard candidateIDs.insert(word.id).inserted else { continue }
        if let summary = reviewByWordID[word.id], summary.againCount >= 2 {
            repeatedLapses.append(word)
        } else {
            others.append(word)
        }
    }

    // 每两个多次遗忘词穿插一个其余词；一类用尽后由另一类补齐。
    var subjects: [WordEntry] = []
    var lapseIndex = 0
    var otherIndex = 0
    while lapseIndex < repeatedLapses.count || otherIndex < others.count {
        let end = min(lapseIndex + 2, repeatedLapses.count)
        subjects.append(contentsOf: repeatedLapses[lapseIndex..<end])
        lapseIndex = end
        if otherIndex < others.count {
            subjects.append(others[otherIndex])
            otherIndex += 1
        }
    }

    var result: [QuizQuestion] = []
    var asksForWord = false
    for word in subjects {
        let id = word.id
        guard let targetKeys = senseKeysBySpelling[id.lowercased()],
              !quizMeaningKeys(word.meaning).isEmpty else { continue }
        var usedSpellings: Set<String> = [id.lowercased()]
        var usedSenses = targetKeys
        var options = [word]
        let first = Int.random(in: distractors.indices)
        for offset in distractors.indices {
            let alternative = distractors[(first + offset) % distractors.count]
            let spelling = alternative.id.lowercased()
            guard !usedSpellings.contains(spelling), let senses = senseKeysBySpelling[spelling],
                  !senses.isEmpty, usedSenses.isDisjoint(with: senses) else { continue }
            options.append(alternative)
            usedSpellings.insert(spelling)
            usedSenses.formUnion(senses)
            if options.count == 4 { break }
        }
        guard options.count >= 2 else { continue }
        options.shuffle()
        // 每两题包含两个方向，第一题随机，单题测验也可以抽到任一方向。
        if result.count.isMultiple(of: 2) {
            asksForWord = Bool.random()
        } else {
            asksForWord.toggle()
        }
        guard let correctIndex = options.firstIndex(where: { $0.id == id }) else { continue }
        let choices = options.map { asksForWord ? $0.term : $0.meaning }
        result.append(QuizQuestion(id: UUID(), word: word, asksForWord: asksForWord,
                                   choices: choices, correctIndex: correctIndex))
        if result.count == limit { break }
    }
    return result
}

/// 将中文多义释义按常见分隔符拆开，以词义交集排除多个合理答案。
private func quizMeaningKeys(_ meaning: String) -> Set<String> {
    let separators = CharacterSet(charactersIn: "，,；;、/／|｜。\n\r()（）")
    let partsOfSpeech = ["adj.", "adv.", "vt.", "vi.", "v.", "n.", "prep.", "pron.", "conj.", "num.", "art."]
    var keys = Set<String>()
    for component in meaning.components(separatedBy: separators) {
        var key = component.lowercased().filter { !$0.isWhitespace }
        if let prefix = partsOfSpeech.first(where: { key.hasPrefix($0) }) {
            key.removeFirst(prefix.count)
        }
        // 「快速」与「快速的」等词典写法表达同一词义。
        if key.count > 1 && key.hasSuffix("的") {
            key.removeLast()
        }
        if !key.isEmpty { keys.insert(key) }
    }
    return keys
}
