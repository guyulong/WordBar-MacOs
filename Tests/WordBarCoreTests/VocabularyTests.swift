import Foundation
import XCTest
@testable import WordBarCore

final class VocabularyTests: XCTestCase {
    func testBundledDecksContainAllTermsAndIndependentMonthNames() throws {
        let decks = try Vocabulary.builtInDecks()
        XCTAssertEqual(decks.map(\.id), ["daily", "cet4", "cet6"])
        XCTAssertEqual(decks.map { $0.words.count }, [301, 4025, 5278])
        XCTAssertTrue(decks[0].words.contains { $0.term == "on the way" })
        XCTAssertTrue(decks[1].words.contains { $0.term == "may" })
        XCTAssertTrue(decks[1].words.contains { $0.term == "May" && $0.meaning.contains("五月") })
        for deck in decks {
            XCTAssertEqual(Set(deck.words.map(\.id)).count, deck.words.count)
            XCTAssertTrue(deck.words.allSatisfy { !$0.meaning.isEmpty })
        }
        XCTAssertEqual(decks[2].name, "六级词汇")
        XCTAssertEqual(Array(decks[2].words.dropFirst(1253)), decks[1].words)
        let advancedIDs = decks[2].words.prefix(1253).map(\.id)
        XCTAssertTrue(Set(advancedIDs).isDisjoint(with: decks[1].words.map(\.id)))
    }

    func testCSVHandlesBOMQuotesCommasAndMultilineMeanings() throws {
        let csv = "\u{feff}英文,中文释义\r\ncheck in,\"报到, 登记\"\r\n\"say \"\"yes\"\"\",\"说同意\r\n答应\""
        let deck = try Vocabulary.parse(Data(csv.utf8), fileName: "行程.CSV")
        XCTAssertEqual(deck.name, "行程")
        XCTAssertEqual(deck.words, [
            WordEntry(term: "check in", meaning: "报到, 登记"),
            WordEntry(term: "say \"yes\"", meaning: "说同意\n答应")
        ])
    }

    func testTSVAcceptsNoHeaderAndPreservesOrderWhileRemovingIdenticalRows() throws {
        let data = Data("  café \t 咖啡馆 \r\ncafe\u{301}\t咖啡馆\n\nMay\t五月\nmay\t可能\n".utf8)
        let deck = try Vocabulary.parse(data, fileName: "Work.tsv")
        XCTAssertEqual(deck.words.map(\.term), ["café", "May", "may"])
        let updated = try Vocabulary.parse(Data("hello,你好".utf8), fileName: "work.csv")
        XCTAssertEqual(deck.id, updated.id)
    }

    func testChineseWordAndMeaningHeaderIsSkipped() throws {
        let csv = Data("词语,释义\nmake sense,讲得通".utf8)
        let deck = try Vocabulary.parse(csv, fileName: "常用词.csv")
        XCTAssertEqual(deck.words, [WordEntry(term: "make sense", meaning: "讲得通")])
    }

    func testMalformedRecordsReportTheActualLine() {
        let cases = [
            ("yes,是\nyes,同意", 2),
            ("we,我们\nmissing", 2),
            ("too,many,fields", 1),
            ("we,", 1),
            (",空格", 1),
            ("we,broken\"quote", 1),
            ("we,\"正确\"后面有文字", 1),
            ("we,\"跨行\n释义\"\nnext,\"未闭合", 3)
        ]
        for (csv, line) in cases {
            XCTAssertThrowsError(try Vocabulary.parse(Data(csv.utf8), fileName: "失败.csv")) { error in
                XCTAssertTrue(error.localizedDescription.contains("第 \(line) 行"), error.localizedDescription)
            }
        }
    }

    func testRejectsWrongFileTypeEncodingAndEmptyDeck() {
        XCTAssertThrowsError(try Vocabulary.parse(Data([0xff]), fileName: "词表.csv"))
        XCTAssertThrowsError(try Vocabulary.parse(Data("one,一".utf8), fileName: "词表.xlsx"))
        XCTAssertThrowsError(try Vocabulary.parse(Data("word\tmeaning\n\n".utf8), fileName: "词表.tsv"))
    }
}
