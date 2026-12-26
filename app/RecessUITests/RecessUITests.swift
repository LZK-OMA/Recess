import XCTest
import UIKit

final class RecessUITests: XCTestCase {
    private let note = "别开声音。回来核对表格第二列。"

    @MainActor
    func testOneTapDefaultRestAndDoubleTap() {
        let app = launchClean()
        for doubleTap in [false, true] {
            assertHomeTime(5, in: app)
            let start = app.buttons["home.start"]
            XCTAssertTrue(start.isHittable)
            XCTAssertTrue(app.buttons["home.timer"].isHittable)
            XCTAssertTrue(app.buttons["home.minutes.5"].isSelected)
            XCTAssertFalse(app.textViews["home.note"].exists)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            if !doubleTap { attachScreen("Q1-默认首页", in: app) }
            let began = Date()
            if doubleTap { start.doubleTap() } else { start.tap() }
            assertCountdown(5, since: began, in: app)
            XCTAssertTrue(app.staticTexts["原位静休"].exists)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertFalse(app.buttons["confirm.start"].exists)
            XCTAssertFalse(app.buttons["consent.send"].exists)
            if !doubleTap { attachScreen("Q1-原位静休", in: app) }
            tap("resting.finish", in: app)
            tap("result.resume", in: app)
        }
        assertHomeTime(5, in: app)
    }

    @MainActor
    func testCustomDurationsCancelAndRestoreWithLocalNote() {
        let app = launchClean()
        chooseMinutes(2, cancel: true, in: app)
        assertHomeTime(5, in: app)
        chooseMinutes(3, in: app)
        XCTAssertTrue(app.buttons["home.minutes.3"].isSelected)
        for minutes in [2, 10, 30] {
            chooseMinutes(minutes, in: app)
            assertHomeTime(minutes, in: app)
            XCTAssertFalse(app.buttons["home.swap"].exists)
            if minutes == 10 {
                writeNote(note, in: app)
                let hint = NSPredicate(format: "label CONTAINS %@", "AI 整理支持 1、3、5 分钟")
                XCTAssertTrue(app.staticTexts.matching(hint).firstMatch.waitForExistence(timeout: 5))
                let deepSeek = app.buttons["home.deepseek"]
                XCTAssertFalse(deepSeek.exists && deepSeek.isEnabled)
                tap("home.local", in: app)
                XCTAssertFalse(app.buttons["consent.send"].exists)
            }
            let began = Date()
            tap("home.start", in: app)
            let initial = assertCountdown(minutes, since: began, in: app)
            XCTAssertTrue(app.staticTexts["原位静休"].exists)
            if minutes == 10 {
                // Observe a tick before quitting so even a fast relaunch must
                // display less time than the initial reading.
                let clock = app.staticTexts["resting.countdown"]
                let tick = expectation(for: NSPredicate(format: "label != %@", clock.label),
                                       evaluatedWith: clock)
                wait(for: [tick], timeout: 5)
                let beforeQuit = assertCountdown(minutes, since: began, in: app)
                XCTAssertLessThan(beforeQuit, initial)
                app.terminate()
                app.launch()
                let restored = assertCountdown(minutes, since: began, in: app)
                XCTAssertLessThanOrEqual(restored, beforeQuit)
                attachScreen("Q3-重开十分钟静休", in: app)
            }
            tap("resting.finish", in: app)
            if minutes == 10 {
                XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
            }
            tap("result.done", in: app)
            assertHomeTime(5, in: app)
        }
    }

    @MainActor
    func testFeelingPriorityAndExclusionInEitherOrder() {
        let app = launchClean()
        tap("home.feeling.eyes", in: app)
        assertPlan("看向远处", in: app)
        attachScreen("Q4-默认五分钟看远", in: app)
        tap("home.moreFeelings", in: app)
        tap("home.feeling.quiet", in: app)
        assertPlan("原位静休", in: app)
        tap("home.moreFeelings", in: app)
        XCTAssertTrue(app.buttons["home.feeling.quiet"].isSelected)
        tap("home.feeling.quiet", in: app)
        assertPlan("看向远处", in: app)
        tap("home.clearFeelings", in: app)
        assertPlan("原位静休", in: app)

        for choices in [["eyes", "stiff"], ["stiff", "eyes"]] {
            tap("home.minutes.3", in: app)
            for choice in choices { tap("home.feeling.\(choice)", in: app) }
            assertPlan("看向远处", in: app)
            tap("home.excludeView", in: app)
            assertPlan("原地舒展", in: app)
            if choices.first == "stiff" {
                tap("home.minutes.5", in: app)
                assertPlan("原位静休", in: app)
            }
            let selected = app.staticTexts["home.plan"].label
            tap("home.start", in: app)
            XCTAssertTrue(app.staticTexts[selected].waitForExistence(timeout: 5))
            tap("resting.finish", in: app)
            tap("result.resume", in: app)
        }
    }

    @MainActor
    func testFeedbackReranksRemainingPlansAfterExclusion() {
        let app = launchClean()
        tap("home.settings", in: app)
        let toggle = app.switches["settings.personalization"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        // A Form may expose the entire row as a switch with the thumb at its trailing edge.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["settings.clearHistory"].waitForExistence(timeout: 5))
        tap("settings.done", in: app)

        for target in ["原位静休", "看向远处"] {
            selectLibraryBreak(in: app)
            // Visit up to three feasible plans, without assuming their cycle order.
            for _ in 0..<2 {
                if app.staticTexts["home.plan"].label == target { break }
                tap("home.swap", in: app)
            }
            assertPlan(target, in: app)
            tap("home.start", in: app)
            XCTAssertTrue(app.staticTexts[target].waitForExistence(timeout: 5))
            tap("resting.finish", in: app)
            tap("result.feedback.better", in: app)
            tap("result.resume", in: app)
        }
        selectLibraryBreak(in: app)
        assertPlan("看向远处", in: app)
        let reason = app.staticTexts["home.reason"]
        XCTAssertTrue(reason.label.contains("恢复了些"))
        tap("home.excludeView", in: app)
        assertPlan("原位静休", in: app)
        XCTAssertTrue(reason.label.contains("恢复了些"))
        attachScreen("Q5-排除看远后引用静休好评", in: app)
        tap("home.settings", in: app)
        tap("settings.clearHistory", in: app)
        tap("清空历史", in: app)
        tap("settings.done", in: app)
        assertPlan("原地舒展", in: app)
        XCTAssertTrue(reason.exists)
        XCTAssertFalse(reason.label.contains("恢复了些"))
    }

    @MainActor
    func testShortNoteStartsFromHomeAndDeletionPersists() {
        let app = launchClean()
        let shortNote = "第 42 页图 3"
        writeNote(shortNote, in: app)
        tap("home.local", in: app)
        XCTAssertTrue(app.textViews["home.note"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["consent.send"].exists)
        assertHomeTime(5, in: app)
        let began = Date()
        tap("home.start", in: app)
        assertCountdown(5, since: began, in: app)
        tap("resting.finish", in: app)
        deleteAndReopenResult(shortNote, in: app)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testLargeTextConsentCancellationAndManualCard() throws {
        let app = launchClean(largeText: true)
        assertHomeTime(5, in: app)
        XCTAssertTrue(app.staticTexts["home.greeting.ax5"].exists, "需要使用最大辅助字号")
        XCTAssertTrue(app.buttons["home.start"].isEnabled)
        XCTAssertTrue(app.buttons["home.timer"].isEnabled)
        attachScreen("Q8-大字号首页", in: app)
        writeNote(note, in: app)
        tap("home.deepseek", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[note].exists)
        attachScreen("Q8-大字号授权页", in: app)
        tap("consent.cancel", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textViews["home.note"].value as? String, note)
        tap("home.suggest", in: app)
        let nextAction = "核对第二列"
        let progress = "已看第一列"
        tap("card.edit", in: app)
        try typeCardText(nextAction, into: "nextAction", in: app)
        try typeCardText(progress, into: "progress", in: app)
        attachScreen("Q8-大字号编辑两栏", in: app)
        saveCard(in: app, expecting: [nextAction, progress, note])
        let began = Date()
        tap("confirm.start", in: app)
        assertCountdown(5, since: began, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[nextAction].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[progress].exists)
        attachScreen("Q8-大字号返回卡", in: app)
        tap("note.original", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        tap("result.resume", in: app)
        assertHomeTime(5, in: app)
    }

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
        let timing = try XCTUnwrap(initial.value as? String).split(separator: ",")
        let terminal = try XCTUnwrap(timing.first.flatMap { Int($0) })
        XCTAssertGreaterThanOrEqual(terminal, 2800)
        XCTAssertLessThanOrEqual(terminal, 2900)
        attachScreen("C-2800 acceptedCard terminalMs=\(terminal)", in: app)
        tap("card.edit", in: app)
        let edited = try typeCardText("再看批注", into: "nextAction",
                                      existing: "接着看教材第 42 页图 3 下面那段", in: app)
        let progress = "已圈出第一行"
        try typeCardText(progress, into: "progress", in: app)
        let expected = [edited, progress, original]
        saveCard(in: app, expecting: expected)

        func correct(_ text: String) {
            let field = app.textFields["confirm.correction"]
            tapElement(field, in: app)
            field.typeText(text + "\n")
            sendToFixture(in: app)
        }
        func checkCard() {
            for text in expected {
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

        let extended = Date()
        tap("result.extend", in: app)
        assertCountdown(1, since: extended, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))

        tap("result.resume", in: app)
        XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[note].exists)
        tap("home.toggleNote", in: app)
        let editor = app.textViews["home.note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertFalse((editor.value as? String ?? "").contains(note))
    }

    @MainActor
    func testManualReturnCardShowsNextActionAndPreservesOriginalNote() throws {
        let app = launchClean()
        prepareSampleG(in: app)
        let nextAction = "核对第二列"
        tap("card.edit", in: app)
        try typeCardText(nextAction, into: "nextAction", in: app)
        saveCard(in: app, expecting: [nextAction, note])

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
        for minutes in [5, 1, 3] {
            assertHomeTime(5, in: app)
            if minutes != 5 { tap("home.minutes.\(minutes)", in: app) }
            let began = Date()
            tap("home.timer", in: app)
            assertCountdown(minutes, since: began, in: app)
            XCTAssertTrue(app.staticTexts["只计时"].exists)
            XCTAssertFalse(app.buttons["confirm.start"].exists)
            tap("resting.finish", in: app)
            XCTAssertTrue(app.staticTexts["现在想接着学吗？"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["note.delete"].exists)
            tap("result.done", in: app)
            XCTAssertTrue(app.buttons["home.minutes.1"].waitForExistence(timeout: 5))
        }
    }

    @MainActor
    func testDeletedNoteDoesNotReturnWhenReopeningResult() {
        let app = launchClean()
        startSampleG(in: app)
        tap("resting.finish", in: app)
        deleteAndReopenResult(note, in: app)
    }
}

@MainActor
private extension RecessUITests {
    func deleteAndReopenResult(_ original: String, in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
        tap("note.delete", in: app)
        let confirm = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "删除留言", "note.delete")
        ).firstMatch
        if confirm.waitForExistence(timeout: 2) {
            confirm.tap()
        }
        XCTAssertTrue(app.staticTexts[original].waitForNonExistence(timeout: 5))

        // Keep the session open so that restoration exercises deletion, not normal cleanup.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[original].exists)
        XCTAssertFalse(app.buttons["note.delete"].exists)
    }

    @discardableResult
    func typeCardText(_ text: String, into name: String, existing: String = "",
                      in app: XCUIApplication) throws -> String {
        let id = "card.\(name)"
        let field = app.textViews[id]
        // The sheet uses a Form. Scrolling the underlying confirmation page
        // cannot expose a field obscured by the keyboard.
        if name == "progress" && (!field.exists || !field.isHittable) {
            let form = app.collectionViews.firstMatch
            if form.exists { form.swipeUp() }
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5), "找不到 \(id)")
        XCTAssertTrue(field.isHittable, "\(id) 无法点击")
        if !existing.isEmpty { XCTAssertEqual(field.value as? String, existing) }

        // A hittable frame does not imply keyboard focus. Aim at the first
        // line of a blank editor or the trailing space of a prefilled card.
        let focus = app.buttons["card.cancel.\(name)"]
        let point = existing.isEmpty ? CGVector(dx: 0.2, dy: 0.25) : CGVector(dx: 0.9, dy: 0.65)
        field.coordinate(withNormalizedOffset: point).tap()
        guard focus.waitForExistence(timeout: 3) else {
            attachScreen("\(id)-未获焦", in: app)
            XCTFail("\(id) 点击后未获得焦点，未输入文字")
            return ""
        }
        field.typeText(text)
        let value = try XCTUnwrap(field.value as? String)
        // The insertion point can vary with font metrics on a prefilled card.
        if existing.isEmpty {
            XCTAssertEqual(value, text)
        } else {
            XCTAssertTrue(value.contains(text))
            XCTAssertEqual(value.replacingOccurrences(of: text, with: ""), existing)
        }
        let done = app.buttons["card.done"]
        if done.exists && done.isHittable {
            done.tap()
            XCTAssertTrue(focus.waitForNonExistence(timeout: 3))
        }
        return value
    }

    func saveCard(in app: XCUIApplication, expecting values: [String]) {
        tap("card.save", in: app)
        XCTAssertTrue(app.buttons["card.save"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.textViews["card.nextAction"].exists)
        for value in values {
            XCTAssertTrue(app.staticTexts[value].waitForExistence(timeout: 5))
        }
    }

    func launchClean(largeText: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let reset = "-recess-ui-testing-reset"
        app.launchArguments += ["-recess-ui-testing", reset]
        if largeText {
            app.launchArguments += [
                "-recess-ui-testing-ax5", "-UIPreferredContentSizeCategoryName",
                UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
            ]
        }
        app.launch()
        // A second launch within this test must read the original persisted session.
        app.launchArguments.removeAll { $0 == reset }
        return app
    }

    func assertHomeTime(_ minutes: Int, in app: XCUIApplication) {
        let time = app.staticTexts["home.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 5))
        XCTAssertEqual(time.label, String(format: "%02d:00", minutes))
    }

    func chooseMinutes(_ minutes: Int, cancel: Bool = false, in app: XCUIApplication) {
        tap("home.moreMinutes", in: app)
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        wheel.adjust(toPickerWheelValue: "\(minutes) 分钟")
        tap(cancel ? "duration.cancel" : "duration.apply", in: app)
        XCTAssertTrue(wheel.waitForNonExistence(timeout: 5))
    }

    func assertPlan(_ expected: String, in app: XCUIApplication) {
        let plan = app.staticTexts["home.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertEqual(plan.label, expected)
    }

    func selectLibraryBreak(in app: XCUIApplication) {
        tap("home.minutes.3", in: app)
        selectScene("图书馆", in: app)
        tap("home.feeling.stiff", in: app)
    }

    // Read the live VoiceOver countdown. XCTest may take several seconds to find
    // the first frame, especially across a real terminate/launch cycle.
    @discardableResult
    func assertCountdown(_ minutes: Int, since tapTime: Date, in app: XCUIApplication) -> Int {
        let clock = app.staticTexts["resting.countdown"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let parts = clock.label.split { !$0.isNumber }.compactMap { Int($0) }
        guard parts.count == 2 else {
            XCTFail("无法读取倒计时 \(clock.label)")
            return 0
        }
        let remaining = parts[0] * 60 + parts[1]
        let elapsed = Int(Date().timeIntervalSince(tapTime).rounded(.up))
        XCTAssertGreaterThanOrEqual(remaining, minutes * 60 - elapsed - 1)
        XCTAssertLessThanOrEqual(remaining, minutes * 60)
        return remaining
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
        selectScene(scene, in: app)
        writeNote(note, in: app)
    }

    func selectScene(_ scene: String, in app: XCUIApplication) {
        tap("home.conditions", in: app)
        tap("home.scene", in: app)
        tap(scene, in: app)
        tap("home.conditions", in: app)
    }

    func writeNote(_ note: String, in app: XCUIApplication) {
        tap("home.toggleNote", in: app)
        let editor = app.textViews["home.note"]
        tapElement(editor, in: app)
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
    #endif

    func attachScreen(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func tap(_ identifier: String, in app: XCUIApplication,
             file: StaticString = #filePath, line: UInt = #line) {
        tapElement(app.buttons[identifier].firstMatch, in: app, file: file, line: line)
    }

    func tapElement(_ element: XCUIElement, in app: XCUIApplication,
                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "找不到控件 \(element)",
                      file: file, line: line)
        let scroll = app.scrollViews.firstMatch
        if !element.isHittable && scroll.exists {
            for _ in 0..<8 {
                if element.frame.midY < scroll.frame.midY {
                    scroll.swipeDown()
                } else {
                    scroll.swipeUp()
                }
                if element.isHittable { break }
            }
        }
        XCTAssertTrue(element.isHittable, "控件无法点击 \(element.identifier)", file: file, line: line)
        element.tap()
    }
}
