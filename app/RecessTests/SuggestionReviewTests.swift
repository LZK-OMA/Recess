import XCTest
@testable import Recess

final class SuggestionReviewTests: XCTestCase {
    private let draft = RestDraft(minutes: 5, scene: .classroom, need: .stiff,
                                  canLeave: true, wantsWalk: true,
                                  note: "坐久了有点僵，能出去走两步。回来核对第 12 题。",
                                  movementChosen: true, soundChosen: true)
    private let card = ReturnCard(nextAction: "核对第 12 题")

    func testCorrectionAllowsOnlyUnchangedContextAlongsideVerifiedChanges() throws {
        let request = AssistanceRequest(draft: draft, correction: "只剩一分钟，也不能出去了。")
        var reply = AssistanceReply(plans: [.ease], card: card, need: .stiff,
                                    movement: .stay, wantsGuide: false, minutes: 1)
        let result = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(result.conditions.minutes, 1)
        XCTAssertFalse(result.conditions.canLeave)
        XCTAssertFalse(result.conditions.wantsGuide)
        XCTAssertEqual(result.conditions.need, .stiff)
        XCTAssertEqual(result.first, .ease)
        reply.minutes = 5
        assertRejected(.durationMismatch, request, reply)
        reply.minutes = 1
        reply.movement = nil
        assertRejected(.movementMismatch, request, reply)
        reply.movement = .stay
        reply.wantsGuide = true
        assertRejected(.soundMismatch, request, reply)
        reply.wantsGuide = false
        reply.need = .mood
        assertRejected(.needMismatch, request, reply)
    }

    func testEchoCannotBecomeAChangeOrHideExplicitTimeConflict() throws {
        let request = AssistanceRequest(draft: draft, correction: "还是刚才那个吧")
        let echo = AssistanceReply(plans: [.quiet], card: card, need: .stiff, minutes: 5)
        XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: echo, online: true)) {
            guard case CorrectionIssue.noChanges = $0 else { return XCTFail("Expected no change") }
        }
        var selected = draft
        selected.note = "只剩三分钟。回来核对第 12 题。"
        let initial = AssistanceRequest(draft: selected)
        assertRejected(.durationMismatch, initial, echo)
        var matched = echo
        matched.minutes = 3
        let result = try CheckedSuggestion(validating: initial, reply: matched, online: true)
        XCTAssertEqual(result.conditions.minutes, 5)
        XCTAssertFalse(result.differences.isEmpty)
    }

    func testFailureCodesSeparateMissingUnknownAndUnsafeEvidence() {
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: "还没看接口，回来先检查请求。"))
        let original = ReturnCard(progress: "还没看接口", nextAction: "先检查请求")
        assertRejected(.missingCard, request, AssistanceReply(plans: [.quiet]))
        assertRejected(.emptyCard, request, AssistanceReply(plans: [.quiet], card: ReturnCard()))
        assertRejected(.progressMismatch, request, AssistanceReply(
            plans: [.quiet], card: ReturnCard(progress: "看接口", nextAction: "先检查请求")))
        assertRejected(.actionMismatch, request, AssistanceReply(
            plans: [.quiet], card: ReturnCard(progress: "还没看接口", nextAction: "先检查")))
        assertRejected(.movementMismatch, request, AssistanceReply(plans: [.walk], card: original, movement: .walk))
        assertRejected(.soundMismatch, request, AssistanceReply(plans: [.guide], card: original, wantsGuide: true))
        assertRejected(.noFeasiblePlan, request, AssistanceReply(plans: [.walk], card: original))
        assertRejected(.invalidPlans, request, AssistanceReply(plans: [.timer], card: original))
        let restricted = AssistanceRequest(draft: RestDraft(minutes: 5, note: "我不能出去。"))
        assertRejected(.noFeasiblePlan, restricted, AssistanceReply(plans: [.walk], card: ReturnCard()))
    }

    func testDenyingOrQuestioningPermissionCannotAuthorizeEitherChannel() {
        let cases: [(String, AssistanceReply)] = [
            ("我没说可以出去走走。", AssistanceReply(plans: [.walk], card: ReturnCard(), movement: .walk)),
            ("我不确定能出去走走。", AssistanceReply(plans: [.walk], card: ReturnCard(), movement: .walk)),
            ("我没说想听放松引导。", AssistanceReply(plans: [.guide], card: ReturnCard(), wantsGuide: true)),
            ("我没有表示愿意听引导。", AssistanceReply(plans: [.guide], card: ReturnCard(), wantsGuide: true))
        ]
        for (text, reply) in cases {
            let initial = AssistanceRequest(draft: RestDraft(minutes: 5, note: text))
            XCTAssertNil(CheckedSuggestion(request: initial, reply: reply, online: true))
            let restricted = RestDraft(minutes: 5, note: "只想安静。", movementChosen: true, soundChosen: true)
            let correction = AssistanceRequest(draft: restricted, correction: text)
            XCTAssertNil(CheckedSuggestion(request: correction, reply: reply, online: true))
        }
    }

    func testAnIntroductoryPhraseCannotMakeAQuestionIntoAnAction() {
        for question in ["结果到底有几条？", "再说？", "能不能先检查请求"] {
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: "回来" + question))
            for value in [question, "回来" + question] {
                let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: value))
                assertRejected(.actionMismatch, request, reply)
            }
        }
    }

    func testOnlyPunctuationPresentInTheSourceMayBeTrimmed() {
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: "刚写好标题"))
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: "刚写好标题。"))
        assertRejected(.progressMismatch, request, reply)
    }

    private func assertRejected(_ reason: SuggestionRejection, _ request: AssistanceRequest,
                                _ reply: AssistanceReply, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true),
                             file: file, line: line) {
            XCTAssertEqual($0 as? SuggestionRejection, reason, file: file, line: line)
        }
    }
}
