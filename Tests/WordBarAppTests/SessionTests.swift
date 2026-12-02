import XCTest
import WordBarCore
@testable import WordBar

/// 通过应用模型验证从菜单栏打开、评分、换词到重启恢复的完整流程。
final class SessionTests: XCTestCase {
    /// 重新打开数据库后先等待用户继续，保留轮换和跳词顺序，即使词库或下轮词数已经变化。
    @MainActor func testResumeAfterRestartKeepsOrderProgressAndFullRoundQuiz() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let words = ["one", "two", "three", "four"].map { WordEntry(term: $0, meaning: "旧词义 " + $0) }
        let deck = WordDeck(id: "daily", name: "日常", words: words)
        do {
            let store = try LearningStore(directory: folder)
            try store.record(.again, for: words[0], now: Date().addingTimeInterval(-86400))
            let first = AppModel(store: store, builtIns: [deck])
            first.start()
            first.revealInline()
            first.rate(.again, wordID: "one")
            first.setPanelOpen(true)
            first.skip(wordID: "two")
            first.setPanelOpen(false)
            first.rotateIfReady()
            XCTAssertEqual(first.current, words[3])
            first.revealInline()
            first.togglePause()
            var prefs = first.preferences
            prefs.roundSize = 1
            prefs.quizAfterRound = true
            first.update(prefs)
        }
        let revised = WordDeck(id: deck.id, name: deck.name, words: [WordEntry(term: "new", meaning: "新的")])
        let store = try LearningStore(directory: folder)
        let next = AppModel(store: store, builtIns: [revised])
        XCTAssertTrue(next.hasSavedRound)
        XCTAssertNil(next.current)
        XCTAssertEqual(next.completed, 1)
        XCTAssertEqual(next.roundTotal, 4)
        next.rotateIfReady()
        next.start()
        next.startQuiz(.today)
        next.resumeSavedRound()
        XCTAssertNil(next.current)
        next.closeQuiz()
        next.resumeSavedRound()
        XCTAssertFalse(next.isRoundPaused)
        XCTAssertNil(next.inlineWordID)
        for word in [words[3], words[1], words[2]] {
            XCTAssertEqual(next.current, word)
            next.revealInline()
            next.rate(.good, wordID: word.id)
        }
        XCTAssertTrue(next.isRoundComplete)
        XCTAssertEqual(Set(next.quizQuestions.map { $0.word.id }), Set(words.map(\.id)))
        XCTAssertEqual(try store.weeklyActivity(now: Date()).last?.words, 4)
        XCTAssertFalse(try AppModel(store: LearningStore(directory: folder), builtIns: [revised]).hasSavedRound)
    }

    /// 在最后一词完成并触发测验后，关闭测验可撤销该评分，重新评分和下一轮各自只记一次。
    @MainActor func testUndoFinalFourGradeRatingAfterQuiz() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let word = WordEntry(term: "one", meaning: "一")
        let next = WordEntry(term: "two", meaning: "二")
        let deck = WordDeck(id: "daily", name: "日常", words: [word, next])
        let store = try LearningStore(directory: folder)
        let model = AppModel(store: store, builtIns: [deck])
        var prefs = model.preferences
        prefs.roundSize = 1
        prefs.fourGrades = true
        prefs.quizAfterRound = true
        model.update(prefs)
        model.dismissPanel = { [weak model] in model?.setPanelOpen(false) }
        model.start()
        model.setPanelOpen(true)
        model.rate(.easy, wordID: word.id)
        XCTAssertTrue(model.isRoundComplete)
        XCTAssertTrue(model.quizIsOpen)
        model.undoLastRating()
        XCTAssertEqual(model.completed, 1)
        model.closeQuiz()
        model.undoLastRating()
        model.undoLastRating()
        XCTAssertEqual(model.current, word)
        XCTAssertFalse(model.isRoundComplete)
        XCTAssertEqual(model.roundTotal, 1)
        XCTAssertEqual(model.completed, 0)
        model.setPanelOpen(true)
        model.rate(.hard, wordID: word.id)
        XCTAssertTrue(model.quizIsOpen)
        model.closeQuiz()
        XCTAssertEqual(try store.weeklyActivity(now: Date()).last?.words, 1)
        model.start()
        model.undoLastRating()
        XCTAssertEqual(model.current, next)
        XCTAssertEqual(model.completed, 0)
        model.end()
        XCTAssertNil(model.lastRatedWord)
    }

    /// 手动暂停覆盖轮换计时、设置关闭与系统唤醒；继续后重新计时，保留队列和已评数量。
    @MainActor func testPauseSurvivesOtherWindowsAndResumesSameWord() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let words = ["one", "two", "three"].map { WordEntry(term: $0, meaning: $0) }
        let deck = WordDeck(id: "daily", name: "日常", words: words)
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        var prefs = model.preferences
        prefs.intervalSeconds = 1
        model.update(prefs)
        model.start()
        model.revealInline()
        model.rate(.good, wordID: "one")
        model.revealInline()
        model.togglePause()
        model.setSuspended(true)
        model.setSuspended(false)
        model.setSettingsOpen(true)
        model.setSettingsOpen(false)
        model.startQuiz(.today)
        model.closeQuiz()
        model.revealInline()
        model.setPanelOpen(true)
        model.rate(.good, wordID: "two")
        model.skip(wordID: "two")
        model.setPanelOpen(false)
        model.undoLastRating()
        model.rotateIfReady()
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        XCTAssertTrue(model.isRoundPaused)
        XCTAssertNil(model.inlineWordID)
        XCTAssertEqual(model.current, words[1])
        XCTAssertEqual(model.completed, 1)
        model.togglePause()
        XCTAssertFalse(model.isRoundPaused)
        XCTAssertEqual(model.current, words[1])
        let rotated = expectation(description: "继续后恢复轮换")
        model.labelDidChange = { [weak model] in
            if model?.current == words[2] { rotated.fulfill() }
        }
        wait(for: [rotated], timeout: 3)
        model.end()
    }

    /// 已打开的卡片不参与自动轮换，陈旧或重复的按钮回调不能写错评分。
    @MainActor func testPendingRotationNeverGradesAnotherCard() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常", words: [
            WordEntry(term: "glimpse", meaning: "一瞥"), WordEntry(term: "steady", meaning: "稳定的"),
            WordEntry(term: "narrow", meaning: "狭窄的")
        ])
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        model.dismissPanel = { [weak model] in model?.setPanelOpen(false) }
        model.start()
        XCTAssertEqual(model.roundTotal, 3)
        XCTAssertEqual(model.current?.id, "glimpse")
        model.rotateIfReady()
        XCTAssertEqual(model.current?.id, "steady")
        model.setPanelOpen(true)
        model.rotateIfReady()
        model.rate(.good, wordID: "glimpse")
        XCTAssertEqual(model.completed, 0)
        model.rate(.good, wordID: "steady")
        model.rate(.good, wordID: "steady")
        XCTAssertEqual(model.completed, 1)
        XCTAssertEqual(model.current?.id, "narrow")
        model.setPanelOpen(true)
        model.skip(wordID: "narrow")
        XCTAssertEqual(model.current?.id, "glimpse")
        model.setSettingsOpen(true)
        model.rotateIfReady()
        XCTAssertEqual(model.current?.id, "glimpse")
        model.setSettingsOpen(false)
        model.end()
        let restored = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        XCTAssertNil(restored.current)
        XCTAssertEqual(restored.counts.new, 2)
    }

    /// 验证实际主循环计时器，在打开释义和重新放回菜单栏时分别暂停和恢复。
    @MainActor func testTimerWaitsForReviewPanelToClose() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常", words: [
            WordEntry(term: "one", meaning: "一"), WordEntry(term: "two", meaning: "二")
        ])
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        var prefs = model.preferences
        prefs.intervalSeconds = 1
        model.update(prefs)
        model.start()
        model.setPanelOpen(true)
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        XCTAssertEqual(model.current?.id, "one")
        let rotated = expectation(description: "关闭释义后自动换到第二个词")
        model.labelDidChange = { [weak model] in
            if model?.current?.id == "two" {
                model?.setPanelOpen(true)
                rotated.fulfill()
            }
        }
        model.setPanelOpen(false)
        wait(for: [rotated], timeout: 3)
        XCTAssertEqual(model.completed, 0)
        XCTAssertEqual(model.current?.id, "two")
    }

    /// 原位释义必须停住当前词；只接收对该词的两档评分，重复或陈旧回调不能计数。
    @MainActor func testInlineMeaningPausesRotationAndAcceptsOnlyCurrentTwoGradeReview() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常", words: [
            WordEntry(term: "one", meaning: "一"), WordEntry(term: "two", meaning: "二")
        ])
        let store = try LearningStore(directory: folder)
        let model = AppModel(store: store, builtIns: [deck])
        var prefs = model.preferences
        prefs.intervalSeconds = 1
        model.update(prefs)
        model.start()
        model.rate(.good, wordID: "one")
        XCTAssertEqual(model.completed, 0)
        model.revealInline()
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        model.rotateIfReady()
        XCTAssertEqual(model.inlineWordID, "one")
        XCTAssertEqual(model.current?.id, "one")

        model.rate(.easy, wordID: "one")
        model.rate(.hard, wordID: "one")
        model.rate(.good, wordID: "two")
        XCTAssertEqual(model.completed, 0)
        XCTAssertEqual(store.counts(for: deck, now: Date()).new, 2)
        model.rate(.again, wordID: "one")
        model.rate(.good, wordID: "one")
        XCTAssertEqual(model.current?.id, "two")
        XCTAssertNil(model.inlineWordID)
        XCTAssertEqual(model.completed, 1)
        XCTAssertEqual(store.counts(for: deck, now: Date()).new, 1)
    }

    /// 真实文件导入后可立即选择、完成一轮、恢复设置和进度，坏文件不改变已保存的数据。
    @MainActor func testImportedRoundCompletesAndSettingsSurviveRestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LearningStore(directory: folder)
        let model = AppModel(store: store, builtIns: [])
        let file = folder.appendingPathComponent("工作.csv")
        try Data("词语,释义\nfollow up,跟进\n".utf8).write(to: file)
        model.importURL(file)
        XCTAssertEqual(model.selectedDeck?.name, "工作")
        XCTAssertEqual(model.counts.new, 1)
        var prefs = model.preferences
        prefs.fourGrades = true
        prefs.autoRotate = false
        prefs.roundSize = 1
        model.update(prefs)
        model.start()
        model.rotateIfReady()
        model.setPanelOpen(true)
        model.rate(.easy, wordID: "follow up")
        XCTAssertNil(model.current)
        XCTAssertEqual(model.completed, 1)
        try Data("word,meaning\ninvalid\n".utf8).write(to: file)
        model.importURL(file)
        XCTAssertTrue(model.notice?.contains("第 2 行") == true)
        let restored = AppModel(store: try LearningStore(directory: folder), builtIns: [])
        XCTAssertEqual(restored.selectedDeck?.words.count, 1)
        XCTAssertEqual(restored.preferences, prefs)
        XCTAssertEqual(restored.counts.new, 0)
        restored.start()
        XCTAssertNil(restored.current)
    }
}
