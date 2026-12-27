import CoreGraphics
import XCTest

final class RecessUITests: XCTestCase {
    private let note = "别开声音。回来核对表格第二列。"
    private let minuteShortcuts = [5, 10, 15]
    private let studyNote = "盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。"

    @MainActor
    func testOneTapDefaultRestAndDoubleTap() {
        let app = launchClean()
        for doubleTap in [false, true] {
            assertHomeTime(5, in: app)
            let start = app.buttons["home.start"]
            assertFirstScreen(["home.start", "home.timer", "home.feeling.tired", "home.feeling.eyes",
                               "home.feeling.stiff", "home.feeling.sleepy", "home.moreFeelings"], in: app)
            assertNoteEntries(in: app)
            XCTAssertFalse(app.textViews["home.note"].exists)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            if !doubleTap { attachScreen("Q1-默认首页", in: app) }
            let began = Date()
            if doubleTap { start.doubleTap() } else { start.tap() }
            assertCountdown(5, since: began, in: app)
            assertRest("安静休息", in: app)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertFalse(app.buttons["confirm.start"].exists)
            XCTAssertFalse(app.buttons["consent.send"].exists)
            if !doubleTap { attachScreen("Q1-安静休息", in: app) }
            tap("resting.finish", in: app)
            tap("result.resume", in: app)
        }
        assertHomeTime(5, in: app)
    }

    @MainActor
    func testCustomDurationsCancelAndRestoreWithLocalNote() {
        let app = launchClean()
        chooseCustomMinutes(2, cancel: true, in: app)
        assertHomeTime(5, in: app)
        let input = openCustomMinutes(in: app)
        let apply = app.buttons["duration.apply"]
        let error = app.staticTexts["duration.error"]
        XCTAssertTrue(apply.exists)
        XCTAssertFalse(apply.isEnabled)
        XCTAssertFalse(error.exists)
        attachScreen("V02-自定义时长-输入前", in: app)

        // Type without tapping the field to verify focus on presentation.
        // Deletion via typeText also works with a hardware keyboard.
        let delete = XCUIKeyboardKey.delete.rawValue
        input.typeText("0")
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        XCTAssertFalse(apply.isEnabled)
        input.typeText(delete)
        XCTAssertTrue(error.waitForNonExistence(timeout: 3))
        XCTAssertFalse(apply.isEnabled)
        input.typeText("31")
        XCTAssertEqual(input.value as? String, "31")
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        XCTAssertFalse(apply.isEnabled)
        attachScreen("V02-自定义时长-超出范围", in: app)

        input.typeText(delete)
        XCTAssertEqual(input.value as? String, "3")
        XCTAssertTrue(error.waitForNonExistence(timeout: 3))
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        assertHomeTime(3, in: app)
        chooseCustomMinutes(2, cancel: true, in: app)
        assertHomeTime(3, in: app)
        // Entering a preset reselects its shortcut.
        chooseCustomMinutes(10, in: app)
        assertHomeTime(10, in: app)
        for minutes in [2, 10, 15, 30] {
            chooseMinutes(minutes, in: app)
            assertHomeTime(minutes, in: app)
            XCTAssertFalse(app.buttons["home.swap"].exists)
            if minutes == 10 || minutes == 15 {
                assertNoteEntries(in: app)
                attachScreen("V02-快捷\(minutes)分钟", in: app)
            }
            if minutes == 10 {
                writeNote(note, in: app)
                tap("home.local", in: app)
                XCTAssertFalse(app.buttons["consent.send"].exists)
            }
            let began = Date()
            tap("home.start", in: app)
            let initial = assertCountdown(minutes, since: began, in: app)
            assertRest("安静休息", in: app)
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
                attachScreen("Q3-重开十分钟休息", in: app)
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
        assertPlan("远眺放松", in: app)
        assertNoteEntries(in: app)
        attachScreen("Q4-默认五分钟远眺", in: app)
        tap("home.moreFeelings", in: app)
        tap("home.feeling.quiet", in: app)
        assertPlan("安静休息", in: app)
        tap("home.moreFeelings", in: app)
        XCTAssertTrue(app.buttons["home.feeling.quiet"].isSelected)
        tap("home.feeling.quiet", in: app)
        assertPlan("远眺放松", in: app)
        tap("home.clearFeelings", in: app)
        assertPlan("安静休息", in: app)

        for choices in [["eyes", "stiff"], ["stiff", "eyes"]] {
            chooseMinutes(3, in: app)
            for choice in choices { tap("home.feeling.\(choice)", in: app) }
            assertPlan("活动肩膀，放松眼睛", in: app)
            XCTAssertEqual(app.staticTexts["home.steps"].label, "1 分钟舒展 → 2 分钟远眺")
            tap("home.excludeView", in: app)
            assertPlan("简单拉伸", in: app)
            XCTAssertFalse(app.staticTexts["home.steps"].exists)
            if choices.first == "stiff" {
                tap("home.minutes.5", in: app)
                assertPlan("坐久了，休息一下", in: app)
            }
            tap("home.start", in: app)
            assertRest("简单拉伸", stage: choices.first == "stiff" ? "第 1 段，共 2 段" : nil, in: app)
            tap("resting.finish", in: app)
            tap("result.resume", in: app)
        }
    }

    @MainActor
    func testSevenMinuteWalkRequiresOptInAndReservesTimeBackAtTheSeat() {
        let app = launchClean()
        chooseMinutes(7, in: app)
        tap("home.conditions", in: app)
        XCTAssertTrue(app.staticTexts["home.activityLimits"].label.contains("3 或 5 分钟"))
        tap("home.movement", in: app)
        tap("可以离座", in: app)
        assertPlan("安静休息", in: app)
        func requestWalk() {
            tap("home.movement", in: app)
            tap("可以离座，想走走", in: app)
            tap("home.conditions", in: app)
            assertPlan("走一会儿，再坐下休息", in: app)
        }
        requestWalk()
        tap("home.excludeStretch", in: app)
        assertPlan("安静休息", in: app)
        tap("home.conditions", in: app)
        requestWalk()
        XCTAssertEqual(app.staticTexts["home.steps"].label, "5 分钟走动 → 2 分钟休息")
        let began = Date()
        tap("home.start", in: app)
        assertRest("起身走走", stage: "第 1 段，共 2 段", in: app)
        XCTAssertTrue(app.staticTexts["resting.instruction"].label.contains("2 分钟时回到座位"))
        let first = assertCountdown(7, since: began, in: app)
        attachScreen("V04-七分钟走动与返回时间", in: app)
        tap("resting.skip", in: app)
        assertRest("安静休息", stage: "第 2 段，共 2 段", in: app)
        XCTAssertLessThanOrEqual(assertCountdown(7, since: began, in: app), first)
        XCTAssertFalse(app.buttons["resting.skip"].exists)
        tap("resting.finish", in: app)
        tap("result.done", in: app)
    }

    @MainActor
    func testCombinedFeelingsRespectExclusionsAndQuietInEitherOrder() {
        let app = launchClean()
        for order in [["eyes", "stiff"], ["stiff", "eyes"]] {
            assertHomeTime(5, in: app)
            for feeling in order { tap("home.feeling.\(feeling)", in: app) }
            assertPlan("活动肩膀，放松眼睛", in: app)
            let steps = app.staticTexts["home.steps"]
            XCTAssertEqual(steps.label, "1 分钟舒展 → 2 分钟远眺 → 2 分钟休息")
            assertNoteEntries(in: app)
            if order.first == "eyes" { attachScreen("V04-三段建议与两个入口", in: app) }
            let reason = app.staticTexts["home.reason"]
            XCTAssertTrue(reason.exists)
            let beforeExclusion = reason.label
            tap("home.excludeView", in: app)
            assertPlan("坐久了，休息一下", in: app)
            XCTAssertEqual(steps.label, "1 分钟舒展 → 4 分钟休息")
            XCTAssertTrue(reason.exists)
            XCTAssertNotEqual(reason.label, beforeExclusion)
            XCTAssertFalse(app.buttons["home.excludeView"].exists)
            tap("home.moreFeelings", in: app)
            tap("home.feeling.quiet", in: app)
            assertPlan("安静休息", in: app)
            XCTAssertFalse(steps.exists)
            XCTAssertFalse(app.buttons["home.swap"].exists)
            XCTAssertTrue(app.buttons["home.timer"].isEnabled)
            tap("home.start", in: app)
            assertRest("安静休息", in: app)
            tap("resting.finish", in: app)
            tap("result.resume", in: app)
        }
    }

    @MainActor
    func testCombinedRestSkipAndRelaunchKeepTheSameDeadline() {
        let app = launchClean()
        tap("home.feeling.stiff", in: app)
        tap("home.feeling.eyes", in: app)
        assertPlan("活动肩膀，放松眼睛", in: app)
        let began = Date()
        tap("home.start", in: app)
        assertRest("简单拉伸", stage: "第 1 段，共 3 段", in: app)
        // Wait on the user-visible clock, not a fixed sleep. Allow XCTest
        // polling to miss a tick around the 20 s mark of V05.
        let clock = app.staticTexts["resting.countdown"]
        let target = (37...40).map { "剩余 4 分 \($0) 秒" }
        let tick = expectation(for: NSPredicate(format: "label IN %@", target as NSArray), evaluatedWith: clock)
        wait(for: [tick], timeout: 26)
        let beforeSkip = assertCountdown(5, since: began, in: app)
        XCTAssertLessThanOrEqual(beforeSkip, 280)
        app.buttons["resting.skip"].doubleTap()
        assertRest("远眺放松", stage: "第 2 段，共 3 段", in: app)
        XCTAssertLessThanOrEqual(assertCountdown(5, since: began, in: app), beforeSkip)
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        assertRest("远眺放松", stage: "第 2 段，共 3 段", in: app)
        let restored = assertCountdown(5, since: began, in: app)
        XCTAssertLessThan(restored, beforeSkip)
        attachScreen("V05-跳过舒展重开后继续远眺", in: app)
        tap("resting.skip", in: app)
        assertRest("安静休息", stage: "第 3 段，共 3 段", in: app)
        attachScreen("V05-第3段安静休息", in: app)
        XCTAssertFalse(app.buttons["resting.skip"].exists)
        XCTAssertLessThanOrEqual(assertCountdown(5, since: began, in: app), restored)
        tap("resting.finish", in: app)
        let extended = Date()
        tap("result.extend", in: app)
        assertCountdown(1, since: extended, in: app)
        assertRest("再休息 1 分钟", in: app)
        XCTAssertFalse(app.buttons["resting.skip"].exists)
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

        // A single feeling can produce a combination. Its feedback belongs
        // to the whole routine and must not create a history entry for ease.
        selectScene("图书馆", in: app)
        tap("home.feeling.stiff", in: app)
        assertPlan("坐久了，休息一下", in: app)
        tap("home.start", in: app)
        assertRest("简单拉伸", stage: "第 1 段，共 2 段", in: app)
        tap("resting.finish", in: app)
        tap("result.feedback.better", in: app)
        tap("result.resume", in: app)
        tap("home.settings", in: app)
        let clear = app.buttons["settings.clearHistory"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        XCTAssertTrue(clear.isEnabled)
        let counts = app.staticTexts["settings.historyBreakdown"]
        XCTAssertTrue(counts.waitForExistence(timeout: 5))
        XCTAssertEqual(counts.label, "单项 0 条，组合 1 条")
        tap("settings.done", in: app)
        selectScene("图书馆", in: app)
        tap("home.feeling.stiff", in: app)
        assertPlan("坐久了，休息一下", in: app)
        // A positive rating after an early finish must never drive reuse.
        XCTAssertFalse(app.staticTexts["home.reason"].label.contains("好一些了"))
        tap("home.feeling.stiff", in: app)

        for target in ["安静休息", "远眺放松"] {
            selectLibraryBreak(in: app)
            // Visit up to three feasible plans, without assuming their cycle order.
            for _ in 0..<2 {
                if app.staticTexts["home.plan"].label == target { break }
                tap("home.swap", in: app)
            }
            assertPlan(target, in: app)
            tap("home.start", in: app)
            assertRest(target, in: app)
            tap("resting.finish", in: app)
            tap("result.feedback.better", in: app)
            tap("result.resume", in: app)
        }
        selectLibraryBreak(in: app)
        assertPlan("远眺放松", in: app)
        let reason = app.staticTexts["home.reason"]
        XCTAssertTrue(reason.label.contains("好一些了"))
        tap("home.excludeView", in: app)
        assertPlan("安静休息", in: app)
        XCTAssertTrue(reason.label.contains("好一些了"))
        attachScreen("Q5-排除远眺后引用安静休息好评", in: app)
        tap("home.settings", in: app)
        XCTAssertTrue(counts.waitForExistence(timeout: 5))
        XCTAssertEqual(counts.label, "单项 2 条，组合 1 条")
        tap("settings.clearHistory", in: app)
        tap("清空历史", in: app)
        XCTAssertEqual(counts.label, "单项 0 条，组合 0 条")
        XCTAssertFalse(clear.isEnabled)
        tap("settings.done", in: app)
        assertPlan("简单拉伸", in: app)
        XCTAssertTrue(reason.exists)
        XCTAssertFalse(reason.label.contains("好一些了"))
    }

    @MainActor
    func testShortNoteStartsFromHomeAndDeletionPersists() {
        let app = launchClean()
        let shortNote = "第 42 页图 3"
        tap("home.feeling.eyes", in: app)
        assertPlan("远眺放松", in: app)
        writeNote(shortNote, personal: true, in: app)
        tap("home.local", in: app)
        XCTAssertTrue(app.textViews["home.note"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["consent.send"].exists)
        assertHomeTime(5, in: app)
        assertPlan("远眺放松", in: app)
        let began = Date()
        tap("home.start", in: app)
        assertCountdown(5, since: began, in: app)
        assertRest("远眺放松", in: app)
        tap("resting.finish", in: app)
        deleteAndReopenResult(shortNote, in: app)
    }

    @MainActor
    func testSwitchingNotePurposeKeepsTextAndRechecksTheRecommendation() {
        let app = launchClean()
        let bookmark = "第 42 页图 3"
        tap("home.feeling.eyes", in: app)
        writeNote(bookmark, personal: true, in: app)
        assertPlan("远眺放松", in: app)
        for expected in ["安静休息", "远眺放松"] {
            tap("home.switchPurpose", in: app)
            assertPlan(expected, in: app)
            XCTAssertEqual(app.textViews["home.note"].value as? String, bookmark)
            XCTAssertFalse(app.buttons["consent.send"].exists)
        }
        tap("home.local", in: app)
        tap("home.timer", in: app)
        assertRest("只计时", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[bookmark].waitForExistence(timeout: 5))
    }

    #if DEBUG
    // Exercise the same review and correction screens with the offline parser.
    // These tests never authorize a provider or consume relay fixtures.
    @MainActor
    func testLocalPreviewBuildsThreeStepsAndQuietCorrectionKeepsStudyCard() {
        let app = launchClean()
        selectPreview("本机规则模拟", in: app)
        chooseMinutes(5, in: app)
        selectScene("图书馆", in: app)
        writeNote(studyNote, checkEditor: "V06-长留言", continuation: "回来继续调试登录接口。", in: app)
        tap("home.preview", in: app)
        assertSteps(["1 分钟，轻轻活动肩膀和手腕", "2 分钟，看看窗外或远处", "2 分钟，舒服地坐一会儿"], in: app)
        XCTAssertTrue(app.staticTexts["给自己五分钟，休息一下"].exists)
        XCTAssertTrue(app.staticTexts["5 分钟 · 不离座 · 静音"].exists)
        let rationale = NSPredicate(format: "label CONTAINS %@", "电脑没人照看")
        XCTAssertTrue(app.staticTexts.matching(rationale).firstMatch.exists)
        XCTAssertTrue(app.buttons["confirm.excludeView"].exists)
        XCTAssertFalse(app.buttons["consent.send"].exists)
        let action = app.staticTexts["继续调试登录接口"]
        let progress = app.staticTexts["登录页面写好了"]
        XCTAssertTrue(action.exists)
        XCTAssertTrue(progress.exists)
        attachScreen("V06-本机模拟组合与学习记录", in: app)
        submitCorrection("我不想动了，只想安静坐着", in: app)
        XCTAssertTrue(app.staticTexts["安静休息"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm.excludeView"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["confirm.step.1"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["5 分钟 · 不离座 · 静音"].exists)
        XCTAssertTrue(action.exists)
        XCTAssertTrue(progress.exists)
        tap("confirm.start", in: app)
        assertRest("安静休息", in: app)
        XCTAssertFalse(action.exists)
        XCTAssertFalse(progress.exists)
        tap("resting.finish", in: app)
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertTrue(progress.exists)
        XCTAssertLessThan(action.frame.minY, progress.frame.minY)
        attachScreen("V06-改口后保留下一步和进度", in: app)
        assertOriginal(studyNote, in: app)
    }

    @MainActor
    func testTenMinutePreviewReschedulesLocallyAndAcceptsTwoMinuteCorrection() {
        let app = launchClean()
        selectPreview("本机规则模拟", in: app)
        enterNote(studyNote, minutes: 10, scene: "图书馆", in: app)
        tap("home.preview", in: app)
        assertSteps(["2 分钟，轻轻活动肩膀和手腕", "3 分钟，看看窗外或远处", "5 分钟，舒服地坐一会儿"], in: app)
        XCTAssertTrue(app.staticTexts["给自己 10 分钟，休息一下"].exists)
        XCTAssertTrue(app.staticTexts["10 分钟 · 不离座 · 静音"].exists)
        XCTAssertTrue(app.staticTexts["继续调试登录接口"].exists)
        XCTAssertFalse(app.buttons["consent.send"].exists)
        attachScreen("V06-本机模拟十分钟组合", in: app)
        tap("confirm.excludeView", in: app)
        assertSteps(["2 分钟，轻轻活动肩膀和手腕", "8 分钟，舒服地坐一会儿"], in: app)
        XCTAssertFalse(app.buttons["confirm.excludeView"].exists)
        submitCorrection("只剩两分钟，不能离座，只想安静坐着。", in: app)
        XCTAssertTrue(app.staticTexts["2 分钟 · 不离座 · 静音"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["安静休息"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["confirm.step.0"].firstMatch.exists)
        XCTAssertFalse(app.buttons["consent.send"].exists)
        XCTAssertTrue(app.staticTexts["继续调试登录接口"].exists)
        XCTAssertTrue(app.staticTexts["登录页面写好了"].exists)
        attachScreen("V06-十分钟改口两分钟休息", in: app)
        let began = Date()
        tap("confirm.start", in: app)
        assertRest("安静休息", in: app)
        assertCountdown(2, since: began, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts["继续调试登录接口"].waitForExistence(timeout: 5))
        assertOriginal(studyNote, in: app)
    }

    @MainActor
    func testDirectRestWhileLocalPreviewWaitsKeepsOriginal() {
        let app = launchClean()
        selectPreview("模拟等待超时", in: app)
        enterSampleG(in: app)
        let began = tapWhilePreviewWaits("confirm.start", in: app)
        assertRest("安静休息", in: app)
        assertRestContinuesPastSlowPreview(1, since: began, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["核对表格第二列"].exists)
    }

    @MainActor
    func testSlowPreviewHonorsNoteEditConditionChangeAndDeletion() throws {
        let app = launchClean()
        selectPreview("模拟等待超时", in: app)
        writeNote(note, in: app)

        tapWhilePreviewWaits("note.edit", in: app)
        let editor = app.textViews["note.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, note)
        let addition = "再看批注。"
        editor.tap()
        editor.typeText(addition)
        let edited = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(edited.contains(addition))
        XCTAssertEqual(edited.replacingOccurrences(of: addition, with: ""), note)
        tap("note.save", in: app)
        XCTAssertTrue(app.staticTexts[edited].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm.skip"].exists)
        XCTAssertFalse(app.staticTexts["等待超时，已为你安排安静休息。"].exists)
        attachScreen("V07-等待中编辑后保留新留言", in: app)

        // Each interruption starts with a fresh local simulation.
        tap("confirm.change", in: app)
        tap("home.toggleNote", in: app)
        tapWhilePreviewWaits("confirm.change", in: app)
        chooseMinutes(3, in: app)
        assertHomeTime(3, in: app)
        tap("home.toggleNote", in: app)
        XCTAssertTrue(app.textViews["home.note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["home.note"].value as? String, edited)
        XCTAssertFalse(app.buttons["consent.send"].exists)

        tapWhilePreviewWaits("note.delete", in: app)
        confirmNoteDeletion(in: app)
        XCTAssertTrue(app.staticTexts["3 分钟 · 不离座 · 静音"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm.skip"].exists)
        XCTAssertFalse(app.buttons["note.delete"].exists)
        XCTAssertFalse(app.staticTexts[edited].exists)
        attachScreen("V07-等待中删除后保留三分钟", in: app)
        let began = Date()
        tap("confirm.start", in: app)
        assertRest("安静休息", in: app)
        assertRestContinuesPastSlowPreview(3, since: began, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts["准备好继续学习了吗？"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["note.delete"].exists)
        XCTAssertFalse(app.staticTexts[note].exists)
        XCTAssertFalse(app.staticTexts[edited].exists)
    }
    #endif

    #if targetEnvironment(simulator)
    @MainActor
    func testVoiceEntryNeverRequiresPermissionToTypeOrCancel() {
        let app = launchClean()
        writeNote(note, in: app)
        let entry = app.buttons["home.voice"]
        // Some simulators have no local Mandarin recognizer. Never ask a
        // test runner to grant microphone access or start an actual capture.
        if entry.exists {
            tapElement(entry, in: app)
            XCTAssertTrue(app.buttons["voice.start"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["voice.add"].exists)
            tap("voice.cancel", in: app)
            XCTAssertTrue(app.buttons["voice.start"].waitForNonExistence(timeout: 5))
        }
        XCTAssertEqual(app.textViews["home.note"].value as? String, note)
        XCTAssertFalse(app.buttons["consent.send"].exists)
        tap("home.local", in: app)
        tap("home.start", in: app)
        assertRest("安静休息", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeepSeekConsentShowsCustomAndPresetDurationsAndCancelsWithoutSending() {
        let app = launchClean()
        for minutes in [2, 7, 10, 15, 30] {
            chooseMinutes(minutes, in: app)
            assertHomeTime(minutes, in: app)
            if minutes == 2 {
                assertNoteEntries(in: app)
                writeNote(note, in: app)
            } else {
                tap("home.toggleNote", in: app)
            }
            tap("home.deepseek", in: app)
            let send = app.buttons["consent.send"]
            XCTAssertTrue(send.waitForExistence(timeout: 5))
            // This test process has no access to personal Keychain entries.
            XCTAssertTrue(app.staticTexts["consent.needsKey"].waitForExistence(timeout: 5))
            XCTAssertFalse(send.isEnabled)
            XCTAssertTrue(app.buttons["consent.local"].isEnabled)
            let duration = app.descendants(matching: .any)["consent.duration"].firstMatch
            XCTAssertEqual(duration.label, "时长，\(minutes) 分钟")
            XCTAssertTrue(app.staticTexts[note].exists)
            if minutes == 30 { attachScreen("V02-三十分钟授权前核对", in: app) }
            tap("consent.cancel", in: app)
            XCTAssertTrue(send.waitForNonExistence(timeout: 5))
            XCTAssertEqual(app.textViews["home.note"].value as? String, note)
            tap("home.local", in: app)
            assertHomeTime(minutes, in: app)
            XCTAssertFalse(app.buttons["confirm.start"].exists)
        }
    }

    @MainActor
    func testConsentCancellationAndTwoFieldManualCard() throws {
        let app = launchClean()
        assertHomeTime(5, in: app)
        assertFirstScreen(["home.start", "home.timer"], in: app)
        attachScreen("V10-首页", in: app)
        writeNote(note, checkEditor: "V10-留言", in: app)
        tap("home.deepseek", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[note].exists)
        XCTAssertEqual(app.buttons["consent.send"].label, "仅发送这一次")
        XCTAssertEqual(app.buttons["consent.local"].label, "不发送，使用本机方案")
        attachScreen("V10-授权页", in: app)
        tap("consent.cancel", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textViews["home.note"].value as? String, note)
        tap("home.suggest", in: app)
        let nextAction = "核对第二列"
        let progress = "已看第一列"
        tap("card.edit", in: app)
        try typeCardText(nextAction, into: "nextAction", in: app)
        try typeCardText(progress, into: "progress", in: app)
        attachScreen("V10-编辑两栏", in: app)
        saveCard(in: app, expecting: [nextAction, progress], original: note)
        let began = Date()
        tap("confirm.start", in: app)
        assertCountdown(5, since: began, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[nextAction].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[progress].exists)
        XCTAssertEqual(app.staticTexts["result.title"].label, "休息已结束")
        XCTAssertTrue(app.staticTexts["result.leaveNotice"].label.contains("本次留言和学习记录"))
        let actions = ["result.resume", "result.extend", "result.done"]
        assertFirstScreen(actions, in: app)
        attachScreen("V10-学习记录", in: app)
        tap("note.original", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        assertFirstScreen(actions, in: app)
        attachScreen("V10-展开留言与结束操作", in: app)
        tap("result.resume", in: app)
        assertHomeTime(5, in: app)
    }

    @MainActor
    func testMissingKeyStillAllowsASeatedLocalBreakWithoutSending() {
        let app = launchClean()
        let original = "我坐太久了，想休息一下。"
        enterNote(original, minutes: 10, scene: "图书馆", in: app)
        tap("home.deepseek", in: app)
        XCTAssertTrue(app.staticTexts["consent.needsKey"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["consent.send"].isEnabled)
        tap("consent.local", in: app)
        XCTAssertTrue(app.staticTexts["本机方案"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["10 分钟 · 不离座 · 静音"].exists)
        #if DEBUG
        assertSteps(["2 分钟，轻轻活动肩膀和手腕", "8 分钟，舒服地坐一会儿"], in: app)
        #endif
        attachScreen("R15-未配置密钥的本机方案", in: app)
        tap("confirm.start", in: app)
        assertRest("简单拉伸", stage: "第 1 段，共 2 段", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDecliningDeepSeekPreservesOriginalAndAllowsOfflineStart() {
        let app = launchClean()
        enterSampleG(in: app)
        tap("home.deepseek", in: app)
        XCTAssertTrue(app.buttons["consent.send"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        tap("consent.local", in: app)
        XCTAssertTrue(app.staticTexts["已保留你的留言"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["consent.send"].waitForNonExistence(timeout: 5))
        tap("confirm.start", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    }
    #endif

    #if DEBUG && RECESS_FIXTURE && targetEnvironment(simulator)
    // Requires node server/fixture.mjs --delays. A normal build must never send.
    @MainActor
    func testFixtureRejectedQuietCorrectionKeepsVerifiedCard() throws {
        let app = launchClean()
        enterNote(studyNote, minutes: 5, scene: "图书馆", in: app)
        tap("home.deepseek", in: app)
        sendToFixture(in: app)
        XCTAssertTrue(app.staticTexts["fixture.acceptedCard"].waitForExistence(timeout: 5))
        assertSteps(["1 分钟，轻轻活动肩膀和手腕", "2 分钟，看看窗外或远处", "2 分钟，舒服地坐一会儿"], in: app)
        func checkCard() {
            XCTAssertTrue(app.staticTexts["继续调试登录接口"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["登录页面写好了"].exists)
        }
        checkCard()
        // Never edit the card. The mock omits the explicit sound veto.
        submitCorrection("我不想动了，只想安静坐着", in: app)
        sendToFixture(in: app)
        let visible = try checkFallback(in: app, minutes: 5, name: "V06-改口拒绝",
                                        event: "rejected.soundMismatch")
        checkCard()
        tap("confirm.start", in: app)
        assertRest("安静休息", in: app)
        app.terminate()
        app.launch()
        assertRest("安静休息", in: app)
        tap("resting.finish", in: app)
        checkCard()
        assertOriginal(studyNote, in: app)
        attachScreen("V06-重开结束后保留自动卡和留言", in: app)
        XCTAssertLessThanOrEqual(visible, 3000)
    }

    @MainActor
    func testFixtureInvalidFirstPlanRetainsOnlyOriginal() throws {
        let app = launchClean()
        let original = "眼睛酸，肩膀有点僵。想走走，可电脑没人看。刚写好报告，回来检查图表。"
        enterNote(original, minutes: 15, scene: "自习室", in: app)
        tap("home.deepseek", in: app)
        sendToFixture(in: app)
        let visible = try checkFallback(in: app, minutes: 15, name: "S15-首发拒绝", event: "relayFailure",
                                        expectedTitle: "给自己 15 分钟，休息一下")
        assertSteps(["2 分钟，轻轻活动肩膀和手腕", "3 分钟，看看窗外或远处", "10 分钟，舒服地坐一会儿"], in: app)
        XCTAssertTrue(app.staticTexts["暂时无法生成建议。可以直接休息，也可以手动记录学习进度。"].exists)
        XCTAssertTrue(app.staticTexts[original].exists)
        XCTAssertFalse(app.staticTexts["检查图表"].exists)
        tap("confirm.start", in: app)
        assertRest("简单拉伸", stage: "第 1 段，共 3 段", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["刚写好报告"].exists || app.staticTexts["检查图表"].exists)
        attachScreen("S15-首发拒绝后保留留言", in: app)
        XCTAssertLessThanOrEqual(visible, 3000)
    }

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
        assertRest("安静休息", in: app)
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
        XCTAssertEqual(initial.label, "起身走走")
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
        let expected = [edited, progress]
        saveCard(in: app, expecting: expected, original: original)

        func correct(_ text: String) {
            submitCorrection(text, in: app)
            sendToFixture(in: app)
        }
        func checkCard() {
            for text in expected {
                XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5))
            }
            assertOriginal(original, in: app)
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
        assertRest("安静休息", in: app)
        attachScreen("C-休息中", in: app)
        tap("resting.finish", in: app)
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
        XCTAssertFalse(app.staticTexts[note].exists)
        XCTAssertFalse(app.buttons["resting.skip"].exists)
        app.terminate()
        app.launch()
        assertCountdown(1, since: extended, in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))

        tap("result.resume", in: app)
        assertHomeTime(5, in: app)
        app.terminate()
        app.launch()
        assertHomeTime(5, in: app)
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
        saveCard(in: app, expecting: [nextAction], original: note)

        tap("confirm.start", in: app)
        tap("resting.finish", in: app)
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[nextAction].waitForExistence(timeout: 5))
        tap("note.original", in: app)
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
    }

    #if DEBUG
    @MainActor
    func testResultEditorRetainsDraftAfterWriteFailureAndRetries() throws {
        let app = launchClean(failResultEdit: true)
        startSampleG(in: app)
        tap("resting.finish", in: app)
        tap("card.edit", in: app)
        let next = "核对第二列"
        try typeCardText(next, into: "nextAction", in: app)
        tap("card.save", in: app)
        XCTAssertTrue(app.staticTexts["note.saveError"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["card.nextAction"].value as? String, next)
        saveCard(in: app, expecting: [next], original: note)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[next].waitForExistence(timeout: 5))
        assertOriginal(note, in: app)
    }
    #endif

    @MainActor
    func testTimerOnlySkipsConfirmationAndLeavesNoTask() {
        let app = launchClean()
        for minutes in [5, 1, 3] {
            assertHomeTime(5, in: app)
            if minutes != 5 {
                chooseMinutes(minutes, in: app)
                assertHomeTime(minutes, in: app)
            }
            let began = Date()
            let timer = app.buttons["home.timer"]
            if minutes == 5 { timer.doubleTap() } else { timer.tap() }
            assertCountdown(minutes, since: began, in: app)
            assertRest("只计时", in: app)
            XCTAssertFalse(app.staticTexts["resting.instruction"].exists)
            XCTAssertFalse(app.buttons["confirm.start"].exists)
            XCTAssertFalse(app.buttons["consent.send"].exists)
            XCTAssertFalse(app.buttons["resting.skip"].exists)
            tap("resting.finish", in: app)
            XCTAssertTrue(app.staticTexts["准备好继续学习了吗？"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["note.delete"].exists)
            XCTAssertFalse(app.staticTexts["result.leaveNotice"].exists)
            XCTAssertEqual(app.buttons["result.resume"].label, "继续学习")
            XCTAssertEqual(app.buttons["result.done"].label, "今天就到这里")
            tap("result.done", in: app)
        }
        assertHomeTime(5, in: app)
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
        confirmNoteDeletion(in: app)
        XCTAssertTrue(app.staticTexts[original].waitForNonExistence(timeout: 5))

        // Keep the session open so that restoration exercises deletion, not normal cleanup.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["result.resume"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[original].exists)
        XCTAssertFalse(app.buttons["note.delete"].exists)
    }

    func confirmNoteDeletion(in app: XCUIApplication) {
        let confirm = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "删除留言", "note.delete")
        ).firstMatch
        XCTAssertTrue(confirm.exists || confirm.waitForExistence(timeout: 2))
        confirm.tap()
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
        XCTAssertEqual(field.label, name == "nextAction" ? "休息后先做什么？" : "刚才做到哪了？")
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

    func submitCorrection(_ text: String, in app: XCUIApplication) {
        let field = app.textFields["confirm.correction"]
        if !field.exists { tap("confirm.adjust", in: app) }
        tapElement(field, in: app)
        field.typeText(text + "\n")
    }

    func assertOriginal(_ original: String, in app: XCUIApplication) {
        if !app.staticTexts[original].exists {
            tap("note.original", in: app)
        }
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
    }

    func saveCard(in app: XCUIApplication, expecting values: [String], original: String) {
        tap("card.save", in: app)
        XCTAssertTrue(app.buttons["card.save"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.textViews["card.nextAction"].exists)
        for value in values {
            XCTAssertTrue(app.staticTexts[value].waitForExistence(timeout: 5))
        }
        assertOriginal(original, in: app)
    }

    func launchClean(failResultEdit: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let reset = "-recess-ui-testing-reset"
        let failure = "-recess-fail-result-edit"
        app.launchArguments += ["-recess-ui-testing", reset]
        if failResultEdit { app.launchArguments.append(failure) }
        app.launch()
        // A second launch within this test must read the original persisted session.
        app.launchArguments.removeAll { $0 == reset || $0 == failure }
        return app
    }

    func assertHomeTime(_ minutes: Int, in app: XCUIApplication) {
        let custom = app.buttons["home.moreMinutes"]
        XCTAssertTrue(custom.exists || custom.waitForExistence(timeout: 5))
        let shortcut = minuteShortcuts.contains(minutes)
        XCTAssertEqual(custom.isSelected, !shortcut)
        XCTAssertEqual(custom.label, shortcut ? "自定义" : "\(minutes) 分钟")
        let start = app.buttons["home.start"].label
        XCTAssertTrue(start.contains("开始休息"))
        XCTAssertEqual(start.split { !$0.isNumber }.last.map(String.init), String(minutes))
        for value in minuteShortcuts {
            let button = app.buttons["home.minutes.\(value)"]
            XCTAssertEqual(button.label, "\(value) 分钟")
            XCTAssertEqual(button.isSelected, value == minutes)
        }
    }

    // No taps or scroll helpers here. A partially clipped button may still
    // have a hittable point at the bottom of a scroll view.
    func assertFirstScreen(_ ids: [String], in app: XCUIApplication,
                           file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.frame
        for id in ids {
            let button = app.buttons[id]
            XCTAssertTrue(button.isEnabled && button.isHittable, "首屏无法直接使用 \(id)", file: file, line: line)
            XCTAssertTrue(screen.contains(button.frame), "首屏未完整显示 \(id)", file: file, line: line)
        }
    }

    func assertNoteEntries(in app: XCUIApplication,
                           file: StaticString = #filePath, line: UInt = #line) {
        assertFirstScreen(["home.toggleNote", "home.personal"], in: app, file: file, line: line)
        #if targetEnvironment(simulator)
        let assistant = app.buttons["home.toggleNote"].label
        XCTAssertTrue(assistant.contains("让 AI 帮我选"), file: file, line: line)
        XCTAssertTrue(assistant.contains("安排休息"), file: file, line: line)
        #endif
        let personal = app.buttons["home.personal"].label
        XCTAssertTrue(personal.contains("给自己留句话") && personal.contains("只存在本机"), file: file, line: line)
    }

    func assertRest(_ title: String, stage: String? = nil, in app: XCUIApplication) {
        let current = app.staticTexts["resting.title"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.label, title)
        let position = app.staticTexts["resting.stage"]
        if let stage {
            XCTAssertTrue(position.exists)
            XCTAssertEqual(position.label, stage)
        } else {
            XCTAssertFalse(position.exists)
        }
    }

    func chooseMinutes(_ minutes: Int, in app: XCUIApplication) {
        if minuteShortcuts.contains(minutes) {
            tap("home.minutes.\(minutes)", in: app)
        } else {
            chooseCustomMinutes(minutes, in: app)
        }
    }

    func openCustomMinutes(in app: XCUIApplication) -> XCUIElement {
        tap("home.moreMinutes", in: app)
        let input = app.textFields["duration.input"]
        XCTAssertTrue(input.exists || input.waitForExistence(timeout: 5))
        XCTAssertTrue(input.isHittable)
        return input
    }

    func chooseCustomMinutes(_ minutes: Int, cancel: Bool = false, in app: XCUIApplication) {
        let input = openCustomMinutes(in: app)
        input.tap()
        input.typeText(String(minutes))
        XCTAssertEqual(input.value as? String, String(minutes))
        let button = app.buttons[cancel ? "duration.cancel" : "duration.apply"]
        XCTAssertTrue(button.isEnabled)
        button.tap()
        XCTAssertTrue(!input.exists || input.waitForNonExistence(timeout: 5))
    }

    func assertPlan(_ expected: String, in app: XCUIApplication) {
        let plan = app.staticTexts["home.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertEqual(plan.label, expected)
    }

    func selectLibraryBreak(in app: XCUIApplication) {
        chooseMinutes(3, in: app)
        selectScene("图书馆", in: app)
        tap("home.feeling.stiff", in: app)
    }

    #if DEBUG
    func assertSteps(_ labels: [String], in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) {
        for (index, expected) in labels.enumerated() {
            let step = app.descendants(matching: .any)["confirm.step.\(index)"].firstMatch
            XCTAssertTrue(step.exists || step.waitForExistence(timeout: 5), file: file, line: line)
            XCTAssertEqual(step.label, expected, file: file, line: line)
        }
        let next = app.descendants(matching: .any)["confirm.step.\(labels.count)"].firstMatch
        XCTAssertFalse(next.exists, file: file, line: line)
    }

    func selectPreview(_ mode: String, in app: XCUIApplication) {
        tap("home.settings", in: app)
        let picker = app.descendants(matching: .any)["settings.preview"].firstMatch
        tapElement(picker, in: app)
        tap(mode, in: app)
        tap("settings.done", in: app)
    }

    @discardableResult
    func tapWhilePreviewWaits(_ id: String, in app: XCUIApplication) -> Date {
        tap("home.preview", in: app)
        // Repeated waitForExistence calls can cost a second each. Check
        // the waiting-only control immediately before tapping the action.
        let skip = app.buttons["confirm.skip"]
        XCTAssertTrue(skip.exists || skip.waitForExistence(timeout: 2))
        if id == "confirm.start" { attachScreen("V07-本机模拟等待中", in: app) }
        let action = app.buttons[id]
        XCTAssertTrue(action.isHittable)
        XCTAssertTrue(skip.exists, "点击 \(id) 前已不在等待状态")
        let began = Date()
        action.tap()
        return began
    }

    func assertRestContinuesPastSlowPreview(_ minutes: Int, since began: Date, in app: XCUIApplication) {
        let initial = assertCountdown(minutes, since: began, in: app)
        let clock = app.staticTexts["resting.countdown"]
        // Wait past both the 3 s fallback and the 5 s simulated response.
        let afterWait = (40...54).map { "剩余 \(minutes - 1) 分 \($0) 秒" }
        let tick = expectation(for: NSPredicate(format: "label IN %@", afterWait as NSArray), evaluatedWith: clock)
        wait(for: [tick], timeout: 10)
        XCTAssertLessThan(assertCountdown(minutes, since: began, in: app), initial)
        XCTAssertFalse(app.buttons["confirm.start"].exists)
    }
    #endif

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
        XCTAssertTrue(app.staticTexts["已保留你的留言"].waitForExistence(timeout: 6))
    }

    func enterSampleG(in app: XCUIApplication) {
        enterNote(note, minutes: 1, scene: "图书馆", in: app)
    }

    func enterNote(_ note: String, minutes: Int, scene: String, in app: XCUIApplication) {
        chooseMinutes(minutes, in: app)
        selectScene(scene, in: app)
        writeNote(note, in: app)
    }

    func selectScene(_ scene: String, in app: XCUIApplication) {
        tap("home.conditions", in: app)
        tap("home.scene", in: app)
        tap(scene, in: app)
        tap("home.conditions", in: app)
    }

    func writeNote(_ note: String, personal: Bool = false, checkEditor: String? = nil,
                   continuation: String? = nil, in app: XCUIApplication) {
        let entry = app.buttons[personal ? "home.personal" : "home.toggleNote"]
        tapElement(entry, in: app)
        let editor = app.textViews["home.note"]
        tapElement(editor, in: app)
        let done = app.buttons["home.done"]
        if let continuation, let checkEditor {
            // Reserve the actual sample's final sentence. Do not refocus,
            // scroll, or dismiss the keyboard between the two screenshots.
            guard !continuation.isEmpty, note.hasSuffix(continuation) else {
                return XCTFail("续写内容必须是原样本的结尾")
            }
            let initial = String(note.dropLast(continuation.count))
            editor.typeText(initial)
            XCTAssertEqual(editor.value as? String, initial)
            assertHomeEditorVisible(checkEditor + "-续写前", editor: editor, done: done, in: app)
            editor.typeText(continuation)
        } else {
            editor.typeText(note)
        }
        XCTAssertEqual(editor.value as? String, note)
        if let checkEditor {
            assertHomeEditorVisible(checkEditor, editor: editor, done: done, in: app)
        }
        // Hardware-keyboard simulators can omit the accessory toolbar.
        if done.waitForExistence(timeout: 2) && done.isHittable {
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            XCTAssertEqual(editor.value as? String, note)
        }
    }

    func assertHomeEditorVisible(_ name: String, editor: XCUIElement, done: XCUIElement,
                                 in app: XCUIApplication) {
        // The keyboard's candidate strip is itself a scroll view. Only the
        // home page can supply the upper bound of the editor's viewport.
        let home = app.scrollViews["home.scroll"]
        let screen = app.frame
        let keyboard = app.keyboards.firstMatch
        let keyboardFrame = keyboard.exists ? keyboard.frame.intersection(screen) : .null
        let software = !keyboardFrame.isEmpty && keyboard.keys.firstMatch.exists
        let hasDone = done.exists || done.waitForExistence(timeout: 2)
        let toolbar = app.toolbars.containing(.button, identifier: "home.done").firstMatch
        let doneFrame = toolbar.exists ? toolbar.frame : (hasDone ? done.frame : .null)
        attachScreen(name + (software ? "-软件键盘" : "-未显示软件键盘"), in: app)
        guard home.exists else { return XCTFail("找不到首页滚动区 home.scroll") }
        let viewport = home.frame.intersection(screen)
        let frame = editor.frame
        print("[UITest.keyboard] \(name) home=\(viewport) editor=\(frame) done=\(doneFrame) keyboard=\(keyboardFrame)")
        #if RECESS_REQUIRE_SOFTWARE_KEYBOARD
        XCTAssertTrue(software, "专项验收需要软件键盘，请断开模拟器的硬件键盘")
        XCTAssertTrue(hasDone && done.isHittable, "软件键盘上方的完成按钮不可用")
        #endif
        var bottom = viewport.maxY
        if !keyboardFrame.isEmpty { bottom = min(bottom, keyboardFrame.minY) }
        if !doneFrame.isEmpty { bottom = min(bottom, doneFrame.minY) }
        XCTAssertTrue(editor.isHittable)
        XCTAssertGreaterThanOrEqual(frame.minY, viewport.minY, "留言顶部超出首页可视范围")
        XCTAssertLessThanOrEqual(frame.maxY, bottom, "留言末行被遮挡")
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

    func checkFallback(in app: XCUIApplication, minutes: Int, name: String,
                       event: String = "clientDeadline", expectedTitle: String = "安静休息") throws -> Int {
        let title = app.staticTexts["fixture.\(event).visible"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        XCTAssertEqual(title.label, expectedTitle)
        XCTAssertTrue(app.staticTexts["\(minutes) 分钟 · 不离座 · 静音"].exists)
        XCTAssertTrue(app.buttons["confirm.start"].isEnabled)
        let values = try XCTUnwrap(title.value as? String).split(separator: ",")
        XCTAssertEqual(values.count, 2)
        let terminal = try XCTUnwrap(Int(values[0]))
        let visible = try XCTUnwrap(Int(values[1]))
        if event == "clientDeadline" { XCTAssertGreaterThanOrEqual(terminal, 2900) }
        XCTAssertGreaterThanOrEqual(terminal, 0)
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
        if !element.isHittable {
            let id = element.identifier
            let scroll = id.hasPrefix("home.") ? app.scrollViews["home.scroll"] :
                app.scrollViews.containing(element.elementType, identifier: id.isEmpty ? element.label : id).firstMatch
            guard scroll.exists, scroll.frame.height > 0 else {
                XCTFail("找不到控件 \(id) 所在的滚动区域", file: file, line: line)
                return
            }
            let frame = scroll.frame
            // Drag near the edge so the nested note editor doesn't intercept the swipe.
            let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.25))
            let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.75))
            for _ in 0..<8 {
                let above = element.frame.midY < frame.midY
                let from = above ? upper : lower
                let to = above ? lower : upper
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
                if element.isHittable { break }
            }
        }
        XCTAssertTrue(element.isHittable, "控件无法点击 \(element.identifier)", file: file, line: line)
        element.tap()
    }
}
