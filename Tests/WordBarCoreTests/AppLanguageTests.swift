import Foundation
import XCTest
@testable import WordBarCore

final class AppLanguageTests: XCTestCase {
    /// 真实旧版数据库只保存已有选项；升级后继承这些值，再次保存和重开时保留用户的新选择。
    func testLegacySettingsAcquireDefaultsAndSaveNewPreferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = """
            {"deckID":"cet6","roundSize":16,"autoRotate":false,"intervalSeconds":19,
             "fourGrades":true,"interleave":true,"inlineMeaning":false}
            """
        let database = try LearningDatabase(directory: directory)
        try database.run("INSERT INTO settings(id, payload) VALUES (1, ?)", [legacy])

        let store = try LearningStore(directory: directory)
        var options = store.preferences
        XCTAssertEqual(options.language, .chinese)
        XCTAssertFalse(options.quizAfterRound)
        XCTAssertEqual(options.deckID, "cet6")
        XCTAssertEqual(options.roundSize, 16)
        XCTAssertEqual(options.intervalSeconds, 19)
        XCTAssertFalse(options.autoRotate)
        XCTAssertTrue(options.fourGrades)
        XCTAssertTrue(options.interleave)
        XCTAssertFalse(options.inlineMeaning)

        options.language = .english
        options.quizAfterRound = true
        try store.savePreferences(options)
        XCTAssertEqual(try LearningStore(directory: directory).preferences, options)
    }

    /// 英文错误保留用户修复导入所需的实际行号；旧调用仍可取得原中文说明。
    func testImportErrorCanBeRenderedInEitherLanguage() {
        let csv = Data("work,工作\nmissing".utf8)
        XCTAssertThrowsError(try Vocabulary.parse(csv, fileName: "words.csv")) { error in
            XCTAssertEqual(error.localizedDescription, "第 2 行有 1 列，需要英文和释义两列。")
            XCTAssertEqual(AppLanguage.chinese.errorDescription(error), error.localizedDescription)
            XCTAssertEqual(AppLanguage.english.errorDescription(error),
                           "Expected two columns on line 2 (term and meaning). Found 1.")
        }
        XCTAssertThrowsError(try Vocabulary.parse(Data([0xff]), fileName: "words.tsv")) { error in
            XCTAssertTrue(AppLanguage.english.errorDescription(error).contains("valid UTF-8 text"))
        }
    }

    /// 设置越界和数据库无法打开时，英文诊断保留范围或底层原因。
    func testEnglishValidationAndDatabaseErrors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LearningStore(directory: directory)
        var options = store.preferences
        options.roundSize = 0
        XCTAssertThrowsError(try store.savePreferences(options)) { error in
            XCTAssertTrue(AppLanguage.english.errorDescription(error).contains("1–100 words"))
        }

        let invalidDirectory = directory.appendingPathComponent("blocked")
        let databasePath = invalidDirectory.appendingPathComponent("learning.sqlite3")
        try FileManager.default.createDirectory(at: databasePath, withIntermediateDirectories: true)
        XCTAssertThrowsError(try LearningStore(directory: invalidDirectory)) { error in
            XCTAssertTrue(AppLanguage.english.errorDescription(error).contains("open the study database"))
        }
    }

    /// 语言只改变内置库名，用户自建词库的名称仍与其原文件一致。
    func testOnlyBuiltInDeckNamesUseTheSelectedLanguage() throws {
        let decks = try Vocabulary.builtInDecks()
        XCTAssertEqual(decks.map(AppLanguage.english.deckName), ["Everyday English", "CET-4 Vocabulary", "CET-6 Vocabulary"])
        XCTAssertEqual(decks.map(AppLanguage.chinese.deckName), ["日常英语", "四级词汇", "六级词汇"])
        let custom = try Vocabulary.parse(Data("apple,苹果".utf8), fileName: "我的生词.csv")
        XCTAssertEqual(AppLanguage.english.deckName(custom), "我的生词")
        XCTAssertEqual(custom.words.first?.meaning, "苹果")
    }
}
