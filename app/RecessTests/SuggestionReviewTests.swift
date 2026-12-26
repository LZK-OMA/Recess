import XCTest
@testable import Recess

final class SuggestionReviewTests: XCTestCase {
    private let draft = RestDraft(minutes: 5, scene: .classroom, need: .stiff,
                                  canLeave: true, wantsWalk: true,
                                  note: "坐久了有点僵，能出去走两步。回来核对第 12 题。",
                                  movementChosen: true, soundChosen: true)
    private let card = ReturnCard(nextAction: "核对第 12 题")

    func testActiveGuideRequestSurvivesMissingFalseOrPoorlyRankedSuggestion() throws {
        let note = "我戴着耳机，想听一段放松引导。刚写好报告标题。"
        let original = ReturnCard(progress: "刚写好报告标题")
        let request = AssistanceRequest(draft: RestDraft(minutes: 5, scene: .dorm, note: note))
        let cases: [(Bool?, [RestPlan])] = [(nil, [.quiet]), (false, [.quiet]), (true, [.quiet, .guide])]
        for (flag, plans) in cases {
            let reply = AssistanceReply(plans: plans, card: original, wantsGuide: flag)
            let result = try CheckedSuggestion(validating: request, reply: reply, online: true)
            XCTAssertEqual(result.card, original)
            XCTAssertTrue(result.conditions.wantsGuide)
            XCTAssertEqual(result.first, .guide)
        }
        assertRejected(.noFeasiblePlan, request, AssistanceReply(plans: [.walk], card: original))
    }

    func testNoGuideOverrideForRestrictionsEquipmentOrAmbiguousSpeech() throws {
        for note in ["我戴着耳机，但现在不想听引导。", "我戴着耳机。", "想听引导，室友正在睡觉。",
                     "想听引导，但别出声。", "室友想听引导。", "之前想听引导。", "我想听引导吗？",
                     "如果可以，想听引导。", "我想听引导，不过还是算了。", "我想听引导，但现在不方便。",
                     "我想听引导，但耳机没电了。", "我想听引导，没戴耳机。"] {
            let request = AssistanceRequest(draft: RestDraft(minutes: 5, note: note))
            for flag: Bool? in [nil, false, true] {
                let reply = AssistanceReply(plans: [.guide, .quiet], card: ReturnCard(), wantsGuide: flag)
                let result = CheckedSuggestion(request: request, reply: reply, online: true)
                XCTAssertNotEqual(result?.conditions.wantsGuide, true, note)
                XCTAssertNotEqual(result?.first, .guide, note)
            }
        }
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: "我想听引导。", soundChosen: true))
        let reply = AssistanceReply(plans: [.guide, .quiet], card: ReturnCard(), wantsGuide: true)
        let muted = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertFalse(muted.conditions.wantsGuide)
        XCTAssertEqual(muted.first, .quiet)
        let short = AssistanceRequest(draft: RestDraft(minutes: 1, note: "我想听引导。"))
        XCTAssertEqual(try CheckedSuggestion(validating: short, reply: reply, online: true).first, .quiet)
    }

    func testLaterSilentChoiceOverridesEvenAnExplicitRequestForGuidance() throws {
        let card = ReturnCard(progress: "刚写好标题")
        for veto in ["还是静休吧", "只想静一静", "别出声", "室友在睡觉"] {
            let note = "我想听引导，\(veto)。刚写好标题。"
            let request = AssistanceRequest(draft: RestDraft(minutes: 5, note: note))
            for flag: Bool? in [nil, false, true] {
                let reply = AssistanceReply(plans: [.guide, .quiet], card: card, wantsGuide: flag)
                let result = try CheckedSuggestion(validating: request, reply: reply, online: true)
                XCTAssertFalse(result.conditions.wantsGuide)
                XCTAssertEqual(result.first, .quiet)
            }
        }
        let prior = RestDraft(minutes: 5, note: "我想听引导。刚写好标题。", wantsGuide: true)
        let correction = AssistanceRequest(draft: prior, correction: "改成静休。")
        let quiet = AssistanceReply(plans: [.quiet], card: card, need: .quiet, wantsGuide: false)
        let revised = try CheckedSuggestion(validating: correction, reply: quiet, online: true)
        XCTAssertFalse(revised.conditions.wantsGuide)
        XCTAssertTrue(revised.conditions.soundChosen)
    }

    func testReorderedGuideDoesNotReuseQuietReasonOrBypassCorrectionChecks() throws {
        let note = "我戴着耳机，想听一段放松引导。刚写好标题。"
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: note))
        let reply = AssistanceReply(plans: [.quiet, .guide], card: ReturnCard(progress: "刚写好标题"),
                                    wantsGuide: false, reasonQuote: "我戴着耳机")
        let checked = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(checked.first, .guide)
        XCTAssertNil(checked.reasonQuote)
        let correction = AssistanceRequest(draft: request.draft, correction: "现在想听放松引导")
        assertRejected(.soundMismatch, correction, reply)
    }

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
        assertRejected(.progressMismatch(.partialClause), request, AssistanceReply(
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
        assertRejected(.progressMismatch(.outsideSource), request, reply)
    }

    private func assertRejected(_ reason: SuggestionRejection, _ request: AssistanceRequest,
                                _ reply: AssistanceReply, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true),
                             file: file, line: line) {
            XCTAssertEqual($0 as? SuggestionRejection, reason, file: file, line: line)
        }
    }
}
