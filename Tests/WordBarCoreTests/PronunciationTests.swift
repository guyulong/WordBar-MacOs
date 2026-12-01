import XCTest
@testable import WordBarCore

final class PronunciationTests: XCTestCase {
    func testRealAccentDifferencesAndMultipleReadings() throws {
        let tomato = Pronunciations.lookup(" TOMATO ")
        XCTAssertTrue(try XCTUnwrap(tomato.us).contains("meɪ"))
        XCTAssertTrue(try XCTUnwrap(tomato.uk).contains("ɑː"))
        let water = Pronunciations.lookup("water")
        XCTAssertTrue(try XCTUnwrap(water.us).contains("ɝ"))
        XCTAssertTrue(try XCTUnwrap(water.uk).contains("ɔː"))
        let schedule = Pronunciations.lookup("schedule")
        XCTAssertTrue(try XCTUnwrap(schedule.us).contains("sk"))
        XCTAssertTrue(try XCTUnwrap(schedule.uk).contains("ʃ"))
        let read = Pronunciations.lookup("read")
        XCTAssertTrue(try XCTUnwrap(read.us).contains(","))
        XCTAssertEqual(read.uk, "/riːd/, /red/")
    }

    func testFullPhraseBeforeWordByWordFallback() throws {
        let follow = Pronunciations.lookup("  Follow  up\n")
        XCTAssertTrue(try XCTUnwrap(follow.us).contains("oʊ"))
        XCTAssertTrue(try XCTUnwrap(follow.uk).contains("əʊ"))
        XCTAssertFalse(try XCTUnwrap(follow.us).contains(" · "))
        XCTAssertNotNil(Pronunciations.lookup("DRIVER’S LICENSE").uk)

        let imported = Pronunciations.lookup("ultraviolet zebra")
        XCTAssertTrue(try XCTUnwrap(imported.us).contains(" · "))
        XCTAssertTrue(try XCTUnwrap(imported.uk).contains(" · "))
        XCTAssertNil(Pronunciations.lookup("ultraviolet xkqzzzyy").us)
    }

    func testMissingAccentRemainsMissingAndBothDictionaryEndsCanBeRead() {
        XCTAssertNotNil(Pronunciations.lookup("'bout").us)
        XCTAssertNotNil(Pronunciations.lookup("zywicki").us)
        XCTAssertNil(Pronunciations.lookup("zywicki").uk)
        XCTAssertNil(Pronunciations.lookup("").us)
        XCTAssertNil(Pronunciations.lookup("zzzzzzzzzzzzzzzz").uk)
        XCTAssertNil(Pronunciations.lookup("中文").us)
    }

    func testAllBuiltInWordsHaveBothAccents() throws {
        let decks = try Vocabulary.builtInDecks()
        var verified = Set<String>()
        for word in decks.flatMap(\.words) where verified.insert(word.id).inserted {
            let result = Pronunciations.lookup(word.term)
            XCTAssertTrue(result.us?.hasPrefix("/") == true, "缺少美式音标：\(word.term)")
            XCTAssertTrue(result.uk?.hasPrefix("/") == true, "缺少英式音标：\(word.term)")
        }
    }
}
