import Foundation
import XCTest
@testable import Recess

final class RoutineTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("test.json")) }
    private var now = Date(timeIntervalSince1970: 1_700_000_000)
    private let sample = "盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。"
    private let card = ReturnCard(progress: "登录页面写好了", nextAction: "继续调试登录接口")

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    private func launch() -> RestViewModel {
        RestViewModel(store: store, now: { self.now }, cloud: PreviewAssistant())
    }

    @MainActor
    private func settle(_ model: RestViewModel) async throws {
        let end = ContinuousClock.now.advanced(by: .seconds(2))
        while model.preparing && ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(model.preparing)
    }

    func testShorteningBreakDoesNotAskToSendUnsupportedActivities() throws {
        let model = launch()
        model.draft = RestDraft(minutes: 5, canLeave: true, wantsWalk: true, wantsGuide: true)
        model.chooseMinutes(1)
        XCTAssertFalse(model.draft.wantsWalk)
        XCTAssertFalse(model.draft.wantsGuide)
        model.editNote("脑子累了")
        model.requestDeepSeek()
        let checked = try XCTUnwrap(model.consent?.request.draft)
        XCTAssertFalse(checked.wantsWalk || checked.wantsGuide)
        model.dismissConsent()
        model.chooseMinutes(5)
        XCTAssertFalse(model.draft.wantsWalk || model.draft.wantsGuide)
    }

    func testComputerReasonUsesAnActualBreakConstraint() {
        func evidence(_ text: String) -> Bool? {
            PreviewAssistant().interpret(AssistanceRequest(draft: RestDraft(note: text)))
                .routineSignals.watchingComputer
        }
        XCTAssertEqual(evidence(sample), true)
        XCTAssertNotEqual(evidence("不是电脑没人看。"), true)
        XCTAssertNotEqual(evidence("回来核对电脑没人看的时间。"), true)
        XCTAssertNotEqual(evidence("电脑没人看。现在电脑有人看着了。"), true)
    }

    func testPersonalNoteIsNeverSentAndPreservesDisplayedPlanAndDuration() throws {
        let model = launch()
        model.toggleFeeling(.eyes)
        model.setPersonalNote(true)
        model.editNote("第 42 页图 3，回来再看三分钟。")
        XCTAssertEqual(model.plan, .view)
        model.requestDeepSeek()
        XCTAssertNil(model.consent)
        XCTAssertThrowsError(try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: model.draft)))
        model.previewMode = .local
        model.suggest()
        XCTAssertFalse(model.preparing)
        XCTAssertEqual(model.plan, .view)
        XCTAssertEqual(model.conditions.minutes, 5)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)
        model.editNote("第 42 页图 3")
        XCTAssertEqual(model.plan, .quiet)
        model.setPersonalNote(false)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
        model.setPersonalNote(true)
        XCTAssertEqual(model.plan, .view)
        model.start()
        XCTAssertEqual(model.session?.plan, .view)
        XCTAssertEqual(model.session?.note, "第 42 页图 3")
        model.finishEarly()
        model.leave()
        XCTAssertFalse(model.isPersonalNote)
        XCTAssertFalse(model.draft.hasNote)
    }

    func testCombinationPrioritySwapsExclusionsAndOnlyTimer() throws {
        for order: [RestFeeling] in [[.eyes, .stiff], [.stiff, .eyes]] {
            let model = launch()
            order.forEach(model.toggleFeeling)
            XCTAssertEqual(model.routine, .shouldersAndEyes)
            XCTAssertEqual(model.routine.steps.map(\.seconds), [60, 120, 120])
            model.setPersonalNote(true)
            model.editNote("第 42 页图 3")
            model.excludeDistantView()
            XCTAssertEqual(model.routine.steps.map(\.seconds), [60, 240])
            model.swap()
            XCTAssertEqual(model.plan, .quiet)
            model.swap()
            XCTAssertEqual(model.routine, .shoulders)
            model.chooseMinutes(3)
            XCTAssertEqual(model.plan, .ease)
            XCTAssertFalse(model.routine.isCombination)
            model.chooseMinutes(10)
            XCTAssertEqual(model.plan, .quiet)
            model.chooseMinutes(5)
            XCTAssertEqual(model.routine, .shoulders)
            model.toggleFeeling(.quiet)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertFalse(model.canSwap)
            model.toggleFeeling(.quiet)
            model.start(timerOnly: true)
            let session = try XCTUnwrap(model.session)
            XCTAssertEqual(session.phase(at: now).plan, .timer)
            XCTAssertEqual(session.phase(at: now).count, 1)
            XCTAssertFalse(session.phase(at: now).canSkip)
            XCTAssertEqual(session.note, "第 42 页图 3")
            model.finishEarly()
            model.leave()
        }
    }

    func testFiveMinuteSingleFeelingDefaultsAndExplicitPermissions() {
        let singles: [(RestFeeling, RestPlan)] = [(.eyes, .view), (.sleepy, .view), (.mood, .view),
                                                 (.upset, .quiet), (.quiet, .quiet), (.stuck, .quiet), (.tired, .quiet)]
        let model = launch()
        for (feeling, expected) in singles {
            model.toggleFeeling(feeling)
            XCTAssertEqual(model.plan, expected)
            XCTAssertFalse(model.routine.isCombination)
            model.clearFeelings()
        }
        model.toggleFeeling(.stiff)
        model.draft.canLeave = true
        XCTAssertEqual(model.routine, .shoulders)
        model.draft.wantsWalk = true
        XCTAssertEqual(model.plan, .walk)
        model.draft.wantsGuide = true
        XCTAssertEqual(model.plan, .guide)
        model.chooseQuiet()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
    }

    func testSkippingTransfersOnlyUnusedTimeAndSurvivesRestartAndExpiry() throws {
        var model = launch()
        model.toggleFeeling(.eyes)
        model.toggleFeeling(.stiff)
        model.setPersonalNote(true)
        model.editNote("回来核对接口")
        model.start()
        model.start(timerOnly: true)
        let deadline = now.addingTimeInterval(300)
        let initial = try XCTUnwrap(model.session)
        XCTAssertEqual(initial.phase(at: now.addingTimeInterval(59.9)).plan, .ease)
        XCTAssertEqual(initial.phase(at: now.addingTimeInterval(60)).plan, .view)
        XCTAssertEqual(initial.phase(at: now.addingTimeInterval(180)).plan, .quiet)
        now.addTimeInterval(20)
        model.skipStep(0)
        model.skipStep(0)
        model.skipStep(1)
        model = launch()
        XCTAssertEqual(model.session?.feelings, [.stiff, .eyes])
        XCTAssertEqual(model.session?.remaining(at: now), 280)
        XCTAssertEqual(model.reminderDate, deadline)
        let phase = try XCTUnwrap(model.session?.phase(at: now))
        XCTAssertEqual(phase, RestPhase(plan: .view, index: 1, count: 3, secondsRemaining: 120))
        now.addTimeInterval(120)
        model = launch()
        let quiet = try XCTUnwrap(model.session?.phase(at: now))
        XCTAssertEqual(quiet.plan, .quiet)
        XCTAssertEqual(quiet.secondsRemaining, 160)
        XCTAssertFalse(quiet.canSkip)
        now = deadline
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertNil(model.reminderDate)
        XCTAssertEqual(model.session?.note, "回来核对接口")
        model.extend()
        XCTAssertEqual(model.session?.phase(at: now).count, 1)
        XCTAssertEqual(model.session?.phase(at: now).plan, .quiet)
        XCTAssertEqual(model.reminderDate, deadline.addingTimeInterval(60))
        now.addTimeInterval(15)
        model.finishEarly()
        now.addTimeInterval(86400)
        XCTAssertNil(launch().session)
    }

    func testTwoSkipsAtBoundariesAndDamagedScheduleStayQuiet() throws {
        let model = launch()
        model.toggleFeeling(.eyes)
        model.toggleFeeling(.stiff)
        model.setPersonalNote(true)
        model.editNote("回来检查请求")
        model.suggest(simulate: false)
        model.editCard(card)
        model.start()
        var session = try XCTUnwrap(model.session)
        XCTAssertTrue(session.skipStep(0, at: now))
        XCTAssertTrue(session.skipStep(1, at: now.addingTimeInterval(10)))
        XCTAssertEqual(session.phase(at: now.addingTimeInterval(10)).secondsRemaining, 290)
        XCTAssertFalse(session.skipStep(2, at: now.addingTimeInterval(10)))
        let data = try JSONEncoder().encode(session)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for damage: Any in [NSNull(), ["steps": [["plan": "walk", "seconds": 300]]], "bad"] {
            var broken = raw
            broken["routine"] = damage
            let decoded = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: broken))
            XCTAssertTrue(decoded.isValid)
            XCTAssertEqual(decoded.phase(at: now).plan, .quiet)
            XCTAssertFalse(decoded.phase(at: now).canSkip)
            XCTAssertEqual(decoded.endAt, session.endAt)
            XCTAssertEqual(decoded.note, session.note)
            XCTAssertEqual(decoded.card, card)
        }
    }

    @MainActor
    func testFullDescriptionGeneratesTwoNeedsThenQuietCorrectionKeepsNextAction() async throws {
        for useCloudDouble in [false, true] {
            let model = launch()
            model.editNote(sample)
            if useCloudDouble {
                model.requestDeepSeek()
                model.sendOnce(try XCTUnwrap(model.consent?.id))
            } else {
                model.previewMode = .local
                model.suggest()
            }
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            XCTAssertEqual(model.returnCard, card)
            XCTAssertFalse(model.conditions.canLeave)
            XCTAssertEqual(model.routine, .shouldersAndEyes)
            model.correct("我不想动了，只想安静坐着")
            if useCloudDouble { model.sendOnce(try XCTUnwrap(model.consent?.id)) }
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertFalse(model.canSwap)
            XCTAssertEqual(model.returnCard, card)
            model.start()
            model.finishEarly()
            XCTAssertEqual(launch().returnCard, card)
            model.leave()
        }
    }

    @MainActor
    func testSwitchToPersonalNoteInvalidatesPendingReviewWithoutReleasingRestrictions() async throws {
        let model = launch()
        model.draft = RestDraft(minutes: 5, canLeave: true, wantsWalk: true,
                                note: "眼睛酸，电脑没人看，别开声音。回来核对表格。", wantsGuide: true)
        model.requestDeepSeek()
        let first = try XCTUnwrap(model.consent)
        model.setPersonalNote(true)
        model.sendOnce(first.id)
        XCTAssertNil(model.consent)
        XCTAssertEqual(model.page, .home)
        XCTAssertFalse(model.preparing)
        model.setPersonalNote(false)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        model.setPersonalNote(true)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertFalse(model.isPreview || model.preparing)
        XCTAssertFalse(model.conditions.canLeave || model.conditions.wantsGuide)
        XCTAssertNil(model.returnCard)
        XCTAssertEqual(model.plan, .quiet)
    }

    @MainActor
    func testReviewRetainsOnlyManualChoicesAndRestrictionsWhenTextPurposeChanges() async throws {
        let model = launch()
        model.previewMode = .local
        model.editNote(sample)
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        model.changeConditions()
        model.setPersonalNote(true)
        XCTAssertNil(model.returnCard)
        XCTAssertFalse(model.isPreview)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.conditions.wantsStretch || model.conditions.wantsEyeRest)
        model.toggleFeeling(.eyes)
        model.setPersonalNote(false)
        model.suggest()
        try await settle(model)
        model.editCard(card)
        model.excludeStretch()
        XCTAssertEqual(model.plan, .view)
        model.setPersonalNote(true)
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.conditions.excludesStretch)
        XCTAssertEqual(model.returnCard, card)
        model.editNote("更新了便签")
        XCTAssertNil(model.returnCard)
    }

    func testCombinationUsesVerifiedNeedsNotOrderOfRemoteCandidates() throws {
        let note = "坐久了。回来先运行测试。"
        let draft = RestDraft(minutes: 5, note: note)
        let reply = AssistanceReply(plans: [.quiet, .view], card: ReturnCard(nextAction: "先运行测试"))
        let checked = try CheckedSuggestion(validating: AssistanceRequest(draft: draft), reply: reply, online: true)
        XCTAssertEqual(checked.conditions.combination, .shoulders)
        let both = AssistanceRequest(draft: RestDraft(minutes: 5, note: sample))
        let one = AssistanceReply(plans: [.quiet], card: card)
        let combined = try CheckedSuggestion(validating: both, reply: one, online: true)
        XCTAssertEqual(combined.conditions.combination, .shouldersAndEyes)
    }

    @MainActor
    func testManualAdditionsOverrideAnEarlierSuggestionWithoutResendingOrLosingTheCard() async throws {
        let model = launch()
        model.previewMode = .local
        model.editNote("回来核对接口。")
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertTrue(model.canAddFeeling(.eyes))
        model.addFeeling(.eyes)
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.canAddFeeling(.stiff))
        model.addFeeling(.stiff)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertFalse(model.preparing)
        XCTAssertNil(model.consent)
        XCTAssertEqual(model.returnCard, ReturnCard(nextAction: "核对接口"))
        model.excludeDistantView()
        XCTAssertFalse(model.canAddFeeling(.eyes))
        XCTAssertEqual(model.routine, .shoulders)
        model.excludeStretch()
        XCTAssertFalse(model.canAddFeeling(.stiff))
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
    }

    @MainActor
    func testNegationTaskWordsAndLaterCorrectionDoNotInventACombination() async throws {
        for text in ["眼睛不酸，坐久了。", "不是眼睛酸，是肩膀有点僵。", "坐久了，回来检查眼睛酸的原因。", "眼睛酸，没坐很久。",
                     "坐久了，眼睛酸，后来眼睛不酸了。", "坐久了，眼睛酸，但这里看不到远处。"] {
            let model = launch()
            model.previewMode = .local
            model.editNote(text)
            model.suggest()
            try await settle(model)
            XCTAssertTrue(model.isPreview, text)
            XCTAssertNotEqual(model.routine, .shouldersAndEyes, text)
        }
        let model = launch()
        model.previewMode = .local
        model.editNote(sample)
        model.suggest()
        try await settle(model)
        model.correct("眼睛不酸了。")
        try await settle(model)
        XCTAssertEqual(model.routine, .shoulders)
        model.correct("现在不想活动了。")
        try await settle(model)
        XCTAssertFalse(model.routine.hasStretch)
        XCTAssertTrue(model.canSwap)
        model.swap()
        XCTAssertEqual(model.plan, .view)
        XCTAssertEqual(model.returnCard, card)
    }

    func testHistoryNeverTurnsARoutineRatingIntoASingleExercisePreference() {
        let model = launch()
        model.setPersonalization(true)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        XCTAssertTrue(model.routine.isCombination)
        model.start()
        model.finishEarly()
        model.rate(.worse)
        model.extend()
        model.finishEarly()
        model.rate(.better)
        model.leave()
        XCTAssertEqual(model.historyCount, 0)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        XCTAssertTrue(model.matchesHistory)
        XCTAssertEqual(model.plan, .quiet)
        model.clearHistory()
        XCTAssertEqual(model.routine, .shoulders)
    }
}
