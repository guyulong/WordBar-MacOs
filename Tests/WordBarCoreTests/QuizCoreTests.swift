import Foundation
import XCTest
@testable import WordBarCore

/// 在独立 SQLite 文件上验证双向选项、范围、旧评分兼容和首次答题结果。
final class QuizCoreTests: XCTestCase {
    private let apple = WordEntry(term: "apple", meaning: "苹果")
    private let pear = WordEntry(term: "pear", meaning: "梨")
    private let grape = WordEntry(term: "grape", meaning: "葡萄")
    private let peach = WordEntry(term: "peach", meaning: "桃")
    private var folder: URL!
    private var store: LearningStore!
    private var data: LearningDatabase!
    private let now = Date(timeIntervalSince1970: 1_799_998_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try LearningStore(directory: folder)
        data = try LearningDatabase(directory: folder)
    }

    override func tearDownWithError() throws {
        store = nil
        data = nil
        try FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    /// 同词题干去重，四个选项中只有一个正确答案，完整小组包含中英两个方向。
    func testRoundUsesOnlyRequestedPromptsAndValidChoices() throws {
        let source = WordDeck(id: "daily", name: "词库", words: [apple, pear, grape, peach])
        let questions = try store.makeQuiz(scope: .round, roundWords: [pear, apple, pear], decks: [source],
                                           now: now, limit: 10)
        XCTAssertEqual(Set(questions.map(\.word.id)), Set(["apple", "pear"]))
        XCTAssertEqual(questions.count, 2)
        XCTAssertEqual(Set(questions.map(\.asksForWord)), Set([true, false]))
        XCTAssertEqual(Set(questions.map(\.id)).count, 2)
        for item in questions {
            XCTAssertEqual(Set(item.choices).count, 4)
            XCTAssertEqual(item.choices[item.correctIndex], item.asksForWord ? item.word.term : item.word.meaning)
        }
        let first = try store.makeQuiz(scope: .round, roundWords: [apple], decks: [source], now: now, limit: 1)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].choices.count, 4)
        XCTAssertTrue(try store.makeQuiz(scope: .round, roundWords: [apple], decks: [], now: now, limit: 10).isEmpty)
        XCTAssertTrue(try store.makeQuiz(scope: .round, roundWords: [apple], decks: [source], now: now, limit: 0).isEmpty)
    }

    /// 多义同词、同义其他词和大小写变体不作干扰项；剩余选项数不足四个时仍可出题。
    func testOverlappingGlossesAcrossDecksNeverCompete() throws {
        let bank = WordEntry(term: "bank", meaning: "n. 银行；河岸")
        let deck = WordDeck(id: "extra", name: "扩充词库", words: [
            bank, WordEntry(term: "bank", meaning: "斜坡"), WordEntry(term: "BANK", meaning: "备用"),
            WordEntry(term: "shore", meaning: "河岸"), WordEntry(term: "slope", meaning: "斜坡"),
            WordEntry(term: "lender", meaning: "银行（贷款机构）"),
            WordEntry(term: "swift", meaning: "快速的"), WordEntry(term: "fast", meaning: "adj. 快速"),
            apple
        ])
        let question = try XCTUnwrap(store.makeQuiz(scope: .round, roundWords: [bank], decks: [deck],
                                                   now: now, limit: 1).first)
        XCTAssertEqual(question.choices.count, 3)
        if question.asksForWord {
            XCTAssertTrue(question.choices.contains("bank"))
            XCTAssertTrue(question.choices.contains("apple"))
            XCTAssertTrue(question.choices.contains("swift") || question.choices.contains("fast"))
        } else {
            XCTAssertTrue(question.choices.contains(bank.meaning))
            XCTAssertTrue(question.choices.contains(apple.meaning))
            XCTAssertTrue(question.choices.contains("快速的") || question.choices.contains("adj. 快速"))
        }
        let ambiguous = WordDeck(id: "same", name: "同义", words: [bank, WordEntry(term: "shore", meaning: "河岸")])
        XCTAssertTrue(try store.makeQuiz(scope: .round, roundWords: [bank], decks: [ambiguous],
                                         now: now, limit: 10).isEmpty)
    }

    /// 今天按本地自然日的实际评分时间取词，历史抽样优先多次遗忘的词，并兼容旧日志。
    func testHistoricalRatingsSupportTodayAndPriority() throws {
        let midnight = Calendar.current.startOfDay(for: now)
        let checkTime = midnight.addingTimeInterval(4 * 3600)
        try store.record(.again, for: apple, now: midnight.addingTimeInterval(-180))
        try store.record(.again, for: apple, now: midnight.addingTimeInterval(-90))
        try store.record(.good, for: pear, now: midnight)
        try store.record(.good, for: grape, now: checkTime.addingTimeInterval(30))
        // 还原旧版的评分 JSON；截止时刻之后的评分不会被计入题库。
        try data.run("UPDATE reviews SET payload = json_remove(payload, '$.word')")
        let source = WordDeck(id: "daily", name: "词库", words: [apple, pear, grape, peach])
        let today = try store.makeQuiz(scope: .today, roundWords: [peach], decks: [source], now: checkTime, limit: 8)
        XCTAssertEqual(today.map(\.word.id), ["pear"])
        let all = try store.makeQuiz(scope: .history, roundWords: [], decks: [source], now: checkTime, limit: 8)
        XCTAssertEqual(all.map(\.word.id), ["apple", "pear"])
        let priority = try store.makeQuiz(scope: .history, roundWords: [], decks: [source], now: checkTime, limit: 1)
        XCTAssertEqual(priority.first?.word, apple)
    }

    /// 本轮只从传入词中优先考多次遗忘的词；同样薄弱但不属于本轮的词不能成为题干。
    func testRoundPrioritizesForgottenWordsWithoutExpandingItsScope() throws {
        let early = now.addingTimeInterval(-360)
        try store.record(.again, for: pear, now: early)
        try store.record(.again, for: pear, now: now)
        try store.record(.again, for: peach, now: early)
        try store.record(.again, for: peach, now: now)
        try data.run("UPDATE reviews SET payload = json_remove(payload, '$.word')")
        let deck = WordDeck(id: "daily", name: "词库", words: [apple, pear, grape, peach])
        let round = [apple, pear, grape]
        let all = try store.makeQuiz(scope: .round, roundWords: round, decks: [deck], now: now, limit: 12)
        XCTAssertEqual(all.first?.word, pear)
        XCTAssertEqual(Set(all.map(\.word.id)), Set(round.map(\.id)))
        let limited = try store.makeQuiz(scope: .round, roundWords: round, decks: [deck], now: now, limit: 1)
        XCTAssertEqual(limited.map(\.word), [pear])
    }

    /// 词库更新并重启后仍使用评分时看到的释义。没有历史快照也找不到原词的旧记录不能凭空补释义。
    func testSnapshotSurvivesDeckReplacementAndRestart() throws {
        try store.saveImportedDeck(WordDeck(id: "work", name: "工作", words: [apple, pear]))
        try store.record(.good, for: apple, now: now)
        try store.record(.again, for: pear, now: now)
        try data.run("UPDATE reviews SET payload = json_remove(payload, '$.word') WHERE word_id = ?", ["pear"])
        let edited = WordEntry(term: "apple", meaning: "一家企业")
        try store.saveImportedDeck(WordDeck(id: "work", name: "工作", words: [edited, grape, peach]))
        let reopened = try LearningStore(directory: folder)
        let result = try reopened.makeQuiz(scope: .history, roundWords: [], decks: reopened.importedDecks,
                                           now: now, limit: 10)
        XCTAssertEqual(result.map(\.word), [apple])
    }

    /// 评分与选择题独立。多次提交同一题只保存首次方向、对错、时间，后续测验可以再次答同一词。
    func testQuizAnswerIsIdempotentAndNeverReschedules() throws {
        let source = WordDeck(id: "daily", name: "词库", words: [apple, pear, grape, peach])
        let question = try XCTUnwrap(store.makeQuiz(scope: .round, roundWords: [apple], decks: [source],
                                                   now: now, limit: 1).first)
        XCTAssertThrowsError(try store.recordQuizAnswer(question, selected: -1, now: now))
        let wrong = (question.correctIndex + 1) % question.choices.count
        try store.recordQuizAnswer(question, selected: wrong, now: now)
        try store.recordQuizAnswer(question, selected: question.correctIndex, now: now.addingTimeInterval(60))
        var rows: [[String]] = []
        try data.run("SELECT word_id, asks_for_word, is_correct, CAST(answered_at AS INTEGER) FROM quiz_answers") { row in
            let fields = try (0..<4).map { try LearningDatabase.data(row, column: Int32($0)) }
            rows.append(fields.map { String(decoding: $0, as: UTF8.self) })
        }
        XCTAssertEqual(rows, [[apple.id, question.asksForWord ? "1" : "0", "0", String(Int(now.timeIntervalSince1970))]])
        XCTAssertEqual(store.counts(for: source, now: now).new, 4)
        XCTAssertTrue(try store.makeQuiz(scope: .history, roundWords: [], decks: [source], now: now, limit: 10).isEmpty)

        let second = try XCTUnwrap(store.makeQuiz(scope: .round, roundWords: [apple], decks: [source],
                                                 now: now, limit: 1).first)
        try store.recordQuizAnswer(second, selected: second.correctIndex, now: now)
        var summary = ""
        try data.run("SELECT count(*) || ':' || sum(is_correct) FROM quiz_answers") { row in
            summary = String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self)
        }
        XCTAssertEqual(summary, "2:1")
    }
}
