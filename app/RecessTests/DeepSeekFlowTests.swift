import Foundation
import XCTest
@testable import Recess

final class DeepSeekFlowTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("test.json")) }
    private let sample = RestDraft(minutes: 5, scene: .classroom,
                                   note: "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。")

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
            #endif
            XCTAssertFalse(model.usingDeepSeek)
            XCTAssertNotNil(model.previewNotice)
            XCTAssertNil(model.returnCard)
            XCTAssertEqual(model.draft.note, note)
            XCTAssertEqual(model.plan, .quiet)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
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
    func testConfirmedDurationSurvivesOfflineFallbackAndUnsentCorrectionIsDiscarded() async throws {
        for action in ["local", "direct", "failure", "unsupported"] {
            let spy = RecordingCloud(failOnCorrection: true)
            let model = RestViewModel(store: store, cloud: spy)
            model.draft = sample
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await settle(model)
            model.correct("只剩三分钟")
            model.dismissConsent()
            XCTAssertEqual(model.conditions.minutes, 5)
            model.correct(action == "unsupported" ? "只剩两分钟" : "只剩一分钟，也不能出去了。")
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
            model.finishEarly()
            model.leave()
        }
    }

    @MainActor
    func testLateReplyCannotRestoreDeletedTextOrOverrideDirectStartOrTimeout() async throws {
        for action in ["delete", "start", "timeout"] {
            let spy = RecordingCloud(pause: true)
            let model = RestViewModel(store: store, cloud: spy, timeout: .milliseconds(200))
            model.draft = sample
            model.requestDeepSeek()
            model.sendOnce(try XCTUnwrap(model.consent?.id))
            try await spy.waitUntilPaused()
            switch action {
            case "delete": model.editNote("")
            case "start": model.start()
            default:
                try await settle(model)
                XCTAssertNotNil(model.previewNotice)
            }
            await spy.finish()
            try await Task.sleep(for: .milliseconds(20))
            #if DEBUG
            XCTAssertEqual(model.lastReviewCode, action == "timeout" ? "clientDeadline" : nil)
            #endif
            XCTAssertFalse(model.preparing)
            XCTAssertFalse(model.usingDeepSeek)
            XCTAssertNil(model.returnCard)
            XCTAssertEqual(model.plan, .quiet)
            if action == "start" {
                XCTAssertEqual(model.session?.plan, .quiet)
                XCTAssertEqual(model.session?.note, sample.note)
                model.finishEarly()
                model.leave()
            } else {
                XCTAssertEqual(model.draft.note, action == "delete" ? "" : sample.note)
            }
        }
    }

    @MainActor
    func testUnavailableServerFallsBackWithNoRetry() async throws {
        let spy = RecordingCloud(unavailable: true)
        let model = RestViewModel(store: store, cloud: spy)
        model.draft = sample
        model.requestDeepSeek()
        model.sendOnce(try XCTUnwrap(model.consent?.id))
        try await settle(model)
        XCTAssertNotNil(model.previewNotice)
        XCTAssertFalse(model.usingDeepSeek)
        model.refresh()
        model.start()
        XCTAssertEqual(model.session?.note, sample.note)
        XCTAssertEqual(model.session?.plan, .quiet)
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
    private let pause: Bool
    private let unavailable: Bool
    private let failOnCorrection: Bool
    private var pending: CheckedContinuation<Void, Never>?

    init(pause: Bool = false, unavailable: Bool = false, failOnCorrection: Bool = false) {
        self.pause = pause
        self.unavailable = unavailable
        self.failOnCorrection = failOnCorrection
    }

    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        calls.append(request)
        if unavailable || (failOnCorrection && request.correction != nil) { throw URLError(.cannotConnectToHost) }
        if pause { await withCheckedContinuation { pending = $0 } }
        return PreviewAssistant().interpret(request)
    }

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
