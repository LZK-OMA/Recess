import Foundation
import XCTest
@testable import Recess

final class RestViewModelTests: XCTestCase {
    private var now = Date(timeIntervalSince1970: 1_700_000_000)
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("rest.json")) }
    private let sampleG = RestDraft(minutes: 1, scene: .library, note: "别开声音。回来核对表格第二列。")
    private let library = RestDraft(minutes: 3, scene: .library, need: .tired)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    // 每次都从同一份磁盘记录重建，模拟应用进程退出后再次启动。
    private func launch(file: StaticString = #filePath, line: UInt = #line) -> RestViewModel {
        let model = RestViewModel(store: store, now: { self.now })
        XCTAssertNil(model.errorMessage, file: file, line: line)
        return model
    }

    func testFreshHomeStartsDisplayedPlanOrTimerOnceWithoutAssistance() throws {
        for timerOnly in [false, true] {
            let model = RestViewModel(store: store, now: { self.now },
                                      assistant: UnexpectedAssistant(), cloud: UnexpectedAssistant())
            XCTAssertEqual(model.draft.minutes, 5)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertFalse(model.draft.canLeave)
            XCTAssertFalse(model.draft.wantsGuide)
            model.start(timerOnly: timerOnly)
            let initial = try XCTUnwrap(model.session)
            XCTAssertEqual(model.page, .resting)
            XCTAssertEqual(initial.plan, timerOnly ? .timer : .quiet)
            XCTAssertEqual(initial.remaining(at: now), 300)
            XCTAssertNil(model.consent)
            XCTAssertFalse(model.preparing)
            now.addTimeInterval(5)
            model.start(timerOnly: !timerOnly)
            XCTAssertEqual(try store.read().session, initial)
            model.finishEarly()
            model.leave()
            XCTAssertEqual(model.draft.minutes, 5)
        }
    }

    func testHomeStartsTheVisiblePlanAndKeepsShortcutOnReturn() {
        for minutes in [1, 3] {
            let model = launch()
            model.draft = RestDraft(minutes: minutes, need: .stiff)
            model.suggest()
            model.changeConditions()
            XCTAssertEqual(model.draft.minutes, minutes)
            XCTAssertEqual(model.plan, .ease)
            model.start()
            XCTAssertEqual(model.session?.plan, .ease)
            XCTAssertEqual(model.session?.remaining(at: now), minutes * 60)
            model.finishEarly()
            model.leave()
            model.draft.minutes = minutes
            model.start(timerOnly: true)
            XCTAssertEqual(model.session?.plan, .timer)
            XCTAssertEqual(model.session?.remaining(at: now), minutes * 60)
            model.finishEarly()
            model.leave()
        }
    }

    func testInstantRecommendationsAreOrderIndependentAndNeverGrantPermissions() {
        for order: [RestFeeling] in [[.eyes, .stiff], [.stiff, .eyes]] {
            let model = launch()
            model.toggleFeeling(.eyes)
            XCTAssertEqual(model.plan, .view)
            model.toggleFeeling(.eyes)
            XCTAssertEqual(model.plan, .quiet)
            model.chooseMinutes(3)
            order.forEach(model.toggleFeeling)
            XCTAssertEqual(model.routine.steps.map(\.plan), [.ease, .view])
            XCTAssertNil(model.conditions.contextNeed)
            XCTAssertFalse(model.draft.wantsGuide || model.draft.canLeave)
            model.suggest()
            XCTAssertEqual(model.routine.steps.map(\.seconds), [60, 120])
            model.excludeDistantView()
            XCTAssertEqual(model.plan, .ease)
            model.changeConditions()
            XCTAssertEqual(model.plan, .ease)
            model.chooseMinutes(5)
            XCTAssertEqual(model.routine, .shoulders)
            XCTAssertTrue(model.canSwap)
            model.clearFeelings()
            XCTAssertTrue(model.draft.feelings.isEmpty)
            model.start()
            XCTAssertEqual(model.session?.plan, .quiet)
            model.finishEarly()
            model.leave()
        }
    }

    func testLongShortcutsPreserveNoteAndFeelingsWithoutReusingAPlanOrConsent() throws {
        let model = RestViewModel(store: store, now: { self.now },
                                  assistant: UnexpectedAssistant(), cloud: UnexpectedAssistant())
        model.toggleFeeling(.eyes)
        model.toggleFeeling(.stiff)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        model.editNote("回来核对第二列")
        model.requestDeepSeek()
        let oldConsent = try XCTUnwrap(model.consent)
        for minutes in [10, 15] {
            model.chooseMinutes(minutes)
            XCTAssertNil(model.consent)
            model.sendOnce(oldConsent.id)
            XCTAssertFalse(model.preparing)
            XCTAssertEqual(model.page, .home)
            XCTAssertEqual(model.draft.note, "回来核对第二列")
            XCTAssertEqual(model.routine, .single(.quiet, minutes: minutes))
            XCTAssertFalse(model.canSwap)
        }
        model.setPersonalNote(true)
        model.chooseMinutes(3)
        XCTAssertEqual(model.routine.steps.map(\.plan), [.ease, .view])
        model.chooseMinutes(5)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertEqual(model.draft.note, "回来核对第二列")
        XCTAssertFalse(model.draft.usesDefaultDuration)
    }

    func testQuietWinsConflictsAndOfflineTextCannotEnableMovementOrAudio() {
        let model = launch()
        model.draft = RestDraft(minutes: 3, canLeave: true, wantsWalk: true, wantsGuide: true)
        model.toggleFeeling(.stiff)
        XCTAssertEqual(model.plan, .guide)
        model.toggleFeeling(.quiet)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertEqual(model.conditions.offers, [.quiet])
        model.toggleFeeling(.quiet)
        model.editNote("第 42 页图 3")
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
        model.start()
        XCTAssertEqual(model.session?.plan, .quiet)
    }

    func testHistoryReranksAfterExclusionAndIgnoresMultiSelection() {
        let model = launch()
        model.setPersonalization(true)
        func prepare() {
            model.chooseMinutes(3)
            model.draft.scene = .library
            model.toggleFeeling(.stiff)
        }
        for target in [RestPlan.quiet, .view] {
            prepare()
            for _ in 0..<2 where model.plan != target { model.swap() }
            XCTAssertEqual(model.plan, target)
            model.start()
            model.finishEarly()
            model.rate(.better)
            model.leave()
        }
        prepare()
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        model.toggleFeeling(.eyes)
        XCTAssertFalse(model.matchesHistory)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
        XCTAssertEqual(model.historyCount, 2)
        prepare()
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertTrue(model.matchesHistory)
        model.clearHistory()
        XCTAssertEqual(model.plan, .ease)
        XCTAssertFalse(model.matchesHistory)
        model.start()
        XCTAssertEqual(model.session?.plan, .ease)
    }

    func testCustomMinuteBreaksRetainNoteCardAndExtensionAcrossLaunches() {
        let card = ReturnCard(progress: "第 42 页", nextAction: "看图 3")
        for minutes in [2, 10, 15, 30] {
            for timer in [false, true] {
                let model = RestViewModel(store: store, now: { self.now },
                                          assistant: UnexpectedAssistant(), cloud: UnexpectedAssistant())
                model.chooseMinutes(minutes)
                model.editNote("  第 42 页图 3  ")
                model.requestDeepSeek()
                XCTAssertEqual(model.consent?.request.draft.minutes, minutes)
                model.dismissConsent()
                model.suggest(simulate: false)
                XCTAssertFalse(model.preparing)
                model.editCard(card)
                model.changeConditions()
                XCTAssertEqual(model.draft.minutes, minutes)
                model.start(timerOnly: timer)
                now.addTimeInterval(7)
                let restored = launch()
                XCTAssertEqual(restored.session?.plan, timer ? .timer : .quiet)
                XCTAssertEqual(restored.session?.remaining(at: now), minutes * 60 - 7)
                restored.finishEarly()
                restored.extend()
                let extended = launch()
                XCTAssertEqual(extended.session?.minutes, minutes)
                XCTAssertEqual(extended.session?.remaining(at: now), 60)
                XCTAssertEqual(extended.session?.currentPlan, .quiet)
                XCTAssertEqual(extended.returnCard, card)
                XCTAssertEqual(extended.session?.note, "  第 42 页图 3  ")
                extended.finishEarly()
                extended.leave()
            }
        }
    }

    func testSampleGStartsOnceAndRestoresOnBothSidesOfDeadline() throws {
        var model = launch()
        model.draft = sampleG
        model.suggest()
        XCTAssertEqual(model.page, .confirm)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertNil(model.reminderDate)
        XCTAssertNil(try store.read().session)

        now.addTimeInterval(12)
        model.start()
        let deadline = now.addingTimeInterval(60)
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, deadline)
        XCTAssertEqual(model.draft, RestDraft())
        now.addTimeInterval(5)
        model.start()
        model.start(timerOnly: true)

        model = launch()
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, deadline)
        XCTAssertEqual(model.session?.plan, .quiet)
        XCTAssertEqual(model.session?.note, sampleG.note)

        now = deadline
        model.refresh()
        XCTAssertEqual(model.page, .result)
        XCTAssertNil(model.reminderDate)
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        XCTAssertNil(model.reminderDate)
    }

    func testExtensionRestoresNewDeadlineAndLeavingClearsOriginalNote() throws {
        var model = launch()
        model.draft = sampleG
        model.suggest()
        model.start()
        now.addTimeInterval(90)
        model = launch()
        XCTAssertEqual(model.page, .result)
        model.extend()
        let extendedDeadline = now.addingTimeInterval(60)
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, extendedDeadline)
        model = launch()
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, extendedDeadline)
        XCTAssertEqual(model.session?.note, sampleG.note)

        now = extendedDeadline
        model.refresh()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        model.leave()
        XCTAssertEqual(model.page, .home)
        XCTAssertNil(model.session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
        model = launch()
        XCTAssertEqual(model.page, .home)
        XCTAssertEqual(model.draft.minutes, 5)
        XCTAssertFalse(model.draft.hasNote)
        XCTAssertNil(try store.read().session)
    }

    func testClockRollbackCannotRestartAnEarlyFinishOrBlockANewExtension() throws {
        var model = launch()
        model.draft = sampleG
        model.start()
        for _ in 0..<2 {
            now.addTimeInterval(8)
            model.finishEarly()
            XCTAssertEqual(model.page, .result)
            now.addTimeInterval(-60)
            model.refresh()
            XCTAssertEqual(model.page, .result)
            XCTAssertNil(model.reminderDate)
            model = launch()
            XCTAssertEqual(model.page, .result)
            XCTAssertEqual(model.session?.remaining(at: now), 0)
            XCTAssertNil(model.reminderDate)

            model.extend()
            model = launch()
            XCTAssertEqual(model.page, .resting)
            XCTAssertEqual(model.reminderDate, now.addingTimeInterval(60))
            XCTAssertEqual(model.session?.remaining(at: now), 60)
            XCTAssertEqual(model.session?.note, sampleG.note)
        }
        now.addTimeInterval(60)
        model.refresh()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.latestEndedEarly, false)
    }

    func testEarlyFinishExpiresOnColdLaunchExactlyOneDayAfterTap() throws {
        var model = launch()
        model.setPersonalization(true)
        model.draft = sampleG
        model.start(timerOnly: true)
        now.addTimeInterval(8)
        model.finishEarly()
        XCTAssertEqual(model.page, .result)
        XCTAssertNil(model.reminderDate)
        XCTAssertEqual(try store.read().session?.endAt, now)

        now.addTimeInterval(86_399)
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        now.addTimeInterval(1)
        model = launch()
        XCTAssertEqual(model.page, .home)
        XCTAssertNil(model.session)
        XCTAssertTrue(model.personalized)
        XCTAssertNil(try store.read().session)
    }

    func testColdLaunchKeepsTheTimerAndCardIfFeedbackOrHistoryIsDamaged() throws {
        let model = launch()
        model.setPersonalization(true)
        model.draft = sampleG
        model.suggest()
        let card = ReturnCard(nextAction: "核对表格第二列")
        model.editCard(card)
        model.start()
        let data = try Data(contentsOf: store.file)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for field in ["feedback", "history"] {
            var archive = original
            if field == "feedback" {
                var rest = try XCTUnwrap(archive["session"] as? [String: Any])
                rest[field] = "unknown"
                archive["session"] = rest
            } else {
                archive[field] = []
            }
            try JSONSerialization.data(withJSONObject: archive).write(to: store.file)
            let recovered = launch()
            XCTAssertEqual(recovered.page, .resting)
            XCTAssertEqual(recovered.reminderDate, now.addingTimeInterval(60))
            XCTAssertEqual(recovered.session?.note, sampleG.note)
            XCTAssertEqual(recovered.returnCard, card)
            XCTAssertNil(recovered.session?.feedback)
            XCTAssertTrue(FileManager.default.fileExists(atPath: store.file.path))
            recovered.finishEarly()
            XCTAssertEqual(launch().returnCard, card)
        }
    }

    func testFailedResultEditsPreserveTheOriginalAndAllowRetry() throws {
        let model = launch()
        model.draft = sampleG
        model.suggest()
        let original = ReturnCard(nextAction: "核对表格第二列")
        model.editCard(original)
        model.start()
        model.finishEarly()
        let before = try store.read()
        let revised = ReturnCard(nextAction: "核对表格第三列")
        let manager = FileManager.default
        let backup = directory.appendingPathComponent("original.json")
        // A directory at the snapshot path reliably fails an atomic file write.
        try manager.moveItem(at: store.file, to: backup)
        try manager.createDirectory(at: store.file, withIntermediateDirectories: false)
        XCTAssertFalse(model.editCard(revised))
        XCTAssertNotNil(model.errorMessage)
        model.errorMessage = nil
        XCTAssertFalse(model.editNote("新的留言"))
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.session, before.session)
        XCTAssertEqual(model.page, .result)
        try manager.removeItem(at: store.file)
        try manager.moveItem(at: backup, to: store.file)
        XCTAssertEqual(try store.read(), before)
        model.errorMessage = nil
        XCTAssertTrue(model.editCard(revised))
        XCTAssertEqual(launch().returnCard, revised)
        XCTAssertTrue(model.editNote("新的留言"))
        XCTAssertEqual(launch().session?.note, "新的留言")
        XCTAssertNil(launch().returnCard)
    }

    func testEditsAndDeletionSurviveRestartWithoutClosingSession() {
        var model = launch()
        model.draft = library
        model.suggest()
        model.swap()
        XCTAssertEqual(model.plan, .view)
        model.editNote(sampleG.note)
        XCTAssertEqual(model.plan, .quiet)
        model.start()
        XCTAssertEqual(model.session?.note, sampleG.note)
        model.finishEarly()
        let revision = "回来核对第三列。"
        model.editNote(revision)
        model = launch()
        XCTAssertEqual(model.session?.note, revision)
        model.editNote("")
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, "")
        model.extend()
        XCTAssertEqual(launch().session?.note, "")
    }

    private func rateDistantView(in model: RestViewModel) {
        model.draft = library
        model.suggest()
        model.swap()
        XCTAssertEqual(model.plan, .view)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
    }

    func testHistoryRequiresOptInAndClearKeepsTheOptIn() {
        var model = launch()
        rateDistantView(in: model)
        model = launch()
        XCTAssertFalse(model.personalized)
        XCTAssertEqual(model.historyCount, 0)

        model.setPersonalization(true)
        rateDistantView(in: model)
        XCTAssertEqual(launch().historyCount, 1)
        model.clearHistory()
        model = launch()
        XCTAssertTrue(model.personalized)
        XCTAssertEqual(model.historyCount, 0)
        rateDistantView(in: model)
        model.setPersonalization(false)
        model = launch()
        XCTAssertFalse(model.personalized)
        model.setPersonalization(true)
        XCTAssertEqual(model.historyCount, 0)
    }

    func testDistantViewExclusionOverridesHistoryOnlyForThisBreak() {
        var model = launch()
        model.setPersonalization(true)
        rateDistantView(in: model)
        model = launch()
        model.draft = library
        model.suggest()
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertFalse(model.canSwap)
        model.changeConditions()
        model.suggest()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)

        model.start()
        model.finishEarly()
        model.leave()
        XCTAssertEqual(model.historyCount, 1)
        model.draft = library
        model.suggest()
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
    }
}

private struct UnexpectedAssistant: RestAssistant {
    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        XCTFail("本机路径不应调用整理服务")
        throw URLError(.notConnectedToInternet)
    }
}
