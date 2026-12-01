import XCTest

/// End-to-end checks of every screen and feature, starting from a clean install.
final class FullAppUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = launch(reset: true)
    }

    // MARK: Helpers

    @discardableResult
    private func launch(reset: Bool, demo: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if reset { app.launchEnvironment["LINGUALYZER_RESET"] = "1" }
        if demo { app.launchEnvironment["LINGUALYZER_DEMO"] = "1" }
        app.launch()
        return app
    }

    private func tab(_ name: String) {
        // iPhone shows a bottom tab bar; iPadOS 18+ shows the tabs at the top.
        let inBar = app.tabBars.buttons[name]
        let button = inBar.waitForExistence(timeout: 3) ? inBar : app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Tab \(name) not found")
        button.tap()
    }

    private func text(_ label: String) -> XCUIElement {
        app.staticTexts[label].firstMatch
    }

    private func textContaining(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, maxSwipes: Int = 8) {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
    }

    private func analyze() {
        let button = app.buttons["Analyze text"]
        scrollTo(button)
        button.tap()
        XCTAssertTrue(text("Rule-based QA").waitForExistence(timeout: 15), "No result after Analyze")
    }

    // MARK: Fresh install

    func testFreshInstallShowsEmptyStatesOnEveryTab() {
        XCTAssertTrue(text("LinguAlyzer").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Analyze text"].isEnabled, "Analyze must be disabled with empty texts")

        tab("Suggestions")
        XCTAssertTrue(text("Run an analysis first").waitForExistence(timeout: 5))

        tab("Glossary")
        XCTAssertTrue(textContaining("Approved terms (7)").waitForExistence(timeout: 5))

        tab("History")
        XCTAssertTrue(text("No reviews yet").waitForExistence(timeout: 5))

        tab("About")
        XCTAssertTrue(textContaining("What it does not do").waitForExistence(timeout: 5))
        XCTAssertTrue(textContaining("Everything runs on your device").exists)

        tab("Analyze")
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: Analyze screen

    func testSampleTranslationGetsFullScore() {
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["Analyze text"].isEnabled)
        analyze()
        XCTAssertTrue(text("No automatic flags. A human review is still recommended.").exists,
                      "The clean sample should have no findings")
        XCTAssertTrue(textContaining("0 finding(s)").exists)
        XCTAssertTrue(textContaining("Arabic 100%").exists)
    }

    func testProblemTranslationIsFlagged() {
        app = launch(reset: true, demo: true)
        analyze()
        XCTAssertTrue(text("Numbers differ").exists, "3 is in the source but not in the target")
        XCTAssertTrue(text("Possible literal phrasing").exists, "«بواسطة» should be flagged")
        XCTAssertTrue(text("Latin punctuation in Arabic text").exists, "The Latin comma should be flagged")
        XCTAssertTrue(app.buttons["Review 2 suggestion(s)"].exists)
    }

    func testSwapAndClear() {
        app.buttons["Sample"].tap()
        app.buttons["Swap"].tap()
        let source = app.textViews["sourceEditor"]
        XCTAssertTrue((source.value as? String ?? "").contains("الإعدادات"), "Swap should move the Arabic text to the first box")

        app.buttons["Clear"].tap()
        XCTAssertEqual(app.textViews["sourceEditor"].value as? String ?? "", "")
        XCTAssertEqual(app.textViews["targetEditor"].value as? String ?? "", "")
        XCTAssertFalse(app.buttons["Analyze text"].isEnabled)
    }

    func testTypingAndKeyboardDoneButton() {
        let source = app.textViews["sourceEditor"]
        source.tap()
        source.typeText("Save your account.")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))

        let done = app.toolbars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Done button above the keyboard is missing")
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Keyboard did not close")
        XCTAssertTrue((source.value as? String ?? "").contains("Save your account."))
    }

    // MARK: Suggestions

    func testAcceptAndRejectSuggestionsUpdateRevisedText() {
        app = launch(reset: true, demo: true)
        analyze()
        let review = app.buttons["Review 2 suggestion(s)"]
        scrollTo(review)
        review.tap()

        XCTAssertTrue(text("Alternatives, with reasons").waitForExistence(timeout: 5))

        // Accept «بواسطة» → «عبر»
        app.buttons["Accept"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Accepted ✓"].waitForExistence(timeout: 3))
        let revised = textContaining("عبر التطبيق")
        scrollTo(revised)
        XCTAssertTrue(revised.exists, "Accepted replacement is not in the revised text")

        // Reject the comma suggestion: the Latin comma must stay
        // Second card (the comma). The first card's Reject button is still titled "Reject".
        let reject = app.buttons.matching(identifier: "Reject").element(boundBy: 1)
        scrollTo(reject)
        reject.tap()
        XCTAssertTrue(app.buttons["Rejected"].waitForExistence(timeout: 3))
        XCTAssertTrue(textContaining("متابعة,").exists, "Rejected suggestion was applied anyway")

        // Change of mind: accept it
        app.buttons["Accept"].firstMatch.tap()
        XCTAssertTrue(textContaining("متابعة،").waitForExistence(timeout: 3), "Arabic comma not applied")

        // Copy buttons respond
        let copy = app.buttons["Copy text"]
        scrollTo(copy)
        copy.tap()
        XCTAssertTrue(app.buttons["Copied ✓"].waitForExistence(timeout: 3))
        app.buttons["Copy report"].tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: Glossary

    func testGlossaryAddUseAndDelete() {
        tab("Glossary")
        let add = app.buttons["Add term"]
        XCTAssertFalse(add.isEnabled, "Add term must be disabled while fields are empty")

        let english = app.textFields["English term"]
        english.tap()
        english.typeText("review")
        let arabic = app.textFields["المقابل العربي"]
        arabic.tap()
        arabic.typeText("استعراض")
        XCTAssertTrue(add.isEnabled)
        add.tap()
        XCTAssertTrue(textContaining("Approved terms (8)").waitForExistence(timeout: 3))

        // The new term is enforced in analysis («لمراجعة» ≠ «استعراض»)
        app.terminate()
        app = launch(reset: false, demo: true)
        analyze()
        XCTAssertTrue(text("Glossary term missing").exists, "New glossary term was not checked")

        // Delete it again
        tab("Glossary")
        let row = app.cells.containing(.staticText, identifier: "review").firstMatch
        scrollTo(row)
        XCTAssertTrue(row.exists, "Added term row not found")
        row.swipeLeft()
        let delete = app.buttons.matching(NSPredicate(format: "label ==[c] 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "Swipe to delete did not show Delete")
        delete.tap()
        XCTAssertTrue(textContaining("Approved terms (7)").waitForExistence(timeout: 3))
    }

    // MARK: History and persistence

    func testHistorySavesOpensCopiesAndClears() {
        app.buttons["Sample"].tap()
        analyze()

        tab("History")
        let row = textContaining("Go to Settings")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Analysis was not saved to History")
        XCTAssertTrue(text("Score 100").exists)

        row.tap()
        XCTAssertTrue(app.navigationBars["Review"].waitForExistence(timeout: 5))
        app.buttons["Copy report"].tap()
        XCTAssertTrue(app.buttons["Copied ✓"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["Clear all history"].tap()
        let confirm = app.buttons["Delete all"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "No confirmation before deleting history")
        confirm.tap()
        XCTAssertTrue(text("No reviews yet").waitForExistence(timeout: 3))
    }

    func testClearHistoryCanBeCancelled() {
        app.buttons["Sample"].tap()
        analyze()
        tab("History")
        app.buttons["Clear all history"].tap()
        XCTAssertTrue(app.buttons["Delete all"].waitForExistence(timeout: 3))
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists {
            cancel.tap()                       // iPhone: action sheet with Cancel
        } else {
            // iPad: the dialog is a popover; tapping outside cancels it
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.1)).tap()
        }
        XCTAssertTrue(app.buttons["Delete all"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(textContaining("Go to Settings").waitForExistence(timeout: 3), "Cancel deleted the history")
    }

    func testHistoryAndGlossarySurviveRelaunch() {
        app.buttons["Sample"].tap()
        analyze()
        tab("Glossary")
        app.textFields["English term"].tap()
        app.textFields["English term"].typeText("backup")
        app.textFields["المقابل العربي"].tap()
        app.textFields["المقابل العربي"].typeText("نسخ احتياطي")
        app.buttons["Add term"].tap()

        app.terminate()
        app = launch(reset: false)

        tab("History")
        XCTAssertTrue(textContaining("Go to Settings").waitForExistence(timeout: 5), "History lost after relaunch")
        tab("Glossary")
        XCTAssertTrue(textContaining("Approved terms (8)").waitForExistence(timeout: 5), "Glossary lost after relaunch")
    }

    // MARK: Layout

    func testLandscapeAnalyzeAndTabs() {
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)       // let the rotation finish before tapping
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["Analyze text"].isEnabled, "Sample did not fill the texts")
        analyze()
        for name in ["Suggestions", "Glossary", "History", "About", "Analyze"] { tab(name) }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testLargeTextSizeDoesNotBreakAnalyze() {
        app.terminate()
        let big = XCUIApplication()
        big.launchEnvironment["LINGUALYZER_RESET"] = "1"
        big.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        big.launch()
        app = big
        app.buttons["Sample"].tap()
        analyze()
        XCTAssertEqual(app.state, .runningForeground)
    }
}
