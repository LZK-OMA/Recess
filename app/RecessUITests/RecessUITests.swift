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

    #if DEBUG && RECESS_FIXTURE && targetEnvironment(simulator)
    // Requires node server/fixture.mjs --delays. A normal build must never send.
    @MainActor
    func testFixtureSlowInitialFallback() throws {
        let app = launchClean()
        let original = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
        enterNote(original, minutes: 3, scene: "图书馆", in: app)
        tap("home.deepseek", in: app)
        sendToFixture(in: app)
        let visible = try checkFallback(in: app, minutes: 3, name: "A-5000")
        XCTAssertTrue(app.staticTexts[original].exists)
        tap("confirm.start", in: app)
        XCTAssertTrue(app.buttons["resting.finish"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["原位静休"].exists)
        attachScreen("A-休息中", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
        attachScreen("A-结束", in: app)
        XCTAssertLessThanOrEqual(visible, 3000)
    }

    @MainActor
    func testFixtureSlowCorrectionKeepsManualCard() throws {
        let app = launchClean()
        let original = "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。"
        enterNote(original, minutes: 5, scene: "课间", in: app)
        tap("home.deepseek", in: app)
        sendToFixture(in: app)
        let initial = app.staticTexts["fixture.acceptedCard"]
        XCTAssertTrue(initial.waitForExistence(timeout: 6))
        XCTAssertEqual(initial.label, "附近走走")
        tap("card.edit", in: app)
        let fields = app.descendants(matching: .any)
        let next = fields.matching(identifier: "card.nextAction").firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        next.typeText("再看批注")
        let edited = try XCTUnwrap(next.value as? String)
        XCTAssertTrue(edited.contains("再看批注"))
        let progress = fields.matching(identifier: "card.progress").firstMatch
        progress.tap()
        progress.typeText("已圈出第一行")
        tap("card.save", in: app)
        XCTAssertTrue(next.waitForNonExistence(timeout: 5))

        func correct(_ text: String) {
            let field = app.textFields["confirm.correction"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(text + "\n")
            sendToFixture(in: app)
        }
        func checkCard() {
            for text in [edited, "已圈出第一行", original] {
                XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5))
            }
        }
        correct("只剩三分钟。")
        XCTAssertTrue(app.staticTexts["fixture.preservedManual"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["3 分钟 · 离座 · 静音"].exists)
        checkCard()
        attachScreen("C-手改后采纳", in: app)
        correct("只剩一分钟，也不能出去了。")
        let visible = try checkFallback(in: app, minutes: 1, name: "C-8000")
        checkCard()
        tap("confirm.start", in: app)
        XCTAssertTrue(app.buttons["resting.finish"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["原位静休"].exists)
        attachScreen("C-休息中", in: app)
        tap("resting.finish", in: app)
        tap("note.original", in: app)
        checkCard()
        attachScreen("C-结束", in: app)
        XCTAssertLessThanOrEqual(visible, 3000)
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
        enterNote(note, minutes: 1, scene: "图书馆", in: app)
    }

    func enterNote(_ note: String, minutes: Int, scene: String, in app: XCUIApplication) {
        tap("home.minutes.\(minutes)", in: app)
        tap("home.scene", in: app)
        tap(scene, in: app)
        let editor = app.textViews["home.note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(note)
        if app.buttons["完成"].waitForExistence(timeout: 2) {
            tap("完成", in: app)
        }
    }

    #if DEBUG && RECESS_FIXTURE && targetEnvironment(simulator)
    func sendToFixture(in app: XCUIApplication) {
        guard app.staticTexts["consent.fixture"].waitForExistence(timeout: 5) else {
            XCTFail("授权页没有本机模拟服务标记，已停止发送")
            return
        }
        tap("consent.send", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForNonExistence(timeout: 5))
    }

    func checkFallback(in app: XCUIApplication, minutes: Int, name: String) throws -> Int {
        let title = app.staticTexts["fixture.clientDeadline.visible"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        XCTAssertEqual(title.label, "原位静休")
        XCTAssertTrue(app.staticTexts["\(minutes) 分钟 · 不离座 · 静音"].exists)
        XCTAssertTrue(app.buttons["confirm.start"].isEnabled)
        let values = try XCTUnwrap(title.value as? String).split(separator: ",")
        XCTAssertEqual(values.count, 2)
        let terminal = try XCTUnwrap(Int(values[0]))
        let visible = try XCTUnwrap(Int(values[1]))
        XCTAssertGreaterThanOrEqual(terminal, 2900)
        XCTAssertGreaterThanOrEqual(visible, terminal)
        let timing = "\(name) terminalMs=\(terminal) renderMs=\(visible - terminal) localVisibleMs=\(visible)"
        print(timing)
        attachScreen(timing, in: app)
        return visible
    }

    func attachScreen(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    #endif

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
