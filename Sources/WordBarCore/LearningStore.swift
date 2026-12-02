import Foundation
import FSRS
import SQLite3

/// 所有词库在一个本地自然日内实际评分过的不同单词数。
public struct DailyStudyCount: Identifiable {
    public let day: Date
    public let words: Int
    public var id: Date { day }
}

/// 开始本轮时的词义、学习顺序和各词已有评分次数。历史评分本身仍由复习表保存。
public struct StudyRound: Codable {
    public let deckID: String
    public let deckName: String
    public fileprivate(set) var words: [WordEntry]
    fileprivate let initialReviews: [String: Int]
}

/// 管理本机词库、设置和复习进度；界面在主线程顺序提交学习操作。
public final class LearningStore {
    public private(set) var preferences = Preferences()
    public private(set) var importedDecks: [WordDeck] = []
    private let database: LearningDatabase
    private var cardByWordID: [String: Card] = [:]
    private var lastRating: (wordID: String, revision: Int, payload: String, previousCard: Card?)?
    private let scheduler = FSRS(parameters: .init(w: FSRSDefaults.defaultWv6))

    /// 从指定目录恢复设置、个人词库与每词最后一次评分后的卡片状态。
    public init(directory: URL) throws {
        database = try LearningDatabase(directory: directory)
        let decoder = JSONDecoder()
        try database.run("SELECT payload FROM settings WHERE id = 1") { row in
            self.preferences = try decoder.decode(Preferences.self, from: LearningDatabase.data(row, column: 0))
        }
        try database.run("SELECT payload FROM decks ORDER BY rowid") { row in
            let deck = try decoder.decode(WordDeck.self, from: LearningDatabase.data(row, column: 0))
            self.importedDecks.append(deck)
        }
        // 从每词最后一次提交恢复；之前每次评分的完整记录仍保存在库中。
        try database.run("""
            SELECT r.word_id, r.payload FROM reviews r
            JOIN (SELECT word_id, MAX(revision) AS revision FROM reviews GROUP BY word_id) latest
            ON latest.word_id = r.word_id AND latest.revision = r.revision
            """) { row in
            let id = String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self)
            let result = try decoder.decode(RecordLogItem.self, from: LearningDatabase.data(row, column: 1))
            self.cardByWordID[id] = result.card
        }
    }

    /// 校验每轮数量与轮换秒数，仅在设置写入成功后更新当前值。
    public func savePreferences(_ value: Preferences) throws {
        guard (1...100).contains(value.roundSize), (1...3600).contains(value.intervalSeconds) else {
            throw AppTextError("每轮词数需在 1 至 100 之间，轮换时间需在 1 至 3600 秒之间。",
                               "Choose 1–100 words per round and a rotation interval of 1–3600 seconds.")
        }
        let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        try database.run("""
            INSERT INTO settings(id, payload) VALUES (1, ?)
            ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
            """, [json])
        preferences = value
    }

    /// 按词库标识整批保存导入内容，重复导入同一标识时保留已有学习记录。
    public func saveImportedDeck(_ deck: WordDeck) throws {
        let json = String(decoding: try JSONEncoder().encode(deck), as: UTF8.self)
        try database.run("""
            INSERT INTO decks(id, payload) VALUES (?, ?)
            ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
            """, [deck.id, json])
        if let index = importedDecks.firstIndex(where: { $0.id == deck.id }) {
            importedDecks[index] = deck
        } else {
            importedDecks.append(deck)
        }
    }

    /// 按当前时刻统计选中词库的到期词和新词，其他词保留到以后复习。
    public func counts(for deck: WordDeck, now: Date) -> (due: Int, new: Int) {
        let available = self.availableWords(in: deck, now: now)
        return (available.due.count, available.new.count)
    }

    /// 按传入日历从六天前统计到 now，每天按拼写去重，未学习的日期也返回零。
    public func weeklyActivity(now: Date, calendar: Calendar = .current) throws -> [DailyStudyCount] {
        let today = calendar.startOfDay(for: now)
        let days = (-6...0).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: today).map { calendar.startOfDay(for: $0) }
        }
        guard let first = days.first else { return [] }
        var wordsByDay: [Date: Set<String>] = [:]
        try database.run("""
            SELECT word_id, json_extract(payload, '$.log.review') FROM reviews
            WHERE json_extract(payload, '$.log.review') BETWEEN CAST(? AS REAL) AND CAST(? AS REAL)
            """, [String(first.timeIntervalSinceReferenceDate), String(now.timeIntervalSinceReferenceDate)]) { row in
            let wordID = String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self)
            let time = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(row, 1))
            wordsByDay[calendar.startOfDay(for: time), default: []].insert(wordID)
        }
        return days.map { DailyStudyCount(day: $0, words: wordsByDay[$0]?.count ?? 0) }
    }

    /// 从当前词库选出一轮不同的词，复习词按到期时间取，新词沿用词表顺序。
    public func round(for deck: WordDeck, now: Date) -> [WordEntry] {
        let available = self.availableWords(in: deck, now: now)
        let dueWords = available.due.sorted { $0.due < $1.due }
        let newWords = available.new
        var result: [WordEntry] = []
        var dueIndex = 0
        var newIndex = 0
        var consecutiveReviews = 0
        while result.count < preferences.roundSize && (dueIndex < dueWords.count || newIndex < newWords.count) {
            // 穿插学习时每三个到期词插入一个新词，一类用尽后由另一类补足。
            let insertNew = preferences.interleave && consecutiveReviews >= 3
            if newIndex < newWords.count && (dueIndex == dueWords.count || insertNew) {
                result.append(newWords[newIndex])
                newIndex += 1
                consecutiveReviews = 0
            } else {
                result.append(dueWords[dueIndex].word)
                dueIndex += 1
                consecutiveReviews += 1
            }
        }
        return result
    }

    /// 从当前可学词构建并保存本轮。空词库返回空值，沿用已有轮次记录。
    public func beginRound(for deck: WordDeck, now: Date) throws -> StudyRound? {
        let words = self.round(for: deck, now: now)
        guard !words.isEmpty else { return nil }
        var initialReviews: [String: Int] = [:]
        for word in words {
            initialReviews[word.id] = cardByWordID[word.id]?.reps ?? 0
        }
        let round = StudyRound(deckID: deck.id, deckName: deck.name, words: words, initialReviews: initialReviews)
        try self.saveRound(round)
        return round
    }

    /// 冷启动时读取上轮快照。只要全组已经评完，就直接回到普通的开始面板。
    public func unfinishedRound() throws -> StudyRound? {
        var unfinished: StudyRound?
        try database.run("SELECT payload FROM study_round WHERE id = 1") { row in
            let round = try JSONDecoder().decode(StudyRound.self, from: LearningDatabase.data(row, column: 0))
            if !self.remainingWords(in: round).isEmpty { unfinished = round }
        }
        return unfinished
    }

    /// 按保存顺序返回仍待评分的词。评分和撤销各自只需提交原来的单次写入，崩溃后也能还原进度。
    public func remainingWords(in round: StudyRound) -> [WordEntry] {
        round.words.filter { word in
            let reviews = cardByWordID[word.id]?.reps ?? 0
            return reviews == round.initialReviews[word.id]
        }
    }

    /// 把指定的当前词移到整组末尾，成功保存后才将新顺序交给菜单栏。
    public func deferWord(_ word: WordEntry, in round: StudyRound) throws -> StudyRound {
        var updated = round
        guard let index = updated.words.firstIndex(of: word) else { return round }
        updated.words.remove(at: index)
        updated.words.append(word)
        try self.saveRound(updated)
        return updated
    }

    /// 用户主动结束本轮时移除续学入口，保留每个词已经提交的评分历史。
    public func endRound() throws {
        try database.run("DELETE FROM study_round WHERE id = 1")
    }

    /// 用一条写入替换整轮快照，开新轮和换词中断时都保留最近一次完整顺序。
    private func saveRound(_ round: StudyRound) throws {
        let json = String(decoding: try JSONEncoder().encode(round), as: UTF8.self)
        try database.run("""
            INSERT INTO study_round(id, payload) VALUES (1, ?)
            ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
            """, [json])
    }

    /// 用当前词、评级和提交时间计算新卡片；完整的评分和卡片在同一次写入中生效。
    public func record(_ grade: Grade, for word: WordEntry, now: Date) throws {
        let previous = cardByWordID[word.id] ?? FSRSDefaults().createEmptyCard(now: now)
        let rating: Rating
        switch grade {
        case .again: rating = .again
        case .hard: rating = .hard
        case .good: rating = .good
        case .easy: rating = .easy
        }
        let result = try scheduler.next(card: previous, now: now, grade: rating)
        // 保留原有 card 与 log 的结构，同一条写入追加词语快照，以便词表更新后仍能出题。
        let snapshot = GradedWordSnapshot(card: result.card, log: result.log, word: word)
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        try database.run(
            "INSERT INTO reviews(word_id, revision, payload) VALUES (?, ?, ?)",
            [word.id, String(result.card.reps), json]
        )
        lastRating = (word.id, result.card.reps, json, cardByWordID[word.id])
        cardByWordID[word.id] = result.card
    }

    /// 撤销本次运行中刚保存的指定词评分。成功后恢复原卡片，首次评分则恢复为新词。
    public func undoLastRating(for wordID: String) throws {
        let unavailable = AppTextError("这次评分已变更，无法撤销。", "This rating has changed and can no longer be undone.")
        guard let rating = lastRating, rating.wordID == wordID else { throw unavailable }
        var removed = false
        // 同时核对记录内容和最新版本，避免覆盖另一实例刚写入的学习进度。
        try database.run("""
            DELETE FROM reviews
            WHERE word_id = ? AND revision = ? AND payload = ?
              AND revision = (SELECT MAX(revision) FROM reviews WHERE word_id = ?)
            RETURNING revision
            """, [wordID, String(rating.revision), rating.payload, wordID]) { _ in
            removed = true
        }
        guard removed else { throw unavailable }
        cardByWordID[wordID] = rating.previousCard
        lastRating = nil
    }

    /// 从指定范围抽取至多 limit 道不同词的题目，完整词库仅用于补充释义与干扰项。
    public func makeQuiz(scope: QuizScope, roundWords: [WordEntry], decks: [WordDeck], now: Date,
                         limit: Int) throws -> [QuizQuestion] {
        guard limit > 0, scope != .round || !roundWords.isEmpty else { return [] }
        let history = try database.quizHistory(scope: scope, roundWords: roundWords, now: now)
        return makeQuizQuestions(scope: scope, roundWords: roundWords, decks: decks, history: history, limit: limit)
    }

    /// 保存本题首次选择的方向、对错与时间。该操作独立于 FSRS 卡片和学习历史。
    public func recordQuizAnswer(_ question: QuizQuestion, selected: Int, now: Date) throws {
        guard question.choices.indices.contains(selected), question.choices.indices.contains(question.correctIndex) else {
            throw AppTextError("选项已失效，请重新打开测验。", "This choice is unavailable. Reopen the quiz.")
        }
        let isCorrect = selected == question.correctIndex
        try database.run("""
            INSERT INTO quiz_answers(question_id, word_id, asks_for_word, is_correct, answered_at)
            VALUES (?, ?, ?, ?, ?) ON CONFLICT(question_id) DO NOTHING
            """, [question.id.uuidString, question.word.id, question.asksForWord ? "1" : "0",
                  isCorrect ? "1" : "0", String(now.timeIntervalSince1970)])
    }

    /// 统一计数与出词的资格判断；忽略重复拼写，保留词库中第一次出现的释义。
    private func availableWords(in deck: WordDeck, now: Date) -> (due: [(word: WordEntry, due: Date)], new: [WordEntry]) {
        var seen: Set<String> = []
        var dueWords: [(word: WordEntry, due: Date)] = []
        var newWords: [WordEntry] = []
        for word in deck.words {
            let id = word.id
            guard seen.insert(id).inserted else { continue }
            if let card = cardByWordID[id] {
                if card.due <= now {
                    dueWords.append((word, card.due))
                }
            } else {
                newWords.append(word)
            }
        }
        return (dueWords, newWords)
    }
}

/// 每次评分后的 FSRS 状态、评分日志和当时的词语释义；旧版本可继续解码前两个字段。
private struct GradedWordSnapshot: Encodable {
    let card: Card
    let log: ReviewLog
    let word: WordEntry
}
