import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Recess

final class DeepSeekFlowTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("test.json")) }
    private let sample = RestDraft(minutes: 5, scene: .classroom,
                                   note: "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。")
    private let readingCard = ReturnCard(progress: "已核对第 41 页的批注", nextAction: "从第 42 页图 3 下方继续读")
    private let loginNote = "盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。"
    private let loginCard = ReturnCard(progress: "登录页面写好了", nextAction: "继续调试登录接口")

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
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
    private func submitDraft(_ model: RestViewModel) async throws {
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
    }

    @MainActor
    private func completeRest(_ model: RestViewModel, plan: RestPlan = .quiet, minutes: Int,
                              note: String, card: ReturnCard? = nil) {
        XCTAssertEqual(model.page, .confirm)
        XCTAssertEqual(model.plan, plan)
        XCTAssertEqual(model.draft.note, note)
        XCTAssertEqual(model.returnCard, card)
        model.start()
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.session?.plan, plan)
        XCTAssertEqual(model.session?.minutes, minutes)
        model.finishEarly()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, note)
        XCTAssertEqual(model.returnCard, card)
        model.leave()
    }

    @MainActor
    func testAcceptedEmptyCardKeepsTheQuestionAvailableThroughRest() async throws {
        let provider = FixedResult(reply: AssistanceReply(plans: [.quiet], card: ReturnCard()))
        let model = RestViewModel(store: store, cloud: provider)
        let question = "结果到底有几条？"
        model.draft = RestDraft(minutes: 3, note: question)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
        XCTAssertEqual(model.returnCard, ReturnCard())
        XCTAssertNotNil(model.previewNotice)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "acceptedNoTask")
        #endif
        model.start()
        model.finishEarly()
        XCTAssertEqual(model.session?.note, question)
        XCTAssertEqual(model.returnCard, ReturnCard())
        model.editNote("")
        XCTAssertNil(model.returnCard)
        XCTAssertEqual(model.session?.note, "")
    }

    @MainActor
    func testRejectedExcerptAndTimeoutOnlyLogFixedCodesAndRetainOriginal() async throws {
        let note = "还没核对第 23 页。"
        let cases: [(any RestAssistant, String)] = [
            (FixedResult(reply: AssistanceReply(plans: [.quiet], card: ReturnCard(progress: "核对第 23 页。"))),
             "rejected.progressMismatch"),
            (FixedResult(error: DeepSeekAssistant.Failure.relayTimeout), "relayTimeout"),
            (FixedResult(error: URLError(.timedOut)), "transportTimeout"),
            (FixedResult(error: DeepSeekAssistant.Failure.unavailable), "relayFailure")
        ]
        for (provider, expected) in cases {
            let model = RestViewModel(store: store, cloud: provider)
            model.draft = RestDraft(minutes: 3, note: note)
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            #if DEBUG
            XCTAssertEqual(model.lastReviewCode, expected)
            XCTAssertEqual(model.lastProgressIssue, expected == "rejected.progressMismatch" ? .partialClause : nil)
            #endif
            XCTAssertFalse(model.usingDeepSeek)
            let notice = try XCTUnwrap(model.previewNotice)
            if expected == "relayTimeout" || expected == "transportTimeout" {
                #if DEBUG && RECESS_FIXTURE
                XCTAssertEqual(notice, "等待超时，已为你安排安静休息。")
                #else
                XCTAssertEqual(notice, "AI 响应超时，已为你安排安静休息。")
                #endif
            } else {
                XCTAssertTrue(notice.contains("可以直接休息，也可以手动记录学习进度。"))
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
            completeRest(model, minutes: 3, note: note)
        }
    }

    @MainActor
    func testSampleBNoFeasiblePlanFallsBackWithTheEntireOriginalThroughRest() async throws {
        let note = "脑子有点累，想出去走走，可电脑没人看。还没看接口，回来先检查请求。"
        let card = ReturnCard(progress: "还没看接口", nextAction: "先检查请求")
        let reply = AssistanceReply(plans: [.walk, .guide], card: card, need: .tired, movement: .stay)
        let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
        model.draft = RestDraft(minutes: 3, scene: .library, note: note)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertFalse(model.usingDeepSeek)
        XCTAssertFalse(model.canSwap)
        XCTAssertNotNil(model.previewNotice)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "rejected.noFeasiblePlan")
        XCTAssertNil(model.lastProgressIssue)
        XCTAssertNil(model.lastActionIssue)
        #endif
        completeRest(model, minutes: 3, note: note)
    }

    @MainActor
    func testProgressDetailsDistinguishFailuresAndDoNotSurviveNextRequest() async throws {
        let note = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
        let action = "看看筛完剩几条"
        let examples: [(String?, SuggestionRejection.ProgressIssue)] = [
            (nil, .missing), ("10 条", .partialClause), ("接口有10条", .outsideSource),
            ("可电脑没人看", .wrongRole), ("接口有 10 条，回来看看筛完剩几条", .multipleClauses)
        ]
        for (value, issue) in examples {
            let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: value, nextAction: action))
            let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
            model.draft = RestDraft(minutes: 3, scene: .library, note: note)
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertNil(model.returnCard)
            XCTAssertEqual(model.draft.note, note)
            XCTAssertFalse(model.usingDeepSeek)
            #if DEBUG
            XCTAssertEqual(model.lastReviewCode, "rejected.progressMismatch")
            XCTAssertEqual(model.lastProgressIssue, issue)
            #endif
            model.changeConditions()
            model.previewMode = .local
            model.suggest()
            try await settle(model)
            #if DEBUG
            XCTAssertNil(model.lastReviewCode)
            XCTAssertNil(model.lastProgressIssue)
            #endif
        }
    }

    #if DEBUG
    @MainActor
    func testDebugTraceIsVisibleBeforeClosingAfterConsecutiveRequestsAndRelaunch() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A fresh capture per launch, without redirecting stdout for other tests.
        for launch in 1...2 {
            let capture = directory.appendingPathComponent("launch-\(launch).log")
            try Data().write(to: capture)
            let output = try FileHandle(forWritingTo: capture)
            defer { try? output.close() }
            let cloud = RecordingCloud(correction: .failure(DeepSeekAssistant.Failure.relayTimeout))
            let model = RestViewModel(store: store, cloud: cloud)
            model.reviewOutput = output

            // Read via a different handle while the writer is still open. Only
            // analyze time varies independently of the model's captured metrics.
            func recorded() throws -> String {
                try String(contentsOf: capture, encoding: .utf8)
                    .replacingOccurrences(of: #"stage=analyze ms=[0-9]+"#, with: "stage=analyze ms=*",
                                          options: .regularExpression)
            }
            let start = "[Recess.timing] stage=send ms=0\n[Recess.timing] stage=analyze ms=*\n"
            let id = try await prepareLoginCorrection(model)
            let accepted = try XCTUnwrap(model.lastTerminalMs)
            let first = start + "[Recess.ai] acceptedCard\n[Recess.timing] stage=terminal ms=\(accepted)\n"
            XCTAssertEqual(try recorded(), first)

            model.sendOnce(id)
            try await settle(model)
            let timeout = try XCTUnwrap(model.lastTerminalMs)
            let second = start + "[Recess.ai] relayTimeout\n[Recess.timing] stage=terminal ms=\(timeout)\n"
            XCTAssertEqual(try recorded(), first + second)
            model.consentSheetDidClose()
            model.localPlanBecameVisible()
            let visible = try XCTUnwrap(model.lastVisibleMs)
            let all = first + second + "[Recess.timing] stage=localVisible ms=\(visible)\n"
            XCTAssertEqual(try recorded(), all)
            try checkLoginRest(model)
            XCTAssertEqual(try recorded(), all)
        }
    }
    #endif

    @MainActor
    func testFallbackVisibilityIsRecordedOnceAfterDismissalAndNeverForAnOldRequest() async throws {
        let model = RestViewModel(store: store, cloud: FixedResult(error: DeepSeekAssistant.Failure.relayTimeout))
        model.draft = sample
        for shouldShow in [true, false] {
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            XCTAssertFalse(model.usingDeepSeek)
            XCTAssertTrue(model.isLocalRecommendation)
            XCTAssertEqual(model.plan, .ease)
            XCTAssertEqual(model.routine.steps.map(\.seconds), [60, 240])
            #if DEBUG
            let terminal = try XCTUnwrap(model.lastTerminalMs)
            model.localPlanBecameVisible()
            XCTAssertNil(model.lastVisibleMs)
            model.consentSheetDidClose()
            if shouldShow {
                model.localPlanBecameVisible()
                let elapsed = try XCTUnwrap(model.lastVisibleMs)
                XCTAssertGreaterThanOrEqual(elapsed, terminal)
                try await Task.sleep(for: .milliseconds(5))
                model.localPlanBecameVisible()
                XCTAssertEqual(model.lastVisibleMs, elapsed)
            }
            #endif
            model.changeConditions()
            if !shouldShow {
                model.suggest()
                #if DEBUG
                model.localPlanBecameVisible()
                XCTAssertNil(model.lastVisibleMs)
                #endif
                XCTAssertEqual(model.returnCard, nil)
            }
        }
    }

    @MainActor
    func testTruncatedActionFallsBackAndClearsDiagnosisOnNextSend() async throws {
        let note = "还没跑通第 17 组实验，稍后重试第 17 组。"
        let card = ReturnCard(progress: "还没跑通第 17 组实验", nextAction: "重试第 17 组")
        let provider = FixedResult(reply: AssistanceReply(plans: [.quiet], card: card))
        let model = RestViewModel(store: store, cloud: provider)
        model.draft = RestDraft(minutes: 3, note: note)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertFalse(model.usingDeepSeek)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertNil(model.returnCard)
        XCTAssertEqual(model.draft.note, note)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "rejected.actionMismatch")
        XCTAssertEqual(model.lastActionIssue, .partialClause)
        XCTAssertNil(model.lastProgressIssue)
        #endif

        completeRest(model, minutes: 3, note: note)
        model.draft = RestDraft(minutes: 3, note: "还没跑通第 17 组实验，回来重试第 17 组。")
        try await submitDraft(model)
        XCTAssertEqual(model.returnCard, card)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "acceptedCard")
        XCTAssertNil(model.lastActionIssue)
        #endif
    }

    @MainActor
    func testFinalGuideSelectionRespectsExplicitRequestMuteAndUserSwap() async throws {
        let note = "我戴着耳机，想听一段放松引导。刚写好报告标题。"
        let card = ReturnCard(progress: "刚写好报告标题")
        for flag: Bool? in [nil, false, true] {
            let reply = AssistanceReply(plans: [.quiet, .guide], card: card, wantsGuide: flag)
            let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
            model.draft = RestDraft(minutes: 5, scene: .dorm, note: note)
            try await submitDraft(model)
            XCTAssertEqual(model.returnCard, card)
            XCTAssertEqual(model.plan, .guide)
            XCTAssertEqual(model.page, .confirm)
            XCTAssertNil(model.session)
            model.swap()
            XCTAssertEqual(model.plan, .quiet)
            model.changeConditions()
            model.draft.wantsGuide = false
            model.draft.soundChosen = true
            try await submitDraft(model)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertFalse(model.conditions.offers.contains(.guide))
        }
    }

    @MainActor
    func testValidatedCardWithEchoStillUsesOnlyLocalMatchingHistory() async throws {
        let provider = FixedResult(reply: AssistanceReply(
            plans: [.quiet, .view], card: ReturnCard(progress: "接口有 10 条，", nextAction: "看看筛完剩几条。"),
            movement: .stay, minutes: 3))
        let model = RestViewModel(store: store, cloud: provider)
        model.setPersonalization(true)
        model.draft = RestDraft(minutes: 3, scene: .library, need: .tired)
        model.suggest()
        model.swap()
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
        let note = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
        model.draft = RestDraft(minutes: 3, scene: .library, note: note)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        XCTAssertEqual(model.returnCard, ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条"))
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
    }

    @MainActor
    func testSamplesAAndESendIdenticalConditionsAndOnlyLocalHistoryChangesTheRanking() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        let note = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
        let input = RestDraft(minutes: 3, scene: .library, note: note)
        let card = ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条")
        model.draft = input
        try await submitDraft(model)
        let baseline = model.conditions
        XCTAssertEqual(baseline.offers, [.quiet, .view])
        XCTAssertFalse(model.matchesHistory)
        completeRest(model, minutes: 3, note: note, card: card)

        model.setPersonalization(true)
        let history: [(RestPlan, Energy)] = [(.quiet, .worse), (.view, .better)]
        for (plan, feedback) in history {
            model.draft = RestDraft(minutes: 3, scene: .library, need: .tired)
            model.suggest()
            if plan == .view { model.swap() }
            XCTAssertEqual(model.plan, plan)
            model.start()
            model.finishEarly()
            model.rate(feedback)
            model.leave()
        }
        XCTAssertEqual(model.historyCount, 2)
        model.draft = input
        try await submitDraft(model)
        XCTAssertEqual(model.conditions, baseline)
        XCTAssertTrue(model.matchesHistory)
        completeRest(model, plan: .view, minutes: 3, note: note, card: card)

        model.clearHistory()
        model.draft = input
        try await submitDraft(model)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertEqual(model.conditions, baseline)
        completeRest(model, minutes: 3, note: note, card: card)

        let calls = await spy.calls
        XCTAssertEqual(calls.map(\.draft), [input, input, input])
        for call in calls {
            let body = try XCTUnwrap(DeepSeekAssistant.makeRequest(call).httpBody)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(Set(payload.keys), ["note", "scene", "minutes", "movement", "sound"])
            XCTAssertEqual(payload["movement"] as? String, "unspecified")
            XCTAssertEqual(payload["sound"] as? String, "unspecified")
        }
    }

    @MainActor
    func testPersonalNoteNeverStartsTransportEvenWhenDurationSupportsAssistance() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, assistant: spy, cloud: spy)
        for minutes in [5, 2, 10, 30] {
            if minutes != 5 { model.chooseMinutes(minutes) }
            let note = "第 42 页图 3"
            model.setPersonalNote(true)
            model.editNote(note)
            model.requestDeepSeek()
            XCTAssertNil(model.consent)
            model.start()
            XCTAssertEqual(model.session?.minutes, minutes)
            model.finishEarly()
            XCTAssertEqual(model.session?.note, note)
            model.editNote("")
            XCTAssertEqual(RestViewModel(store: store).session?.note, "")
            model.leave()
        }
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testCancelledConsentKeepsBothManualFieldsOfflineUntilResume() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, assistant: spy, cloud: spy)
        let note = "别开声音。回来核对表格第二列。"
        let card = ReturnCard(progress: "已看第一列", nextAction: "核对第二列")
        model.editNote(note)
        model.requestDeepSeek()
        let cancelled = try XCTUnwrap(model.consent?.id)
        model.dismissConsent()
        model.sendOnce(cancelled)
        XCTAssertNil(model.consent)
        XCTAssertEqual(model.draft.note, note)
        model.suggest(simulate: false)
        model.editCard(card)
        completeRest(model, minutes: 5, note: note, card: card)
        XCTAssertEqual(model.page, .home)
        XCTAssertEqual(model.draft.minutes, 5)
        XCTAssertFalse(model.draft.hasNote)
        XCTAssertNil(model.returnCard)
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testDefaultCanBePrefilledButExplicitFiveAndCancellationAreRespected() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        let note = "想歇三分钟。回来先检查请求。"
        model.editNote(note)
        model.requestDeepSeek()
        XCTAssertEqual(model.consent?.request.draft.minutes, 3)
        model.dismissConsent()
        XCTAssertEqual(model.draft.minutes, 5)
        XCTAssertEqual(model.draft.note, note)
        try await submitDraft(model)
        XCTAssertEqual(model.conditions.minutes, 3)
        model.start()
        model.finishEarly()
        model.leave()
        model.chooseMinutes(5)
        model.editNote(note)
        try await submitDraft(model)
        XCTAssertEqual(model.conditions.minutes, 5)
        XCTAssertTrue(model.differences.contains("你提到了 3 分钟，本次按你选择的 5 分钟安排。"))
        let calls = await spy.calls
        XCTAssertEqual(calls.map(\.draft.minutes), [3, 5])
        for text in ["第 42 页图 3", "有 10 条", "回来听 3 分钟课程", "稍后想听 3 分钟课程引导",
                     "不是三分钟", "只剩 1.5 分钟", "想歇 -1 分钟"] {
            XCTAssertNil(PreviewAssistant.requestedDuration(in: text).value, text)
        }
        XCTAssertEqual(PreviewAssistant.requestedDuration(in: "想歇三十分钟"), .minutes(30))
    }

    @MainActor
    func testOutOfRangeOrFractionalTimeCannotReuseTheDefault() async throws {
        let spy = RecordingCloud()
        for limit in ["0", "31", "-1", "1.5", "负三", "三点五"] {
            let model = RestViewModel(store: store, cloud: spy)
            let note = "只剩 \(limit) 分钟。"
            model.editNote(note)
            model.requestDeepSeek()
            XCTAssertNil(model.consent, note)
            XCTAssertNil(model.draft.minutes, note)
            model.start()
            model.start(timerOnly: true)
            XCTAssertNil(model.session, note)
            XCTAssertThrowsError(try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: sample, correction: note)))
        }
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testOversizedCorrectionStaysEditableAndNeverUsesAnOldDurationSilently() async throws {
        let spy = RecordingCloud()
        let text = "只剩一分钟，也不能出去了。" + String(repeating: "字", count: 2800)
        for online in [true, false] {
            let model = RestViewModel(store: store, cloud: spy)
            model.draft = sample
            if online {
                try await submitDraft(model)
            } else {
                model.previewMode = .local
                model.suggest()
                try await settle(model)
            }
            model.editCard(readingCard)
            XCTAssertFalse(model.correct(text))
            XCTAssertNil(model.consent?.id)
            XCTAssertFalse(model.preparing)
            XCTAssertTrue(model.previewNotice?.contains("太长") == true)
            XCTAssertEqual(model.conditions.minutes, 5)
            XCTAssertEqual(model.plan, .walk)
            XCTAssertEqual(model.returnCard, readingCard)
            guard model.consent == nil, !model.preparing else { continue }

            model.correct("只剩一分钟，也不能出去了。")
            if online { model.stayLocal(try XCTUnwrap(model.consent?.id)) }
            try await settle(model)
            XCTAssertEqual(model.conditions.minutes, 1)
            XCTAssertFalse(model.conditions.canLeave)
            XCTAssertEqual(model.returnCard, readingCard)
            XCTAssertNil(model.previewNotice)
        }
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    @MainActor
    func testTwoMinuteCorrectionCanStartLocallyWithoutSendingIt() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        try await submitDraft(model)
        model.editCard(readingCard)
        model.correct("只剩两分钟，不能离座。")
        let consent = try XCTUnwrap(model.consent)
        XCTAssertFalse(consent.requiresReselection)
        XCTAssertNoThrow(try DeepSeekAssistant.makeRequest(consent.request))
        model.stayLocal(consent.id)
        XCTAssertEqual(model.conditions.minutes, 2)
        XCTAssertFalse(model.draft.canLeave)
        XCTAssertTrue(model.draft.movementChosen)
        model.start()
        XCTAssertEqual(model.session?.minutes, 2)
        XCTAssertEqual(model.session?.plan, .quiet)
        model.finishEarly()
        XCTAssertEqual(model.session?.note, sample.note)
        XCTAssertEqual(model.returnCard, readingCard)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    @MainActor
    func testAllDurationsUseOneConsentAndExactTimeIncludingShortenedCorrections() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        let text = "眼睛酸，坐久了，电脑需要照看。回来核对表格。"
        for minutes in 1...30 {
            model.chooseMinutes(minutes)
            model.editNote(text)
            model.requestDeepSeek()
            let first = try XCTUnwrap(model.consent)
            XCTAssertEqual(first.request.draft.minutes, minutes)
            model.sendOnce(first.id)
            model.sendOnce(first.id)
            try await settle(model)
            XCTAssertTrue(model.usingDeepSeek)
            XCTAssertTrue(model.routine.isValid(for: minutes))
            XCTAssertFalse(model.conditions.canLeave || model.conditions.wantsGuide)
            XCTAssertEqual(model.returnCard?.nextAction, "核对表格")
            model.editCard(readingCard)
            model.correct("只剩两分钟，不能离座。")
            let cancelled = try XCTUnwrap(model.consent)
            model.dismissConsent()
            model.sendOnce(cancelled.id)
            XCTAssertEqual(model.conditions.minutes, minutes)
            model.correct("只剩两分钟，不能离座。")
            let correction = try XCTUnwrap(model.consent)
            XCTAssertFalse(correction.requiresReselection)
            model.sendOnce(correction.id)
            try await settle(model)
            XCTAssertTrue(model.usingDeepSeek)
            XCTAssertEqual(model.routine.steps.map(\.seconds), [60, 60])
            XCTAssertFalse(model.conditions.canLeave)
            completeRest(model, plan: .ease, minutes: 2, note: text, card: readingCard)
        }
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 60)
        XCTAssertEqual(calls.filter { $0.correction == nil }.compactMap(\.draft.minutes), Array(1...30))
    }

    @MainActor
    func testPartialAIChoiceKeepsBothVerifiedNeedsWithoutLosingCardOrOverridingVeto() async throws {
        for (minutes, activity) in [(10, RestPlan.view), (15, .ease)] {
            let partial = RestRoutine(steps: [
                RestStep(plan: activity, seconds: 60), RestStep(plan: .quiet, seconds: (minutes - 1) * 60)
            ])
            let card = ReturnCard(nextAction: "核对表格")
            let reply = AssistanceReply(plans: [activity], card: card, movement: .stay, schedule: partial)
            let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
            model.chooseMinutes(minutes)
            model.editNote("坐久了，眼睛有点酸，不能离座。回来核对表格。")
            try await submitDraft(model)
            XCTAssertTrue(model.usingDeepSeek)
            XCTAssertEqual(model.routine.steps.map(\.plan), [.ease, .view, .quiet])
            XCTAssertEqual(model.routine.steps.map(\.seconds), [120, 180, (minutes - 5) * 60])
            XCTAssertFalse(model.conditions.canLeave)
            XCTAssertEqual(model.returnCard, card)
            model.excludeDistantView()
            XCTAssertFalse(model.routine.hasView)
            XCTAssertTrue(model.routine.isValid(for: minutes))
        }
    }

    @MainActor
    func testUnsentEyeSelectionOutranksGenericQuietSchedule() async throws {
        for minutes in [1, 15] {
            let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "核对表格"),
                                        schedule: .single(.quiet, minutes: minutes))
            let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
            model.chooseMinutes(minutes)
            model.toggleFeeling(.eyes)
            if minutes == 1 { model.toggleFeeling(.stiff) }
            model.editNote("回来核对表格。")
            try await submitDraft(model)
            XCTAssertTrue(model.usingDeepSeek)
            XCTAssertEqual(model.plan, .view)
            XCTAssertEqual(model.routine.steps.map(\.seconds), minutes == 1 ? [60] : [180, 720])
            XCTAssertEqual(model.returnCard?.nextAction, "核对表格")
        }
    }

    @MainActor
    func testVerifiedAIAllocationSurvivesRestoreAndLocalEditsInvalidateIt() async throws {
        let split = RestRoutine(steps: [
            RestStep(plan: .ease, seconds: 60), RestStep(plan: .view, seconds: 120),
            RestStep(plan: .quiet, seconds: 720)
        ])
        let reply = AssistanceReply(plans: [.ease, .quiet], card: ReturnCard(nextAction: "核对表格"),
                                    need: .stiff, schedule: split)
        let model = RestViewModel(store: store, cloud: FixedResult(reply: reply))
        let text = "眼睛酸，坐久了。回来核对表格。"
        for refine in [false, true] {
            model.chooseMinutes(15)
            model.editNote(text)
            try await submitDraft(model)
            XCTAssertEqual(model.routine, split)
            model.editCard(readingCard)
            if refine {
                model.excludeDistantView()
                XCTAssertFalse(model.routine.hasView)
                XCTAssertEqual(model.routine.steps.map(\.seconds), [120, 780])
            }
            let expected = model.routine
            model.start()
            let reopened = RestViewModel(store: store)
            XCTAssertEqual(reopened.session?.routine, expected)
            XCTAssertEqual(reopened.returnCard, readingCard)
            model.finishEarly()
            model.leave()
        }
    }

    @MainActor
    func testInvalidScheduleOrFailureKeepsCorrectedMinutesAndManualCard() async throws {
        let wrong = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段"),
                                    movement: .stay, minutes: 23, schedule: .single(.quiet, minutes: 5))
        let failures: [Result<AssistanceReply, Error>] = [.success(wrong), .failure(URLError(.timedOut))]
        for result in failures {
            let spy = RecordingCloud(correction: result)
            let model = RestViewModel(store: store, cloud: spy)
            model.draft = sample
            try await submitDraft(model)
            model.editCard(readingCard)
            model.correct("只剩二十三分钟，电脑需要照看。")
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            XCTAssertFalse(model.isPreview)
            XCTAssertFalse(model.draft.canLeave)
            XCTAssertEqual(model.routine, .single(.quiet, minutes: 23))
            XCTAssertNotNil(model.previewNotice)
            completeRest(model, minutes: 23, note: sample.note, card: readingCard)
            let calls = await spy.calls
            XCTAssertEqual(calls.count, 2)
        }
    }

    @MainActor
    func testUnmappedFeelingsStayLocalOnInitialAndCorrectedRequests() async throws {
        for selection: [RestFeeling] in [[.eyes], [.eyes, .stiff], [.quiet, .sleepy]] {
            let spy = RecordingCloud()
            let model = RestViewModel(store: store, cloud: spy)
            model.setPersonalization(true)
            model.draft = sample
            selection.forEach(model.toggleFeeling)
            try await submitDraft(model)
            if selection.contains(.quiet) {
                XCTAssertEqual(model.plan, .quiet)
                XCTAssertFalse(model.conditions.offers.contains(.walk))
            }
            model.editCard(readingCard)
            model.correct("只剩三分钟。")
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            let calls = await spy.calls
            XCTAssertEqual(calls.count, 2)
            for call in calls {
                let data = try XCTUnwrap(DeepSeekAssistant.makeRequest(call).httpBody)
                let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertNil(body["need"])
                XCTAssertEqual(body["note"] as? String, sample.note)
                XCTAssertTrue(Set(body.keys).isSubset(of: ["note", "minutes", "scene", "movement", "sound", "correction"]))
            }
            model.start()
            XCTAssertNil(model.session?.need)
            model.finishEarly()
            model.rate(.better)
            model.leave()
            XCTAssertEqual(model.historyCount, 0)
        }
    }

    @MainActor
    func testLocalDefaultDismissalRefusalAndTimerMakeNoCalls() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        model.draft.minutes = 3
        model.requestDeepSeek()
        XCTAssertNil(model.consent)
        model.draft = sample
        model.suggest()
        XCTAssertFalse(model.preparing)
        XCTAssertEqual(model.plan, .quiet)
        model.changeConditions()
        model.requestDeepSeek()
        let old = try XCTUnwrap(model.consent)
        model.dismissConsent()
        model.sendOnce(old.id)
        XCTAssertEqual(model.page, .home)
        model.requestDeepSeek()
        let next = try XCTUnwrap(model.consent)
        model.sendOnce(old.id)
        XCTAssertEqual(model.consent?.id, next.id)
        model.stayLocal(next.id)
        model.sendOnce(next.id)
        XCTAssertEqual(model.page, .confirm)
        XCTAssertFalse(model.usingDeepSeek)
        model.start(timerOnly: true)
        XCTAssertEqual(model.session?.note, sample.note)
        XCTAssertEqual(model.session?.plan, .timer)
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testChangingOptionsDeletingOrStartingInvalidatesAnyUnsentApproval() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        model.requestDeepSeek()
        let id = try XCTUnwrap(model.consent?.id)
        model.draft.minutes = 1
        model.sendOnce(id)
        XCTAssertNil(model.consent)
        model.requestDeepSeek()
        let next = try XCTUnwrap(model.consent?.id)
        model.editNote("")
        model.sendOnce(next)
        XCTAssertNil(model.consent)
        model.draft = sample
        model.requestDeepSeek()
        let last = try XCTUnwrap(model.consent?.id)
        model.start(timerOnly: true)
        model.sendOnce(last)
        XCTAssertNil(model.consent)
        XCTAssertEqual(model.page, .resting)
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testEachCorrectionNeedsFreshConsentAndKeepsManualEdits() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        model.requestDeepSeek()
        let first = try XCTUnwrap(model.consent)
        XCTAssertEqual(first.request.draft, sample)
        model.sendOnce(first.id)
        model.sendOnce(first.id)
        try await settle(model)
        XCTAssertEqual(model.plan, .walk)
        XCTAssertTrue(model.usingDeepSeek)

        let manual = ReturnCard(nextAction: "手动修改的私人内容")
        model.editCard(manual)
        model.correct("先不发。")
        let dismissed = try XCTUnwrap(model.consent)
        model.dismissConsent()
        model.sendOnce(dismissed.id)
        XCTAssertNil(model.lastSentCorrectionID)
        model.correct("只剩一分钟，也不能出去了。")
        let correction = try XCTUnwrap(model.consent)
        XCTAssertEqual(correction.request.correction, "只剩一分钟，也不能出去了。")
        XCTAssertEqual(correction.request.draft.note, sample.note)
        XCTAssertEqual(correction.request.draft.need, .stiff)
        XCTAssertFalse(model.preparing)
        let pendingCalls = await spy.calls
        XCTAssertEqual(pendingCalls.count, 1)
        model.sendOnce(correction.id)
        try await settle(model)
        XCTAssertEqual(model.lastSentCorrectionID, correction.id)
        XCTAssertEqual(model.conditions.minutes, 1)
        XCTAssertEqual(model.plan, .ease)
        XCTAssertFalse(model.conditions.canLeave)
        XCTAssertEqual(model.returnCard, manual)
        model.correct("改成三分钟。")
        model.stayLocal(try XCTUnwrap(model.consent?.id))
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertEqual(model.conditions.minutes, 3)
        model.start()
        XCTAssertEqual(model.session?.card, manual)
        XCTAssertEqual(model.session?.note, sample.note)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
        for call in calls {
            let body = try XCTUnwrap(DeepSeekAssistant.makeRequest(call).httpBody)
            XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("私人内容"))
        }
        XCTAssertFalse(String(decoding: try Data(contentsOf: store.file), as: UTF8.self).contains("也不能出去"))
    }

    @MainActor
    func testCorrectedWalkUsesOnlyLocalAlternativesAndKeepsManualCard() async throws {
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段"),
                                    movement: .stay, minutes: 1, reasonQuote: "也不能出去了")
        let model = RestViewModel(store: store, cloud: RecordingCloud(correction: .success(reply)))
        model.draft = sample
        try await submitDraft(model)
        XCTAssertEqual(model.plan, .walk)
        model.editCard(readingCard)
        model.correct("只剩一分钟，也不能出去了。")
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "preservedManual")
        #endif
        XCTAssertFalse(model.conditions.canLeave)
        XCTAssertFalse(model.conditions.wantsGuide)
        XCTAssertNil(model.reasonQuote)
        for expected in [RestPlan.ease, .quiet, .view] {
            XCTAssertEqual(model.plan, expected)
            XCTAssertEqual(model.returnCard, readingCard)
            model.swap()
        }
        XCTAssertEqual(model.plan, .ease)
        model.start()
        XCTAssertEqual(model.session?.plan, .ease)
        XCTAssertEqual(model.session?.minutes, 1)
        XCTAssertEqual(model.session?.card, readingCard)
        XCTAssertEqual(model.session?.note, sample.note)
        model.finishEarly()
        let restored = RestViewModel(store: store)
        XCTAssertEqual(restored.page, .result)
        XCTAssertEqual(restored.returnCard, readingCard)
        XCTAssertEqual(restored.session?.note, sample.note)
        XCTAssertEqual(restored.session?.minutes, 1)
    }

    @MainActor
    func testActivityVetoOverridesStiffSelectionUntilNoteChanges() async throws {
        let model = RestViewModel(store: store, cloud: RecordingCloud())
        model.draft = RestDraft(minutes: 3, need: .stiff, note: "坐得有点僵，但现在不想活动。")
        try await submitDraft(model)
        XCTAssertEqual(model.conditions.need, .stiff)
        XCTAssertEqual(model.conditions.offers, [.quiet, .view])
        model.correct("改成一分钟。")
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
        XCTAssertEqual(model.plan, .quiet)
        model.swap()
        XCTAssertEqual(model.plan, .view)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)
        model.changeConditions()
        model.editNote("现在想原地舒展。")
        try await submitDraft(model)
        XCTAssertEqual(model.plan, .ease)
        model.editNote("")
        XCTAssertTrue(model.conditions.offers.contains(.ease))
    }

    @MainActor
    func testConfirmedDurationSurvivesOfflineFallbackAndUnsentCorrectionIsDiscarded() async throws {
        for action in ["local", "direct", "failure", "unsupported"] {
            let spy = RecordingCloud(correction: .failure(URLError(.cannotConnectToHost)))
            let model = RestViewModel(store: store, cloud: spy)
            model.draft = sample
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            model.editCard(readingCard)
            model.correct("只剩三分钟")
            model.dismissConsent()
            XCTAssertEqual(model.conditions.minutes, 5)
            model.correct(action == "unsupported" ? "只剩三十一分钟" : "只剩一分钟，也不能出去了。")
            let id = try XCTUnwrap(model.consent?.id)
            if action == "local" { model.stayLocal(id) } else { model.sendOnce(id) }
            if action == "unsupported" {
                XCTAssertEqual(model.page, .home)
                XCTAssertNil(model.draft.minutes)
                let calls = await spy.calls
                XCTAssertEqual(calls.count, 1)
                continue
            }
            if action == "failure" { try await settle(model) }
            model.start()
            XCTAssertEqual(model.session?.plan, .quiet)
            XCTAssertEqual(model.session?.minutes, 1)
            XCTAssertEqual(model.session?.note, sample.note)
            XCTAssertEqual(model.session?.card, readingCard)
            model.finishEarly()
            model.leave()
        }
    }

    @MainActor
    func testInvalidDurationStillRevokesWalkingAfterReselection() async throws {
        try await checkReselection(sample, revoking: .walk, correction: "只剩三十一分钟，也不能出去了。",
                                   offers: [.ease, .quiet, .view])
    }

    @MainActor
    func testRefusalOfActivitySurvivesDurationReselection() async throws {
        try await checkReselection(sample, revoking: .walk, correction: "只剩三十一分钟，不想活动了。",
                                   offers: [.quiet, .view])
    }

    @MainActor
    func testInvalidDurationStillRevokesSoundAfterReselection() async throws {
        let draft = RestDraft(minutes: 5, scene: .dorm, note: "我戴着耳机，想听一段放松引导。刚写好报告标题。")
        try await checkReselection(draft, revoking: .guide, correction: "只剩三十一分钟，别出声。",
                                   offers: [.quiet, .view])
    }

    @MainActor
    private func checkReselection(_ draft: RestDraft, revoking plan: RestPlan, correction: String,
                                  offers: [RestPlan]) async throws {
        let manual = plan == .guide ? ReturnCard(progress: "手改报告标题") : readingCard
        for localOnly in [false, true] {
            let spy = RecordingCloud()
            let model = RestViewModel(store: store, cloud: spy)
            model.draft = draft
            try await submitDraft(model)
            let initial = model.conditions
            XCTAssertEqual(model.plan, plan)
            model.editCard(manual)
            model.correct(correction)
            let cancelled = try XCTUnwrap(model.consent?.id)
            model.dismissConsent()
            model.sendOnce(cancelled)
            XCTAssertEqual(model.page, .confirm)
            XCTAssertEqual(model.conditions, initial)
            XCTAssertEqual(model.plan, plan)
            XCTAssertEqual(model.returnCard, manual)

            model.correct(correction)
            let id = try XCTUnwrap(model.consent?.id)
            if localOnly { model.stayLocal(id) } else { model.sendOnce(id) }
            XCTAssertEqual(model.page, .home)
            XCTAssertNil(model.draft.minutes)
            XCTAssertFalse(model.preparing)
            XCTAssertEqual(model.draft.note, draft.note)
            XCTAssertEqual(model.returnCard, manual)
            model.requestDeepSeek()
            XCTAssertNil(model.consent)
            let calls = await spy.calls
            XCTAssertEqual(calls.count, 1)

            model.draft.minutes = 3
            try await submitDraft(model)
            XCTAssertEqual(model.conditions.minutes, 3)
            XCTAssertEqual(model.conditions.offers, offers)
            for expected in offers {
                XCTAssertEqual(model.plan, expected)
                model.swap()
            }
            let sent = await spy.calls
            XCTAssertEqual(sent.count, 2)
            XCTAssertTrue(sent.allSatisfy { $0.correction == nil })
            let retry = try XCTUnwrap(sent.last)
            let data = try XCTUnwrap(DeepSeekAssistant.makeRequest(retry).httpBody)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertTrue(Set(body.keys).isSubset(of: ["note", "minutes", "scene", "need", "movement", "sound"]))
            XCTAssertEqual(body["note"] as? String, draft.note)
            XCTAssertEqual(body["minutes"] as? Int, 3)
            if plan == .walk {
                XCTAssertEqual(body["movement"] as? String, "stay")
                XCTAssertFalse(model.conditions.canLeave)
            } else {
                XCTAssertEqual(body["sound"] as? String, "silent")
                XCTAssertFalse(model.conditions.wantsGuide)
            }
            completeRest(model, plan: try XCTUnwrap(offers.first), minutes: 3, note: draft.note, card: manual)
        }
    }

    @MainActor
    func testMissingDurationOldDurationAndMissingRestrictionKeepConfirmedLimits() async throws {
        let cases: [(Int?, MovementIntent?, String)] = [
            (nil, .stay, "durationMismatch"), (5, .stay, "durationMismatch"), (1, nil, "movementMismatch")
        ]
        for (minutes, movement, reason) in cases {
            let reply = AssistanceReply(plans: [.ease], card: ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段"),
                                        movement: movement, minutes: minutes)
            try await checkCorrectionFallback(.success(reply), expected: "rejected." + reason)
        }
    }

    @MainActor
    func testCorrectionTimeoutAndWrongProgressPreserveManualCardThroughEnd() async throws {
        let card = ReturnCard(progress: "能出去走两步", nextAction: "接着看教材第 42 页图 3 下面那段")
        let reply = AssistanceReply(plans: [.ease], card: card, movement: .stay, minutes: 1)
        try await checkCorrectionFallback(.success(reply), expected: "rejected.progressMismatch")
        try await checkCorrectionFallback(.failure(DeepSeekAssistant.Failure.relayTimeout), expected: "relayTimeout")
    }

    @MainActor
    private func checkCorrectionFallback(_ result: Result<AssistanceReply, Error>, expected: String) async throws {
        let spy = RecordingCloud(correction: result)
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        try await submitDraft(model)
        model.editCard(readingCard)
        model.correct("只剩一分钟，也不能出去了。")
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, expected)
        #endif
        XCTAssertFalse(model.usingDeepSeek)
        XCTAssertEqual(model.conditions.minutes, 1)
        XCTAssertFalse(model.conditions.canLeave)
        XCTAssertTrue(model.conditions.movementChosen)
        XCTAssertFalse(model.conditions.wantsGuide)
        completeRest(model, minutes: 1, note: sample.note, card: readingCard)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
    }

    // V06 starts with a reviewed card. Calling editCard here would exercise
    // the separate manual-override path and hide a lost automatic card.
    @MainActor
    private func prepareLoginCorrection(_ model: RestViewModel) async throws -> UUID {
        model.draft = RestDraft(minutes: 5, scene: .library, note: loginNote)
        try await submitDraft(model)
        XCTAssertEqual(model.routine, .shouldersAndEyes)
        XCTAssertEqual(model.returnCard, loginCard)
        XCTAssertNil(try store.read().session)
        model.correct("我不想动了，只想安静坐着")
        return try XCTUnwrap(model.consent?.id)
    }

    @MainActor
    private func checkLoginRest(_ model: RestViewModel, plan: RestPlan = .quiet) throws {
        XCTAssertFalse(model.preparing || model.isPreview)
        XCTAssertEqual(model.returnCard, loginCard)
        if model.page == .confirm {
            XCTAssertEqual(model.routine, .single(.quiet, minutes: 5))
            XCTAssertFalse(model.conditions.wantsGuide || model.conditions.canLeave)
            XCTAssertFalse(model.canSwap)
            model.start()
        }
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.session?.plan, plan)
        XCTAssertEqual(model.session?.minutes, 5)
        XCTAssertEqual(model.session?.note, loginNote)
        XCTAssertEqual(model.session?.card, loginCard)
        XCTAssertEqual(model.session?.allowsAmbientSound, false)
        let reopened = RestViewModel(store: store)
        XCTAssertEqual(reopened.session, model.session)
        reopened.finishEarly()
        XCTAssertEqual(reopened.page, .result)
        XCTAssertEqual(reopened.returnCard, loginCard)
        XCTAssertEqual(RestViewModel(store: store).returnCard, loginCard)
        reopened.leave()
        XCTAssertNil(try store.read().session)
    }

    @MainActor
    func testVerifiedCardSurvivesRejectedOrFailedCorrectionThroughRelaunch() async throws {
        let conflict = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "错误的新任务"),
                                       need: .quiet, movement: .stay, wantsGuide: true)
        let missing = AssistanceReply(plans: [.quiet], card: loginCard, need: .quiet, movement: .stay)
        let cases: [(Result<AssistanceReply, Error>, String)] = [
            (.success(conflict), "rejected.soundMismatch"),
            (.success(missing), "rejected.soundMismatch"),
            (.failure(DeepSeekAssistant.Failure.relayTimeout), "relayTimeout"),
            (.failure(DeepSeekAssistant.Failure.unavailable), "relayFailure"),
            (.failure(URLError(.cannotConnectToHost)), "transportFailure")
        ]
        for (result, code) in cases {
            let spy = RecordingCloud(correction: result)
            let model = RestViewModel(store: store, cloud: spy)
            let id = try await prepareLoginCorrection(model)
            model.sendOnce(id)
            try await settle(model)
            #if DEBUG
            XCTAssertEqual(model.lastReviewCode, code)
            #endif
            XCTAssertEqual(model.page, .confirm)
            let notice = try XCTUnwrap(model.previewNotice)
            XCTAssertFalse(notice.contains("Mac"))
            if code != "relayTimeout" { XCTAssertTrue(notice.contains("学习记录已保留")) }
            let calls = await spy.calls
            XCTAssertEqual(calls.count, 2)
            try checkLoginRest(model)
        }
    }

    @MainActor
    func testVerifiedCardSurvivesLocalChoiceSkipTimeoutAndDirectStartDuringCorrection() async throws {
        enum Action: CaseIterable { case local, skip, timeout, start, timer }
        for action in Action.allCases {
            let spy = RecordingCloud()
            let timeout: Duration = action == .timeout ? .milliseconds(250) : .seconds(3)
            let model = RestViewModel(store: store, cloud: spy, timeout: timeout)
            let id = try await prepareLoginCorrection(model)
            if action != .local {
                await spy.pauseNextCall()
                model.sendOnce(id)
                try await spy.waitUntilPaused()
                XCTAssertEqual(model.returnCard, loginCard)
            }
            switch action {
            case .local:
                model.stayLocal(id)
                model.sendOnce(id)
            case .skip: model.keepOriginal()
            case .timeout: try await settle(model)
            case .start, .timer: model.start(timerOnly: action == .timer)
            }
            XCTAssertEqual(model.page, action == .start || action == .timer ? .resting : .confirm)
            if action != .local {
                let active = model.session
                await spy.finish()
                try await Task.sleep(for: .milliseconds(20))
                XCTAssertEqual(model.session, active)
                #if DEBUG
                XCTAssertEqual(model.lastReviewCode, action == .timeout ? "clientDeadline" : nil)
                #endif
            }
            let calls = await spy.calls
            XCTAssertEqual(calls.count, action == .local ? 1 : 2)
            try checkLoginRest(model, plan: action == .timer ? .timer : .quiet)
        }
    }

    @MainActor
    func testVerifiedCardFollowsLocalPlanUntilNotePurposeChanges() async throws {
        let model = RestViewModel(store: store, cloud: RecordingCloud())
        _ = try await prepareLoginCorrection(model)
        model.dismissConsent()
        model.keepOriginal()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertEqual(model.returnCard, loginCard)
        model.changeConditions()
        model.chooseMinutes(10)
        XCTAssertEqual(model.returnCard, loginCard)
        model.setPersonalNote(true)
        XCTAssertNil(model.returnCard)
        model.setPersonalNote(false)
        XCTAssertNil(model.returnCard)
        XCTAssertEqual(model.draft.note, loginNote)

        // Manually clearing the card after a fallback must not leave a
        // stale "card retained" notice or restore it on another review.
        let retry = RestViewModel(store: store, cloud: RecordingCloud(correction: .failure(URLError(.notConnectedToInternet))))
        let id = try await prepareLoginCorrection(retry)
        retry.sendOnce(id)
        try await settle(retry)
        XCTAssertTrue(try XCTUnwrap(retry.previewNotice).contains("学习记录已保留"))
        retry.editCard(ReturnCard())
        XCTAssertNil(retry.previewNotice)
        retry.changeConditions()
        try await submitDraft(retry)
        XCTAssertNil(retry.returnCard)
        XCTAssertEqual(retry.draft.note, loginNote)
    }

    @MainActor
    func testVerifiedCardCannotReturnAfterDeletingOrReplacingNoteDuringCorrection() async throws {
        for replacement in ["", "回来检查目录。"] {
            let spy = RecordingCloud()
            let model = RestViewModel(store: store, cloud: spy)
            let id = try await prepareLoginCorrection(model)
            await spy.pauseNextCall()
            model.sendOnce(id)
            try await spy.waitUntilPaused()
            model.editNote(replacement)
            XCTAssertFalse(model.preparing)
            XCTAssertNil(model.returnCard)
            await spy.finish()
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertFalse(model.isPreview)
            XCTAssertNil(model.returnCard)
            model.start()
            XCTAssertEqual(model.session?.note, replacement)
            XCTAssertNil(try store.read().session?.card)
            model.finishEarly()
            XCTAssertNil(model.returnCard)
            model.leave()
        }
    }

    @MainActor
    func testSkippingCorrectionKeepsBothManualFieldsAndSilenceDespiteLateSuccess() async throws {
        let note = "我戴着耳机，想听一段放松引导。刚写好报告标题。"
        let correction = "只剩三分钟，别出声。"
        let manual = ReturnCard(progress: "已定下题目", nextAction: "先写摘要")
        let late = AssistanceReply(plans: [.view], card: ReturnCard(progress: "刚写好报告标题"),
                                   wantsGuide: false, minutes: 3)
        let spy = RecordingCloud(correction: .success(late))
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = RestDraft(minutes: 5, scene: .dorm, note: note)
        try await submitDraft(model)
        XCTAssertEqual(model.plan, .guide)
        model.editCard(manual)
        model.correct(correction)
        let consent = try XCTUnwrap(model.consent)
        // A valid, different recommendation would be accepted if the request were still active.
        XCTAssertEqual(try CheckedSuggestion(validating: consent.request, reply: late, online: true).first, .view)
        await spy.pauseNextCall()
        model.sendOnce(consent.id)
        try await spy.waitUntilPaused()
        model.keepOriginal()
        XCTAssertFalse(model.preparing)
        XCTAssertEqual(model.returnCard, manual)
        model.sendOnce(consent.id)
        await spy.finish()
        try await Task.sleep(for: .milliseconds(20))

        XCTAssertFalse(model.usingDeepSeek)
        XCTAssertTrue(model.conditions.soundChosen)
        XCTAssertFalse(model.conditions.wantsGuide)
        XCTAssertEqual(model.conditions.minutes, 3)
        XCTAssertFalse(model.canSwap)
        #if DEBUG
        XCTAssertNil(model.lastReviewCode)
        #endif
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
        let sent = try XCTUnwrap(calls.last)
        let body = try XCTUnwrap(DeepSeekAssistant.makeRequest(sent).httpBody)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["note", "scene", "minutes", "movement", "sound", "correction"])
        XCTAssertEqual(payload["note"] as? String, note)
        XCTAssertEqual(payload["correction"] as? String, correction)
        completeRest(model, minutes: 3, note: note, card: manual)
    }

    @MainActor
    func testDelayedCorrectionCannotReplaceTheNextBreak() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        try await submitDraft(model)
        model.editCard(readingCard)
        model.correct("只剩一分钟，也不能出去了。")
        await spy.pauseNextCall()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await spy.waitUntilPaused()
        XCTAssertTrue(model.preparing)
        model.start()
        XCTAssertEqual(model.session?.minutes, 1)
        XCTAssertEqual(model.session?.plan, .quiet)
        XCTAssertEqual(model.session?.card, readingCard)
        model.finishEarly()
        XCTAssertEqual(model.session?.note, sample.note)
        XCTAssertEqual(model.returnCard, readingCard)
        model.leave()

        let next = RestDraft(minutes: 3, note: "回来先检查请求。")
        model.draft = next
        model.start(timerOnly: true)
        let current = model.session
        await spy.finish()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.session, current)
        XCTAssertEqual(model.session?.note, next.note)
        XCTAssertNil(model.returnCard)
        XCTAssertFalse(model.usingDeepSeek)
        XCTAssertEqual(try store.read().session, current)
    }

    @MainActor
    func testLateReplyCannotUndoLocalActionsOrTimeout() async throws {
        enum Action: CaseIterable { case skip, delete, change, start, timer, timeout }
        for action in Action.allCases {
            let spy = RecordingCloud(pause: true)
            let timeout: Duration = action == .timeout ? .milliseconds(200) : .seconds(3)
            let model = RestViewModel(store: store, cloud: spy, timeout: timeout)
            model.draft = sample
            model.requestDeepSeek()
            let id = try XCTUnwrap(model.consent?.id)
            model.sendOnce(id)
            try await spy.waitUntilPaused()
            XCTAssertEqual(model.localWhileWaiting?.steps.map(\.plan), [.ease, .quiet])
            model.sendOnce(id)
            switch action {
            case .skip: model.keepOriginal()
            case .delete: model.editNote("")
            case .change:
                model.changeConditions()
                model.draft.minutes = 1
                model.suggest()
            case .start, .timer: model.start(timerOnly: action == .timer)
            case .timeout:
                try await settle(model)
                XCTAssertNotNil(model.previewNotice)
            }
            await spy.finish()
            try await Task.sleep(for: .milliseconds(20))
            let calls = await spy.calls
            XCTAssertEqual(calls.count, 1)
            #if DEBUG
            XCTAssertEqual(model.lastReviewCode, action == .timeout ? "clientDeadline" : nil)
            #endif
            XCTAssertFalse(model.preparing)
            XCTAssertFalse(model.usingDeepSeek)
            XCTAssertNil(model.returnCard)
            XCTAssertNil(model.localWhileWaiting)
            XCTAssertEqual(model.plan, action == .change || action == .delete ? .quiet : .ease, "\(action)")
            if action == .start || action == .timer {
                XCTAssertEqual(model.page, .resting)
                XCTAssertEqual(model.session?.plan, action == .timer ? .timer : .ease)
                XCTAssertEqual(model.session?.note, sample.note)
                model.finishEarly()
                model.leave()
            } else {
                XCTAssertEqual(model.page, .confirm)
                XCTAssertEqual(model.conditions.minutes, action == .change ? 1 : 5)
                XCTAssertEqual(model.draft.note, action == .delete ? "" : sample.note)
                if action == .timeout { completeRest(model, plan: .ease, minutes: 5, note: sample.note) }
            }
        }
    }

    func testOnlineReviewLeavesRoomForRenderingWithoutExtendingShortTimeouts() {
        XCTAssertEqual(RestViewModel.analysisBudget(.seconds(3), online: true), .milliseconds(2900))
        XCTAssertEqual(RestViewModel.analysisBudget(.seconds(3), online: false), .seconds(3))
        XCTAssertEqual(RestViewModel.analysisBudget(.milliseconds(50), online: true), .milliseconds(50))
        XCTAssertEqual(RestViewModel.analysisBudget(.zero, online: true), .zero)
        XCTAssertEqual(RestViewModel.analysisBudget(.seconds(20), online: true, direct: true), .seconds(8))
        XCTAssertEqual(RestViewModel.analysisBudget(.seconds(4), online: true, direct: true), .seconds(4))
    }

    @MainActor
    func testExpiredBudgetDoesNotStartTransport() async throws {
        let spy = RecordingCloud()
        let model = RestViewModel(store: store, cloud: spy, timeout: .zero)
        model.draft = sample
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        let calls = await spy.calls
        XCTAssertTrue(calls.isEmpty)
        #if DEBUG
        XCTAssertEqual(model.lastReviewCode, "clientDeadline")
        #endif
        completeRest(model, plan: .ease, minutes: 5, note: sample.note)
    }

    @MainActor
    func testForegroundRefreshDuringWaitDoesNotRestartTheRequest() async throws {
        let spy = RecordingCloud(pause: true)
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await spy.waitUntilPaused()
        model.refresh()
        XCTAssertTrue(model.preparing)
        await spy.finish()
        try await settle(model)
        XCTAssertTrue(model.usingDeepSeek)
        XCTAssertEqual(model.plan, .walk)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    @MainActor
    func testDirectFailureKeepsTheWaitingPlanEvenWhenSkipAndTimeoutOverlap() async throws {
        let note = "我坐太久了，休息十分钟吧。"
        let service = TongjiAssistant(loadKey: { throw TongjiKey.Failure.empty }) { _ in
            XCTFail("No network access for an empty document")
            throw URLError(.unknown)
        }
        let model = RestViewModel(store: store, cloud: service)
        model.draft = RestDraft(minutes: 10, note: note)
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        let local = try XCTUnwrap(model.localWhileWaiting)
        XCTAssertEqual(local.steps.map(\.seconds), [120, 480])
        try await settle(model)
        XCTAssertTrue(model.isLocalRecommendation)
        XCTAssertTrue(model.previewNotice?.contains("api.md 是空的") == true)
        model.keepOriginal()
        XCTAssertEqual(model.routine, local)
        model.start()
        XCTAssertEqual(model.session?.routine, local)
        XCTAssertEqual(model.session?.note, note)
        XCTAssertNil(model.session?.card)
    }

    @MainActor
    func testUnavailableServerFallsBackWithNoRetry() async throws {
        let spy = RecordingCloud(unavailable: true)
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        let notice = try XCTUnwrap(model.previewNotice)
        XCTAssertTrue(notice.contains("手动记录学习进度"))
        XCTAssertFalse(notice.contains("Mac"))
        XCTAssertFalse(model.usingDeepSeek)
        model.refresh()
        completeRest(model, plan: .ease, minutes: 5, note: sample.note)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    func testCloudCanClassifyNewWordingWithoutInventingAnAnswerOrRemovingNegation() throws {
        let draft = RestDraft(minutes: 3, note: "头有点发沉。还没跑通第 17 组实验，稍后重试第 17 组。")
        let request = AssistanceRequest(draft: draft)
        XCTAssertNil(PreviewAssistant().interpret(request).card)
        var reply = AssistanceReply(plans: [.view, .quiet],
                                    card: ReturnCard(progress: "还没跑通第 17 组实验", nextAction: "稍后重试第 17 组"),
                                    need: .tired, reasonQuote: "头有点发沉")
        let checked = try XCTUnwrap(CheckedSuggestion(request: request, reply: reply, online: true))
        XCTAssertEqual(checked.first, .view)
        XCTAssertEqual(checked.conditions.need, .tired)
        XCTAssertEqual(checked.reasonQuote, reply.reasonQuote)
        for progress in ["跑通第 17 组实验", "还没跑通第 1", "还没跑通第 18 组实验"] {
            reply.card = ReturnCard(progress: progress)
            XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
        }
        reply.card = ReturnCard()
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
        let question = AssistanceRequest(draft: RestDraft(minutes: 1, note: "结果有几条？"))
        for answer in ["结果有几条？", "结果有 5 条"] {
            let invalid = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: answer))
            XCTAssertNil(CheckedSuggestion(request: question, reply: invalid, online: true))
        }
    }

    func testInventedPermissionsTruncatedReasonAndLostActionAreNeverAccepted() {
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: "我有耳机。还没看接口，回来先检查请求。"))
        var reply = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: "还没看接口", nextAction: "先检查请求"),
                                    reasonQuote: "有耳机")
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true)?.reasonQuote)
        reply.wantsGuide = true
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
        reply.wantsGuide = nil
        reply.movement = .walk
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
        reply.movement = nil
        reply.card = ReturnCard(progress: "还没看接口")
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
        reply.card = ReturnCard(progress: "先检查请求", nextAction: "还没看接口")
        XCTAssertNil(CheckedSuggestion(request: request, reply: reply, online: true))
    }
}

private struct FixedResult: RestAssistant {
    private let result: Result<AssistanceReply, Error>
    init(reply: AssistanceReply) { result = .success(reply) }
    init(error: Error) { result = .failure(error) }
    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        try result.get()
    }
}

/// Explicit test double. It never creates a network session or consumes a key.
private actor RecordingCloud: RestAssistant {
    private(set) var calls = [AssistanceRequest]()
    private var pause: Bool
    private let unavailable: Bool
    private let correction: Result<AssistanceReply, Error>?
    private var pending: CheckedContinuation<Void, Never>?

    init(pause: Bool = false, unavailable: Bool = false, correction: Result<AssistanceReply, Error>? = nil) {
        self.pause = pause
        self.unavailable = unavailable
        self.correction = correction
    }

    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        calls.append(request)
        if unavailable { throw URLError(.cannotConnectToHost) }
        if pause {
            pause = false
            await withCheckedContinuation { pending = $0 }
        }
        if request.correction != nil, let correction { return try correction.get() }
        return PreviewAssistant().interpret(request)
    }

    func pauseNextCall() { pause = true }

    func waitUntilPaused() async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(1))
        while pending == nil && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertNotNil(pending)
    }

    func finish() {
        pending?.resume()
        pending = nil
    }
}
