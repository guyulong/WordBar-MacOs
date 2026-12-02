import XCTest
import WordBarCore
@testable import WordBar

/// 验证学习轮次、测验窗口与本地记录在真实模型中的衔接。
final class QuizSessionTests: XCTestCase {
    /// 整轮评分触发测验，提前结束不会触发；作答、切换语言和重复点击不会改变 FSRS 进度。
    @MainActor func testCompletedRoundOpensQuizOnceAndSupportsLanguageSwitch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常英语", words: [
            WordEntry(term: "one", meaning: "一"), WordEntry(term: "two", meaning: "二"), WordEntry(term: "three", meaning: "三")
        ])
        let store = try LearningStore(directory: folder)
        let model = AppModel(store: store, builtIns: [deck])
        var settings = model.preferences
        settings.quizAfterRound = true
        settings.roundSize = 2
        model.update(settings)
        var opened = 0
        model.presentQuiz = { opened += 1 }
        model.start()
        model.end()
        XCTAssertFalse(model.isRoundComplete)
        XCTAssertEqual(opened, 0)
        model.start()
        for _ in 0..<2 {
            let id = try XCTUnwrap(model.current?.id)
            model.revealInline()
            model.rate(.good, wordID: id)
        }
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(model.isRoundComplete)
        XCTAssertEqual(model.quizScope, .round)
        XCTAssertEqual(Set(model.quizQuestions.map { $0.word.id }), ["one", "two"])
        let q = try XCTUnwrap(model.quizQuestions.first)
        let wrong = (q.correctIndex + 1) % q.choices.count
        model.answerQuiz(wrong, questionID: q.id)
        model.answerQuiz(q.correctIndex, questionID: q.id)
        XCTAssertEqual(model.quizSelection, wrong)
        XCTAssertEqual(model.quizCorrectCount, 0)
        settings.language = .english
        model.update(settings)
        XCTAssertEqual(model.quizQuestions.first?.id, q.id)
        model.advanceQuiz()
        let second = model.quizQuestions[1]
        model.answerQuiz(q.correctIndex, questionID: q.id)
        XCTAssertNil(model.quizSelection)
        model.answerQuiz(second.correctIndex, questionID: second.id)
        model.advanceQuiz()
        XCTAssertEqual(model.quizIndex, 2)
        XCTAssertEqual(model.quizCorrectCount, 1)
        XCTAssertEqual(model.missedAnswers.map(\.selected), [q.choices[wrong]])
        model.retryMistakes()
        XCTAssertTrue(model.isRetryingMistakes)
        XCTAssertEqual(model.quizQuestions.map(\.word), [q.word])
        let retry = try XCTUnwrap(model.quizQuestions.first)
        XCTAssertNotEqual(retry.id, q.id)
        XCTAssertEqual(retry.choices[retry.correctIndex], q.choices[q.correctIndex])
        XCTAssertEqual(Set(retry.choices), Set(q.choices))
        model.answerQuiz(wrong, questionID: q.id)
        XCTAssertNil(model.quizSelection)
        model.answerQuiz(retry.correctIndex, questionID: retry.id)
        model.advanceQuiz()
        XCTAssertEqual(model.quizCorrectCount, 1)
        XCTAssertTrue(model.missedAnswers.isEmpty)
        model.retryMistakes()
        XCTAssertEqual(model.quizIndex, 1)
        model.closeQuiz()
        XCTAssertFalse(model.quizIsOpen)
        XCTAssertTrue(model.isRoundComplete)
        model.start()
        XCTAssertEqual(model.current?.id, "three")
        XCTAssertFalse(model.isRoundComplete)
        let reopened = try LearningStore(directory: folder)
        XCTAssertEqual(reopened.preferences.language, .english)
        XCTAssertEqual(reopened.counts(for: deck, now: Date()).new, 1)
    }

    /// 轮中手动测验只考已经评分的词，返回后继续原先的学习顺序。
    @MainActor func testManualQuizPausesAndResumesExistingRound() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let words = [WordEntry(term: "rain", meaning: "雨"), WordEntry(term: "cloud", meaning: "云"),
                     WordEntry(term: "snow", meaning: "雪")]
        let deck = WordDeck(id: "daily", name: "日常", words: words)
        let store = try LearningStore(directory: folder)
        let model = AppModel(store: store, builtIns: [deck])
        model.startQuiz(.history)
        XCTAssertTrue(model.quizQuestions.isEmpty)
        model.closeQuiz()
        model.start()
        model.revealInline()
        model.rate(.good, wordID: "rain")
        model.startQuiz(.today)
        XCTAssertEqual(model.quizQuestions.map { $0.word.id }, ["rain"])
        model.rotateIfReady()
        XCTAssertEqual(model.current?.id, "cloud")
        model.closeQuiz()
        model.rotateIfReady()
        XCTAssertEqual(model.current?.id, "snow")
        XCTAssertEqual(model.completed, 1)
    }
}
