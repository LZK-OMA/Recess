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

    @MainActor
    func testEveryMinuteHasAnExactLocalScheduleAndRestoresTheSameDeadline() async throws {
        let examples = [1: [1], 2: [1, 1], 3: [1, 2], 4: [1, 2, 1], 5: [1, 2, 2],
                        7: [1, 2, 4], 8: [2, 3, 3], 10: [2, 3, 5], 15: [2, 3, 10],
                        23: [2, 3, 18], 30: [2, 3, 25]]
        let model = launch()
        model.previewMode = .local
        for minutes in 1...30 {
            model.chooseMinutes(minutes)
            model.editNote(sample)
            model.suggest()
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            XCTAssertFalse(model.conditions.canLeave || model.conditions.wantsGuide)
            let schedule = model.routine
            XCTAssertTrue(schedule.isValid(for: minutes))
            XCTAssertEqual(schedule.steps.first?.plan, minutes == 1 ? .view : .ease)
            XCTAssertEqual(schedule.steps.reduce(0) { $0 + $1.seconds }, minutes * 60)
            if let expected = examples[minutes] {
                XCTAssertEqual(schedule.steps.map { $0.seconds / 60 }, expected)
            }
            model.start()
            let session = try XCTUnwrap(launch().session)
            XCTAssertEqual(session.routine, schedule)
            XCTAssertEqual(session.remaining(at: now), minutes * 60)
            XCTAssertEqual(session.card, card)
            model.finishEarly()
            model.leave()
            XCTAssertEqual(model.draft.minutes, 5)
        }
    }

    @MainActor
    func testLongBreakPersonalizationMatchesTheExactDurationAndNeverOverridesARestriction() async throws {
        let model = launch()
        model.setPersonalization(true)
        model.chooseMinutes(15)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()

        model.previewMode = .local
        for minutes in [10, 15] {
            model.chooseMinutes(minutes)
            model.draft.scene = .library
            model.editNote("坐久了有点僵。回来核对表格。")
            model.suggest()
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            XCTAssertEqual(model.matchesHistory, minutes == 15)
            XCTAssertEqual(model.plan, minutes == 15 ? .quiet : .ease)
            model.changeConditions()
        }
        model.clearHistory()
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.plan, .ease)
        model.chooseQuiet()
        XCTAssertFalse(model.canSwap)
        XCTAssertEqual(model.routine, .single(.quiet, minutes: 15))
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
            XCTAssertEqual(model.routine.steps.map(\.plan), [.ease, .quiet])
            XCTAssertEqual(model.routine.steps.map(\.seconds), [120, 480])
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
    func testExplicitPreferenceReplacesOnlyTheConfirmedQuietRestriction() async throws {
        for walk in [true, false] {
            let model = launch()
            model.previewMode = .local
            model.editNote("只想安静坐着，不想活动，不方便远眺。")
            model.suggest()
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            model.changeConditions()
            model.editNote("")
            model.clearFeelings()
            model.chooseMinutes(5)
            model.setGuide(false)
            model.setMovement(leave: false, walk: false)
            XCTAssertEqual(model.conditions.offers, [.quiet])
            if walk {
                model.setMovement(leave: true, walk: false)
                XCTAssertEqual(model.conditions.offers, [.quiet])
                model.setMovement(leave: true, walk: true)
            } else {
                model.setGuide(true)
            }
            XCTAssertEqual(model.plan, walk ? .walk : .guide)
            XCTAssertFalse(model.conditions.quietRequested)
            XCTAssertEqual(model.conditions.canLeave, walk)
            XCTAssertEqual(model.conditions.wantsGuide, !walk)
            XCTAssertTrue(model.conditions.excludesStretch)
            XCTAssertTrue(model.conditions.excludesView)
            model.start()
            XCTAssertEqual(model.session?.plan, walk ? .walk : .guide)
            model.finishEarly()
            model.leave()
        }
    }

    @MainActor
    func testExplicitCorrectionCanReplaceQuietButPermissionAloneCannot() async throws {
        for online in [true, false] {
            let model = launch()
            model.editNote("只想安静坐着。回来核对接口。")
            if online {
                model.requestDeepSeek()
                model.sendOnce(try XCTUnwrap(model.consent?.id))
            } else {
                model.previewMode = .local
                model.suggest()
            }
            try await settle(model)
            XCTAssertEqual(model.conditions.offers, [.quiet])
            for permission in ["可以离座", "可以走动", "可以散步"] {
                model.correct("改成三分钟，\(permission)。")
                if online { model.sendOnce(try XCTUnwrap(model.consent?.id)) }
                try await settle(model)
                XCTAssertEqual(model.conditions.offers, [.quiet], permission)
                XCTAssertEqual(model.conditions.minutes, 3)
            }
            model.correct("我可以离座，想去散步。")
            if online {
                let first = try XCTUnwrap(model.consent?.id)
                model.dismissConsent()
                model.sendOnce(first)
                XCTAssertEqual(model.conditions.offers, [.quiet])
                model.correct("我可以离座，想去散步。")
                model.sendOnce(try XCTUnwrap(model.consent?.id))
            }
            try await settle(model)
            XCTAssertEqual(model.plan, .walk)
            XCTAssertFalse(model.conditions.wantsGuide)
            XCTAssertEqual(model.returnCard, ReturnCard(nextAction: "核对接口"))
        }
    }

    @MainActor
    func testAddingStretchSelectsItEvenWhenTheBreakIsTooShortForASplit() async throws {
        for minutes in [2, 3] {
            for online in [false, true] {
                let model = launch()
                model.chooseMinutes(minutes)
                model.editNote("回来核对接口。")
                if online {
                    model.requestDeepSeek()
                    model.sendOnce(try XCTUnwrap(model.consent?.id))
                } else {
                    model.previewMode = .local
                    model.suggest()
                }
                try await settle(model)
                XCTAssertEqual(model.plan, .quiet)
                XCTAssertTrue(model.canAddFeeling(.stiff))
                model.addFeeling(.stiff)
                XCTAssertEqual(model.routine, .single(.ease, minutes: minutes))
                XCTAssertFalse(model.canAddFeeling(.stiff))
                XCTAssertFalse(model.preparing)
                XCTAssertNil(model.consent)
                model.start()
                XCTAssertEqual(model.session?.plan, .ease)
                XCTAssertEqual(model.returnCard, ReturnCard(nextAction: "核对接口"))
                model.finishEarly()
                model.leave()
            }
        }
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

    @MainActor
    func testSingleFeelingHistoryCannotOverrideTwoVerifiedNeeds() async throws {
        let model = launch()
        model.setPersonalization(true)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()

        model.previewMode = .local
        model.draft = RestDraft(minutes: 5, scene: .library, note: sample)
        model.suggest()
        try await settle(model)
        XCTAssertTrue(model.isPreview)
        XCTAssertTrue(model.conditions.wantsEyeRest && model.conditions.wantsStretch)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertEqual(model.returnCard, card)

        // A correction that leaves only the exact original need may use that rating again.
        model.correct("眼睛不酸了。")
        try await settle(model)
        XCTAssertTrue(model.matchesHistory)
        XCTAssertEqual(model.plan, .quiet)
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
        XCTAssertEqual(model.combinationHistoryCount, 1)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        XCTAssertFalse(model.matchesHistory)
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

    func testCompletedRoutineReplaysTheEntireReviewedSplitForReversedFeelingsAndCanBeCleared() throws {
        var model = launch()
        model.setPersonalization(true)
        var original = RestDraft(minutes: 10, scene: .library)
        original.setFeelings([.eyes, .stiff])
        let split = RestRoutine(steps: [
            RestStep(plan: .ease, seconds: 60), RestStep(plan: .view, seconds: 120),
            RestStep(plan: .quiet, seconds: 420)
        ])
        try original.acceptSchedule(split)
        model.draft = original
        model.start()
        XCTAssertEqual(model.session?.routine, split)
        now.addTimeInterval(600)
        model.refresh()
        model.rate(.worse)
        model.extend()
        now.addTimeInterval(60)
        model = launch()
        XCTAssertEqual(model.page, .result)
        model.rate(.better)
        model.leave()
        model.leave()
        model = launch()
        XCTAssertEqual(model.historyCount, 0)
        XCTAssertEqual(model.combinationHistoryCount, 1)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.matchesHistory)

        model.chooseMinutes(10)
        model.draft.scene = .library
        model.toggleFeeling(.stiff)
        XCTAssertFalse(model.matchesHistory)
        model.toggleFeeling(.eyes)
        XCTAssertTrue(model.matchesHistory)
        XCTAssertEqual(model.routine, split)
        XCTAssertNil(model.conditions.suggestedRoutine)
        model.suggest()
        model.swap()
        XCTAssertFalse(model.matchesHistory)
        model.swap()
        model.swap()
        XCTAssertTrue(model.matchesHistory)
        model.start()
        XCTAssertEqual(launch().session?.routine, split)
        model.finishEarly()
        model.leave() // no feedback, keep the previous rating
        XCTAssertEqual(model.totalHistoryCount, 1)
        original.resetSchedule()
        model.draft = original
        XCTAssertTrue(model.matchesHistory)
        model.clearHistory()
        XCTAssertTrue(model.personalized)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertEqual(model.routine, original.routine(for: .ease))
        XCTAssertNotEqual(model.routine, split)
        XCTAssertEqual(launch().totalHistoryCount, 0)
    }

    func testRejectionReranksCompleteRoutinesAndDisablingPersonalizationDeletesBothKinds() {
        let model = launch()
        model.setPersonalization(true)
        let draft = RestDraft(minutes: 10, scene: .dorm, need: .stiff)
        for choice in [RestPlan.quiet, .ease, .view] {
            model.draft = draft
            for _ in 0..<3 where model.plan != choice { model.swap() }
            XCTAssertEqual(model.plan, choice)
            model.start()
            now.addTimeInterval(600)
            model.refresh()
            model.rate(.better)
            model.leave()
        }
        XCTAssertEqual(model.historyCount, 1)
        XCTAssertEqual(model.combinationHistoryCount, 2)
        model.draft = draft
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .ease)
        XCTAssertFalse(model.routine.hasView)
        XCTAssertTrue(model.matchesHistory)
        model.excludeStretch()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertTrue(model.matchesHistory)
        model.draft = draft
        model.setPersonalization(false)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertEqual(model.plan, .ease)
        let restored = launch()
        XCTAssertFalse(restored.personalized)
        restored.setPersonalization(true)
        restored.draft = draft
        XCTAssertFalse(restored.matchesHistory)
        XCTAssertEqual(restored.totalHistoryCount, 0)
    }

    func testSkippedAndEarlyFlagsSurviveRelaunchAndPreventPositiveReuse() throws {
        var model = launch()
        model.setPersonalization(true)
        let draft = RestDraft(minutes: 5, scene: .library, need: .stiff)
        for skip in [true, false] {
            model.draft = draft
            model.start()
            now.addTimeInterval(20)
            if skip {
                model.skipStep(0)
                now.addTimeInterval(280)
            } else {
                model.finishEarly()
            }
            model = launch()
            XCTAssertEqual(model.page, .result)
            XCTAssertEqual(model.session?.skipped, skip)
            XCTAssertEqual(model.session?.endedEarly, !skip)
            model.rate(.better)
            model.leave()
            model.draft = draft
            XCTAssertFalse(model.matchesHistory)
        }
        XCTAssertEqual(model.combinationHistoryCount, 2)
        XCTAssertEqual(model.historyCount, 0)
    }
}
