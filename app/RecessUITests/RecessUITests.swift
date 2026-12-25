import XCTest

final class RecessUITests: XCTestCase {
    private let note = "别开声音。回来核对表格第二列。"

    #if targetEnvironment(simulator)
    @MainActor
    func testDecliningDeepSeekPreservesOriginalAndAllowsOfflineStart() {
        let app = launchClean()
        enterSampleG(in: app)
        tap("home.deepseek", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        tap("consent.local", in: app)
        XCTAssertTrue(app.staticTexts["本地方案，保留原话"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["consent.send"].waitForNonExistence(timeout: 5))
        tap("confirm.start", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    }
    #endif

    @MainActor
    func testOfflineNoteSurvivesExtensionAndClearsAfterResume() {
        let app = launchClean()
        startSampleG(in: app)
        XCTAssertTrue(app.buttons["resting.finish"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))

        tap("result.extend", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))

        tap("result.resume", in: app)
        XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[note].exists)
        let editor = app.textViews["home.note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertFalse((editor.value as? String ?? "").contains(note))
    }

    @MainActor
    func testManualReturnCardShowsNextActionAndPreservesOriginalNote() {
        let app = launchClean()
        prepareSampleG(in: app)
        tap("card.edit", in: app)
        let nextAction = "核对第二列"
        // A vertically expanding SwiftUI TextField may expose a text view in XCTest.
        let field = app.descendants(matching: .any).matching(identifier: "card.nextAction").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(nextAction)
        tap("card.save", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))

        tap("confirm.start", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[nextAction].waitForExistence(timeout: 5))
        tap("note.original", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTimerOnlySkipsConfirmationAndLeavesNoTask() {
        let app = launchClean()
        tap("home.minutes.1", in: app)
        tap("home.timer", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts["现在想接着学吗？"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["note.delete"].exists)
        tap("result.done", in: app)
        XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeletedNoteDoesNotReturnWhenReopeningResult() {
        let app = launchClean()
        startSampleG(in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        tap("note.delete", in: app)
        let confirm = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "删除留言", "note.delete")
        ).firstMatch
        if confirm.waitForExistence(timeout: 2) {
            confirm.tap()
        }
        XCTAssertTrue(app.staticTexts[note].waitForNonExistence(timeout: 5))

        // Keep the session open so that restoration exercises deletion, not normal cleanup.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[note].exists)
        XCTAssertFalse(app.buttons["note.delete"].exists)
    }
}

@MainActor
private extension RecessUITests {
    func launchClean() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let reset = "-recess-ui-testing-reset"
        app.launchArguments += ["-recess-ui-testing", reset]
        app.launch()
        // A second launch within this test must read the original persisted session.
        app.launchArguments.removeAll { $0 == reset }
        return app
    }

    func startSampleG(in app: XCUIApplication) {
        prepareSampleG(in: app)
        tap("confirm.start", in: app)
    }

    func prepareSampleG(in app: XCUIApplication) {
        enterSampleG(in: app)
        tap("home.suggest", in: app)
        XCTAssertTrue(app.staticTexts["本地方案，保留原话"].waitForExistence(timeout: 6))
    }

    func enterSampleG(in app: XCUIApplication) {
        tap("home.minutes.1", in: app)
        tap("home.scene", in: app)
        tap("图书馆", in: app)
        let editor = app.textViews["home.note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(note)
        if app.buttons["完成"].waitForExistence(timeout: 2) {
            tap("完成", in: app)
        }
    }

    func tap(_ identifier: String, in app: XCUIApplication,
             file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "找不到按钮 \(identifier)",
                      file: file, line: line)
        let scroll = app.scrollViews.firstMatch
        if !button.isHittable && scroll.exists {
            for _ in 0..<3 {
                if button.frame.maxY < scroll.frame.minY {
                    scroll.swipeDown()
                } else {
                    scroll.swipeUp()
                }
                if button.isHittable { break }
            }
        }
        XCTAssertTrue(button.isHittable, "按钮无法点击 \(identifier)", file: file, line: line)
        button.tap()
    }
}
