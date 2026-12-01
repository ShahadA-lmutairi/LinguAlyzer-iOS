import XCTest
@testable import LinguAlyzer

final class AnalyzerTests: XCTestCase {

    private func categories(_ source: String, _ target: String, glossary: [GlossaryTerm] = []) -> [String] {
        Analyzer.review(source: source, target: target, glossary: glossary).findings.map(\.category)
    }

    func testArabicIndicDigitsCountAsTheSameNumbers() {
        XCTAssertFalse(categories("You have 3 new items.", "لديك ٣ عناصر جديدة.").contains("Numbers"))
        XCTAssertTrue(categories("You have 3 new items.", "لديك 4 عناصر جديدة.").contains("Numbers"))
    }

    func testDecimalNumbersAreNotSplitByComma() {
        XCTAssertFalse(categories("Price 1,500 SAR.", "السعر 1,500 ريال.").contains("Punctuation"))
    }

    func testPlaceholdersMustMatch() {
        XCTAssertFalse(categories("Hello {name}, you have %d messages.", "مرحبًا {name}، لديك %d رسائل.").contains("Placeholders"))
        XCTAssertTrue(categories("Hello {name}.", "مرحبًا بك.").contains("Placeholders"))
        XCTAssertTrue(categories("Tap <b>Save</b>.", "اضغط حفظ.").contains("Placeholders"))
    }

    func testLengthChecks() {
        XCTAssertTrue(categories("Your files were backed up successfully and are ready to review.", "تم.").contains("Length"))
    }

    func testDoubleSpaces() {
        XCTAssertTrue(categories("Save it.", "احفظه  الآن.").contains("Spacing"))
    }

    func testScoreStaysBetweenZeroAndHundred() {
        let terrible = Analyzer.review(source: "Delete {name} account 1 2 3 settings privacy? Tap <b>OK</b>; then continue, save.",
                                       target: "x",
                                       glossary: [GlossaryTerm(english: "settings", arabic: "الإعدادات"),
                                                  GlossaryTerm(english: "privacy", arabic: "الخصوصية")])
        XCTAssertGreaterThanOrEqual(terrible.score, 0)
        let clean = Analyzer.review(source: "Save.", target: "احفظ.", glossary: [])
        XCTAssertEqual(clean.score, 100)
    }

    func testApplyReplacesOnlyAcceptedSuggestions() throws {
        let review = Analyzer.review(source: "Tap Continue, then review.",
                                     target: "اضغط متابعة, ثم راجع بواسطة التطبيق.",
                                     glossary: [])
        let comma = try XCTUnwrap(review.suggestions.first { $0.original == "," }, "No comma suggestion")
        let phrasing = try XCTUnwrap(review.suggestions.first { $0.original == "بواسطة" })

        XCTAssertEqual(Analyzer.apply([comma], to: review.target), "اضغط متابعة، ثم راجع بواسطة التطبيق.")
        XCTAssertEqual(Analyzer.apply([phrasing], to: review.target), "اضغط متابعة, ثم راجع عبر التطبيق.")
        XCTAssertEqual(Analyzer.apply([], to: review.target), review.target)
    }

    func testCommaSuggestionKeepsNumberCommas() throws {
        let review = Analyzer.review(source: "Pay 1,500, then continue.",
                                     target: "ادفع 1,500, ثم تابع.", glossary: [])
        let comma = try XCTUnwrap(review.suggestions.first { $0.original == "," }, "No comma suggestion")
        XCTAssertEqual(Analyzer.apply([comma], to: review.target), "ادفع 1,500، ثم تابع.")
    }

    func testManualSuggestionsAreNotApplied() {
        let review = Analyzer.review(source: "It was done.", target: "يتم ذلك في الواقع.", glossary: [])
        XCTAssertFalse(review.suggestions.isEmpty)
        XCTAssertEqual(Analyzer.apply(review.suggestions, to: review.target), review.target)
    }

    func testEmptyTextsDoNotCrash() {
        _ = Analyzer.review(source: "", target: "", glossary: [])
        _ = Analyzer.review(source: "   ", target: "\n", glossary: [GlossaryTerm(english: "", arabic: "")])
        _ = ArabicText.sentenceCount("")
        _ = ArabicText.contains(term: "", in: "")
    }

    func testVeryLongTextIsFast() {
        let source = String(repeating: "Go to Settings to update your privacy preferences. ", count: 400)
        let target = String(repeating: "انتقل إلى الإعدادات لتحديث تفضيلات الخصوصية. ", count: 400)
        measure {
            _ = Analyzer.review(source: source, target: target, glossary: [GlossaryTerm(english: "settings", arabic: "الإعدادات")])
        }
    }

    func testReviewSurvivesSavingAndLoading() throws {
        let review = Analyzer.review(source: "Tap Continue, then save 3 items.",
                                     target: "اضغط متابعة, ثم احفظ بواسطة التطبيق.", glossary: [])
        let data = try JSONEncoder().encode([review])
        let decoded = try JSONDecoder().decode([Review].self, from: data)
        XCTAssertEqual(decoded.first, review)
    }

    func testReportContainsTheEssentials() {
        let review = Analyzer.review(source: "Tap Continue, then save.", target: "اضغط متابعة, ثم احفظ.", glossary: [])
        let report = review.report(finalText: "اضغط متابعة، ثم احفظ.")
        XCTAssertTrue(report.contains("\(review.score)"))
        XCTAssertTrue(report.contains("اضغط متابعة، ثم احفظ."))
    }
}
