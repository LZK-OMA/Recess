import Foundation
import XCTest
@testable import Recess

final class AssistanceFlowTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("test.json")) }
    private let sampleA = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
    private let sampleC = "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。"
    private let sampleG = "别开声音。回来核对表格第二列。"
    private let revision = ReturnCard(progress: "读到第 42 页", nextAction: "先圈出图 3 旁边的批注")

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    @MainActor
    private func settle(_ model: RestViewModel, file: StaticString = #filePath, line: UInt = #line) async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(2))
        while model.preparing && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(model.preparing, file: file, line: line)
    }

    @MainActor
    func testExplicitPreviewUsesSpokenTimeOnlyForTheFreshDefault() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.editNote("想歇三分钟。回来检查请求。")
        model.suggest(simulate: false)
        XCTAssertFalse(model.preparing)
        XCTAssertEqual(model.conditions.minutes, 5)
        model.changeConditions()
        model.suggest()
        try await settle(model)
        XCTAssertTrue(model.isPreview)
        XCTAssertEqual(model.conditions.minutes, 3)
        model.changeConditions()
        model.chooseMinutes(5)
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.conditions.minutes, 5)
        XCTAssertTrue(model.differences.contains("你提到了 3 分钟，本次按你选择的 5 分钟安排。"))
    }

    func testOfflineGManualCardKeepsOriginalUntilDeleted() throws {
        var model = RestViewModel(store: store)
        model.draft = RestDraft(minutes: 1, note: sampleG)
        model.suggest()
        XCTAssertFalse(model.preparing)
        XCTAssertNil(model.returnCard)
        let manual = ReturnCard(progress: "  ", nextAction: "核对第二列")
        XCTAssertNil(manual.progress)
        model.editCard(manual)
        model.changeConditions()
        model.draft.minutes = 3
        model.suggest()
        XCTAssertEqual(model.returnCard, manual)
        model.start()
        model.finishEarly()
        model.extend()
        model = RestViewModel(store: store)
        XCTAssertEqual(model.returnCard, manual)
        XCTAssertEqual(model.session?.note, sampleG)
        model.finishEarly()
        model.editCard(ReturnCard())
        XCTAssertNil(try store.read().session?.card)
        XCTAssertEqual(model.session?.note, sampleG)
        model.editCard(manual)
        model.editNote("")
        let restored = try XCTUnwrap(store.read().session)
        XCTAssertEqual(restored.note, "")
        XCTAssertNil(restored.card)
        model.leave()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
    }

    func testUpdatingOriginalInvalidatesOldSummaryAndOldFilesStillDecode() throws {
        let model = RestViewModel(store: store)
        model.draft = RestDraft(minutes: 3, note: sampleC)
        model.suggest()
        model.editCard(revision)
        model.editNote(sampleG)
        XCTAssertNil(model.returnCard)
        model.start()
        let data = try Data(contentsOf: store.file)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"card\""))
        XCTAssertEqual(RestViewModel(store: store).session?.note, sampleG)
        model.finishEarly()
        model.editCard(revision)
        model.editNote("新原话")
        XCTAssertNil(try store.read().session?.card)
    }

    @MainActor
    func testCorrectionKeepsUserEditsAndOnlyChangesSpecifiedConditions() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 5, scene: .classroom, note: sampleC)
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.plan, .walk)
        XCTAssertEqual(model.returnCard?.nextAction, "接着看教材第 42 页图 3 下面那段")
        model.editCard(revision)
        model.correct("只剩一分钟，也不能出去了。")
        try await settle(model)
        XCTAssertEqual(model.plan, .ease)
        XCTAssertEqual(model.conditions.minutes, 1)
        XCTAssertFalse(model.conditions.canLeave)
        XCTAssertFalse(model.conditions.wantsGuide)
        XCTAssertEqual(model.returnCard, revision)
        model.start()
        XCTAssertEqual(model.session?.minutes, 1)
        XCTAssertEqual(model.session?.note, sampleC)
        XCTAssertEqual(model.session?.card, revision)
        model.finishEarly()
        XCTAssertEqual(RestViewModel(store: store).returnCard, revision)
    }

    @MainActor
    func testLocalReviewSeparatesNegatedSymptomsAndStudyTasks() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.editNote("眼睛酸，肩膀并没有发僵。")
        model.suggest()
        try await settle(model)
        XCTAssertTrue(model.isPreview)
        XCTAssertEqual(model.plan, .view)
        XCTAssertNil(model.conditions.combination)
        XCTAssertEqual(model.returnCard, ReturnCard())
        model.changeConditions()
        model.editNote("坐久了，我打算查眼睛酸的原因。")
        model.suggest()
        try await settle(model)
        XCTAssertTrue(model.isPreview)
        XCTAssertEqual(model.routine, .shoulders)
        XCTAssertFalse(model.conditions.wantsEyeRest)
        XCTAssertEqual(model.returnCard, ReturnCard(nextAction: "我打算查眼睛酸的原因"))
    }

    @MainActor
    func testComputerSupervisionStopsAnExistingWalkOnlyAfterConfirmation() async throws {
        for useCloudDouble in [false, true] {
            let model = RestViewModel(store: store, cloud: PreviewAssistant())
            model.editNote(sampleC)
            if useCloudDouble {
                model.requestDeepSeek()
                model.sendOnce(try XCTUnwrap(model.consent?.id))
            } else {
                model.previewMode = .local
                model.suggest()
            }
            try await settle(model)
            XCTAssertEqual(model.plan, .walk)
            model.correct("电脑需要照看。")
            if useCloudDouble {
                XCTAssertEqual(model.plan, .walk)
                model.dismissConsent()
                XCTAssertTrue(model.conditions.canLeave)
                model.correct("电脑需要照看。")
                model.sendOnce(try XCTUnwrap(model.consent?.id))
            }
            XCTAssertFalse(model.conditions.canLeave)
            XCTAssertTrue(model.draft.movementChosen)
            try await settle(model)
            XCTAssertTrue(model.isPreview)
            XCTAssertEqual(model.routine, .shoulders)
            XCTAssertEqual(model.conditions.minutes, 5)
            XCTAssertFalse(model.conditions.canLeave || model.conditions.wantsWalk)
            XCTAssertFalse(model.conditions.offers.contains(.walk))
            XCTAssertEqual(model.returnCard, ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段"))
        }
    }

    @MainActor
    func testDecliningOnlyActivityPreservesEyeRestAndManualCardOnRereview() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.editNote("盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。")
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertEqual(model.returnCard, ReturnCard(progress: "登录页面写好了", nextAction: "继续调试登录接口"))
        let edited = ReturnCard(nextAction: "先运行登录接口的测试")
        model.editCard(edited)
        model.correct("不想活动")
        try await settle(model)
        XCTAssertEqual(model.conditions.offers, [.view, .quiet])
        XCTAssertEqual(model.plan, .view)
        XCTAssertFalse(model.routine.hasStretch)
        XCTAssertEqual(model.returnCard, edited)
        model.changeConditions()
        model.setPersonalNote(true)
        model.setPersonalNote(false)
        model.suggest()
        try await settle(model)
        XCTAssertTrue(model.isPreview)
        XCTAssertEqual(model.plan, .view)
        XCTAssertNil(model.conditions.combination)
        XCTAssertFalse(model.conditions.canLeave)
        XCTAssertEqual(model.returnCard, edited)
        model.correct("现在想原地舒展。")
        try await settle(model)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertEqual(model.returnCard, edited)
    }

    @MainActor
    func testImmediateActionsRespectCorrectionBeforeLocalAnalysisRuns() async throws {
        enum Action: CaseIterable { case skip, start, timer, change }
        for action in Action.allCases {
            let model = RestViewModel(store: store)
            model.previewMode = .local
            model.draft = RestDraft(minutes: 5, scene: .classroom, note: sampleC)
            model.suggest()
            try await settle(model)
            XCTAssertEqual(model.plan, .walk)
            model.editCard(revision)

            // Keep the main actor until the user action has cancelled the pending work.
            model.correct("只剩一分钟，也不能出去了。")
            XCTAssertTrue(model.preparing)
            if action == .change {
                model.changeConditions()
                XCTAssertEqual(model.page, .home)
                XCTAssertEqual(model.draft.minutes, 1)
                XCTAssertTrue(model.draft.movementChosen)
                XCTAssertFalse(model.draft.canLeave)
                XCTAssertEqual(model.returnCard, revision)
                continue
            }
            if action == .skip { model.keepOriginal() }
            model.start(timerOnly: action == .timer)
            XCTAssertFalse(model.preparing)
            XCTAssertEqual(model.session?.minutes, 1, "\(action)")
            XCTAssertEqual(model.session?.plan, action == .timer ? .timer : .quiet, "\(action)")
            model.finishEarly()
            XCTAssertEqual(model.session?.note, sampleC)
            XCTAssertEqual(model.returnCard, revision)
            model.leave()
        }
    }

    @MainActor
    func testHistoryAppliesToParsedConditionsButViewExclusionWins() async throws {
        let model = RestViewModel(store: store)
        model.setPersonalization(true)
        model.draft = RestDraft(minutes: 3, scene: .library, need: .tired)
        model.suggest()
        model.swap()
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
        model.previewMode = .local
        model.draft = RestDraft(minutes: 3, scene: .library, note: sampleA)
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
        XCTAssertEqual(model.returnCard?.progress, "接口有 10 条")
        model.start()
        model.finishEarly()
        model.leave()
        let saved = String(decoding: try Data(contentsOf: store.file), as: UTF8.self)
        XCTAssertFalse(saved.contains("接口"))
        XCTAssertFalse(saved.contains("筛完"))
    }

    @MainActor
    func testNoStudyTaskIsDifferentFromUnrecognizedText() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 3, note: "室友睡了，别出声。我只想在座位上安静一会儿。")
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.returnCard, ReturnCard())
        model.start()
        model.finishEarly()
        XCTAssertEqual(try store.read().session?.card, ReturnCard())
        model.leave()
        model.draft = RestDraft(minutes: 3, note: "冰箱贴是蓝色。")
        model.suggest()
        try await settle(model)
        XCTAssertNil(model.returnCard)
        model.start()
        XCTAssertEqual(model.session?.note, "冰箱贴是蓝色。")
    }

    func testConflictingControlsTakePriorityAndInvalidRepliesAreRejected() {
        let input = RestDraft(minutes: 3, note: "可以出去走走，想听引导，只有 5 分钟。", movementChosen: true, soundChosen: true)
        let request = AssistanceRequest(draft: input)
        var reply = PreviewAssistant().interpret(request)
        let checked = CheckedSuggestion(request: request, reply: reply)
        XCTAssertEqual(checked?.conditions.minutes, 3)
        XCTAssertEqual(checked?.conditions.canLeave, false)
        XCTAssertEqual(checked?.conditions.wantsGuide, false)
        XCTAssertEqual(checked?.differences.count, 3)
        reply.card = ReturnCard(progress: "不存在的进度")
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply))

        let negative = AssistanceRequest(draft: RestDraft(minutes: 3, note: "还没看接口，回来检查请求。"))
        var falseProgress = PreviewAssistant().interpret(negative)
        falseProgress.card = ReturnCard(progress: "看接口", nextAction: "检查请求")
        XCTAssertNil(CheckedSuggestion(request: negative, reply: falseProgress))
        let dangerous = AssistanceReply(plans: [.walk], card: PreviewAssistant().interpret(negative).card, movement: .walk)
        XCTAssertNil(CheckedSuggestion(request: negative, reply: dangerous))
    }

    @MainActor
    func testInvalidOrSlowSimulationFallsBackWithoutLosingRawInput() async throws {
        for mode in [PreviewMode.invalid, .slow] {
            let model = RestViewModel(store: store, timeout: .milliseconds(50))
            model.previewMode = mode
            model.draft = RestDraft(minutes: 1, note: sampleG)
            model.suggest()
            try await settle(model)
            XCTAssertNotNil(model.previewNotice)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertNil(model.returnCard)
            model.start()
            XCTAssertEqual(model.session?.note, sampleG)
            model.finishEarly()
            model.leave()
        }
    }

    @MainActor
    func testDeletingNoteAfterCorrectionDoesNotRestoreOriginalTime() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 5, note: sampleC)
        model.suggest()
        try await settle(model)
        model.correct("只剩一分钟，也不能出去了。")
        try await settle(model)
        model.editNote("")
        XCTAssertNil(model.returnCard)
        XCTAssertEqual(model.conditions.minutes, 1)
        XCTAssertFalse(model.conditions.canLeave)
        model.start()
        XCTAssertEqual(model.session?.minutes, 1)
        XCTAssertNil(model.session?.card)
        XCTAssertEqual(model.session?.note, "")
    }

    @MainActor
    func testUnclearCorrectionPreservesSelectionAndUnsupportedTimeRequiresNewChoice() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 5, note: sampleC)
        model.suggest()
        try await settle(model)
        model.editCard(revision)
        model.correct("就刚才那个吧。")
        try await settle(model)
        XCTAssertEqual(model.plan, .walk)
        XCTAssertNotNil(model.previewNotice)
        model.correct("只剩三十一分钟。")
        try await settle(model)
        XCTAssertEqual(model.page, .home)
        XCTAssertNil(model.draft.minutes)
        XCTAssertEqual(model.draft.note, sampleC)
        XCTAssertNotNil(model.previewNotice)
        model.start(timerOnly: true)
        XCTAssertNil(model.session)
        model.draft.minutes = 1
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.returnCard, revision)
        XCTAssertEqual(model.conditions.minutes, 1)
        XCTAssertFalse(model.conditions.offers.contains(.walk))
    }

    @MainActor
    func testExplicitSilenceSurvivesReturningToHomeAndReprocessingOriginal() async throws {
        let model = RestViewModel(store: store)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 3, note: "想听放松引导。刚写好标题。")
        model.suggest()
        try await settle(model)
        XCTAssertEqual(model.plan, .guide)
        model.correct("改成静音。")
        try await settle(model)
        model.changeConditions()
        model.suggest()
        try await settle(model)
        XCTAssertFalse(model.conditions.wantsGuide)
        XCTAssertFalse(model.conditions.offers.contains(.guide))
        XCTAssertEqual(model.returnCard?.progress, "刚写好标题")
    }

    func testIndirectNegationsDoNotPermitLeavingOrPlayback() {
        let parser = PreviewAssistant()
        for text in ["我不再想听引导了", "不是想听引导", "没打算听引导"] {
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: text))
            XCTAssertEqual(parser.interpret(request).wantsGuide, false, text)
        }
        let draft = RestDraft(minutes: 5, note: "我不再能出去走走了")
        XCTAssertEqual(parser.interpret(AssistanceRequest(draft: draft)).movement, .stay)
    }

    @MainActor
    func testLateProviderCannotReplaceNewNoteOrReviveDeletedNote() async throws {
        let delayed = SuspendedAssistant()
        let model = RestViewModel(store: store, assistant: delayed)
        model.previewMode = .local
        model.draft = RestDraft(minutes: 5, note: sampleC)
        model.suggest()
        try await delayed.waitForRequest()
        model.changeConditions()
        model.draft = RestDraft(minutes: 3, note: sampleA)
        model.suggest()
        try await settle(model)
        await delayed.release()
        try await Task.sleep(for: .milliseconds(25))
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertEqual(model.returnCard?.progress, "接口有 10 条")

        let other = SuspendedAssistant()
        let second = RestViewModel(store: store, assistant: other)
        second.previewMode = .local
        second.draft = RestDraft(minutes: 5, note: sampleC)
        second.suggest()
        try await other.waitForRequest()
        second.editNote("")
        await other.release()
        try await Task.sleep(for: .milliseconds(25))
        XCTAssertFalse(second.preparing)
        XCTAssertNil(second.returnCard)
        XCTAssertFalse(second.draft.hasNote)
        XCTAssertFalse(second.isPreview)
    }

    @MainActor
    func testNonCooperativeProviderCannotBlockDeadlineOrDirectStart() async throws {
        for startImmediately in [false, true] {
            let delayed = SuspendedAssistant()
            let model = RestViewModel(store: store, assistant: delayed, timeout: .milliseconds(150))
            model.previewMode = .local
            model.draft = RestDraft(minutes: 5, note: sampleC)
            model.suggest()
            try await delayed.waitForRequest()
            if !startImmediately {
                try await settle(model)
                XCTAssertNotNil(model.previewNotice)
            }
            model.start()
            let deadline = model.reminderDate
            await delayed.release()
            try await Task.sleep(for: .milliseconds(25))
            XCTAssertEqual(model.reminderDate, deadline)
            XCTAssertEqual(model.page, .resting)
            XCTAssertEqual(model.session?.plan, .quiet)
            XCTAssertEqual(model.session?.note, sampleC)
            XCTAssertNil(model.returnCard)
            model.finishEarly()
            model.leave()
        }
    }
}

/// The first call deliberately ignores cancellation, as a late server callback can do.
private actor SuspendedAssistant: RestAssistant {
    private var pending: CheckedContinuation<Void, Never>?
    private var first = true

    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        if first {
            first = false
            await withCheckedContinuation { pending = $0 }
        }
        return PreviewAssistant().interpret(request)
    }

    func waitForRequest() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while pending == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertNotNil(pending)
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}
