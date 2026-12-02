import Foundation
import XCTest
@testable import WordBarCore

/// 用独立的临时数据库验证排程、恢复、回滚和词库间的身份识别。
final class LearningStoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    /// 同一词的两次评分保留两段历史；第二次答对后按成熟度延长间隔。
    func testReviewScheduleAndHistorySurviveRestart() throws {
        let word = WordEntry(term: "glimpse", meaning: "一瞥")
        let deck = WordDeck(id: "personal", name: "我的词表", words: [word])
        let store = try LearningStore(directory: directory)
        try store.saveImportedDeck(deck)
        var options = store.preferences
        options.deckID = deck.id
        options.fourGrades = true
        try store.savePreferences(options)
        try store.record(.good, for: word, now: start)
        let secondReview = start.addingTimeInterval(10 * 60)
        XCTAssertEqual(store.round(for: deck, now: start), [])
        XCTAssertEqual(store.round(for: deck, now: secondReview), [word])

        let reopened = try LearningStore(directory: directory)
        XCTAssertEqual(reopened.preferences, options)
        XCTAssertEqual(reopened.importedDecks, [deck])
        try reopened.record(.good, for: word, now: secondReview)
        XCTAssertEqual(reopened.counts(for: deck, now: secondReview.addingTimeInterval(10 * 60)).due, 0)
        let database = try LearningDatabase(directory: directory)
        var historyCount = ""
        try database.run("SELECT count(*) FROM reviews") { row in
            historyCount = String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self)
        }
        XCTAssertEqual(historyCount, "2")
    }

    /// 首次评分撤销后恢复为新词；撤销后续评分则恢复之前的到期时间，冷启动后结果一致。
    func testUndoRestoresPreviousScheduleAndActivityAcrossRestart() throws {
        let word = WordEntry(term: "recall", meaning: "回想")
        let deck = WordDeck(id: "daily", name: "日常", words: [word])
        let store = try LearningStore(directory: directory)
        try store.record(.easy, for: word, now: start)
        try store.undoLastRating(for: word.id)
        XCTAssertThrowsError(try store.undoLastRating(for: word.id))
        XCTAssertEqual(try store.weeklyActivity(now: start).last?.words, 0)
        XCTAssertEqual(try LearningStore(directory: directory).counts(for: deck, now: start).new, 1)

        try store.record(.again, for: word, now: start)
        let later = start.addingTimeInterval(24 * 3600)
        try store.record(.easy, for: word, now: later)
        XCTAssertEqual(store.counts(for: deck, now: later).due, 0)
        try store.undoLastRating(for: word.id)
        for reader in [store, try LearningStore(directory: directory)] {
            XCTAssertEqual(reader.counts(for: deck, now: later).due, 1)
            XCTAssertEqual(reader.counts(for: deck, now: later).new, 0)
            XCTAssertEqual(try reader.weeklyActivity(now: later).last?.words, 0)
            XCTAssertEqual(try reader.weeklyActivity(now: start).last?.words, 1)
        }
    }

    /// 校验数据库拒绝撤销时能重试，另一实例已写入较新评分时保留两条历史。
    func testUndoFailureAndStaleRatingLeaveHistoryIntact() throws {
        let word = WordEntry(term: "steady", meaning: "稳定的")
        let store = try LearningStore(directory: directory)
        let db = try LearningDatabase(directory: directory)
        try store.record(.again, for: word, now: start)
        try db.run("CREATE TRIGGER reject_undo BEFORE DELETE ON reviews BEGIN SELECT RAISE(ABORT, 'test'); END")
        XCTAssertThrowsError(try store.undoLastRating(for: word.id))
        try db.run("DROP TRIGGER reject_undo")
        try store.undoLastRating(for: word.id)
        try store.record(.again, for: word, now: start)
        let second = try LearningStore(directory: directory)
        try second.record(.good, for: word, now: start.addingTimeInterval(600))
        XCTAssertThrowsError(try store.undoLastRating(for: word.id))
        var revisions: [String] = []
        try db.run("SELECT revision FROM reviews ORDER BY revision") { row in
            revisions.append(String(decoding: try LearningDatabase.data(row, column: 0), as: UTF8.self))
        }
        XCTAssertEqual(revisions, ["1", "2"])
    }

    /// 夏令时切换的一周按本地自然日分组；重复评分、未来记录和七天前的词不会多算。
    func testWeeklyActivityCountsDistinctWordsByLocalDateAfterRestart() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        let today = calendar.startOfDay(for: now)
        let first = try XCTUnwrap(calendar.date(byAdding: .day, value: -6, to: today))
        let transition = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: today))
        let store = try LearningStore(directory: directory)
        let word = WordEntry(term: "spring", meaning: "春天")
        try store.record(.good, for: word, now: first.addingTimeInterval(-1))
        try store.record(.again, for: word, now: first)
        try store.record(.good, for: word, now: transition.addingTimeInterval(3600))
        try store.record(.again, for: word, now: today.addingTimeInterval(-1))
        try store.record(.good, for: word, now: today)
        try store.record(.easy, for: word, now: now)
        try store.record(.good, for: WordEntry(term: "later", meaning: "稍后"), now: now.addingTimeInterval(1))
        let reopened = try LearningStore(directory: directory)
        let days = try reopened.weeklyActivity(now: now, calendar: calendar)
        XCTAssertEqual(days.map(\.words), [1, 0, 0, 0, 1, 1, 1])
        XCTAssertEqual(days.first?.day, first)
        XCTAssertEqual(days.last?.day, today)
    }

    /// 默认先复习，穿插模式按三比一出词，并用尚有余量的一类补齐。
    func testPriorityInterleavingAndLimit() throws {
        let store = try LearningStore(directory: directory)
        let newWords = ["fresh", "next"].map { WordEntry(term: $0, meaning: "新词") }
        let dueWords = ["one", "two", "three", "four", "five", "six"].map { WordEntry(term: $0, meaning: "复习词") }
        let held = WordEntry(term: "future", meaning: "未到期")
        let deck = WordDeck(id: "test", name: "测试", words: newWords + dueWords + [held, newWords[0]])
        for word in dueWords {
            try store.record(.again, for: word, now: start)
        }
        try store.record(.easy, for: held, now: start)
        let now = start.addingTimeInterval(120)
        XCTAssertEqual(store.counts(for: deck, now: now).due, 6)
        XCTAssertEqual(store.counts(for: deck, now: now).new, 2)
        XCTAssertEqual(store.round(for: deck, now: now), dueWords + newWords)

        var options = store.preferences
        options.interleave = true
        options.roundSize = 5
        try store.savePreferences(options)
        XCTAssertEqual(store.round(for: deck, now: now).map(\.term), ["one", "two", "three", "fresh", "four"])
        options.roundSize = 10
        try store.savePreferences(options)
        XCTAssertEqual(store.round(for: deck, now: now).map(\.term), ["one", "two", "three", "fresh", "four", "five", "six", "next"])
        let onlyNew = WordDeck(id: "new", name: "新词", words: newWords)
        XCTAssertEqual(store.round(for: onlyNew, now: now), newWords)
    }

    /// 拼写在跨词库时共享，而大小写含义差异保留独立卡片。
    func testWordIdentityAcrossDecks() throws {
        let store = try LearningStore(directory: directory)
        let composed = WordEntry(term: "café", meaning: "咖啡馆")
        let decomposed = WordEntry(term: " cafe\u{301} ", meaning: "咖啡厅")
        let month = WordEntry(term: "May", meaning: "五月")
        let modal = WordEntry(term: "may", meaning: "可以")
        let deck = WordDeck(id: "terms", name: "词语", words: [decomposed, composed, month, modal])
        try store.record(.good, for: composed, now: start)
        try store.record(.good, for: month, now: start)
        XCTAssertEqual(store.round(for: deck, now: start), [modal])
    }

    /// 模拟写入被拒；未成功的评分不能消耗卡片，再次提交可以成功。
    func testWriteFailureKeepsCardEligible() throws {
        let store = try LearningStore(directory: directory)
        let word = WordEntry(term: "retry", meaning: "重试")
        let deck = WordDeck(id: "test", name: "测试", words: [word])
        let database = try LearningDatabase(directory: directory)
        try database.run("""
            CREATE TRIGGER reject_review BEFORE INSERT ON reviews
            BEGIN SELECT RAISE(ABORT, 'test failure'); END
            """)
        XCTAssertThrowsError(try store.record(.good, for: word, now: start))
        XCTAssertEqual(store.round(for: deck, now: start), [word])
        try database.run("DROP TRIGGER reject_review")
        try store.record(.good, for: word, now: start)
        XCTAssertTrue(store.round(for: deck, now: start).isEmpty)
    }

    /// 打开旧数据库时补齐原位释义默认值，其余设置、导入的两列词表与已评进度均可恢复。
    func testOldPreferencesAdoptInlineMeaningAndKeepExistingData() throws {
        let original = try LearningStore(directory: directory)
        let word = WordEntry(term: "steady", meaning: "稳定的")
        try original.record(.good, for: word, now: start)
        let database = try LearningDatabase(directory: directory)
        let oldPreferences = """
            {"deckID":"work","roundSize":6,"autoRotate":false,"intervalSeconds":47,"fourGrades":true,"interleave":true}
            """
        let oldDeck = """
            {"id":"work","name":"旧词表","words":[{"term":"steady","meaning":"稳定的"}]}
            """
        try database.run("INSERT INTO settings(id, payload) VALUES (1, ?)", [oldPreferences])
        try database.run("INSERT INTO decks(id, payload) VALUES ('work', ?)", [oldDeck])

        let restored = try LearningStore(directory: directory)
        var expected = Preferences()
        expected.deckID = "work"
        expected.roundSize = 6
        expected.autoRotate = false
        expected.intervalSeconds = 47
        expected.fourGrades = true
        expected.interleave = true
        XCTAssertTrue(restored.preferences.inlineMeaning)
        XCTAssertEqual(restored.preferences, expected)
        let deck = try XCTUnwrap(restored.importedDecks.first)
        XCTAssertEqual(deck.words, [word])
        XCTAssertEqual(restored.counts(for: deck, now: start).new, 0)
        XCTAssertEqual(restored.round(for: deck, now: start.addingTimeInterval(600)), [word])

        expected.inlineMeaning = false
        try restored.savePreferences(expected)
        XCTAssertEqual(try LearningStore(directory: directory).preferences, expected)
    }

    /// 已有损坏文件应保留供恢复，不能在打开失败时被空数据库覆盖。
    func testDamagedDatabaseIsPreserved() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("learning.sqlite3")
        let original = Data("测试损坏内容".utf8)
        try original.write(to: file)
        XCTAssertThrowsError(try LearningStore(directory: directory))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }
}
