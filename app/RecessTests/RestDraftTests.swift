import Foundation
import XCTest
@testable import Recess

final class RestDraftTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testHomeShortcutsAndEveryCustomDurationSupportAssistance() {
        XCTAssertEqual(RestDraft.shortcuts, [5, 10, 15])
        XCTAssertEqual(RestDraft.fresh.minutes, 5)
        XCTAssertNil(RestDraft(minutes: nil).customMinutes)
        for minutes in RestDraft.localMinutes {
            let draft = RestDraft(minutes: minutes)
            XCTAssertEqual(draft.customMinutes, [5, 10, 15].contains(minutes) ? nil : minutes)
            XCTAssertTrue(draft.supportsAssistance)
        }
    }

    func testCustomMinuteInputAcceptsOnlyWholeMinutesInRange() {
        for minutes in RestDraft.localMinutes {
            XCTAssertEqual(RestDraft.parseCustomMinutes(String(minutes)), minutes)
        }
        XCTAssertEqual(RestDraft.parseCustomMinutes(" 08\n"), 8)
        XCTAssertEqual(RestDraft.parseCustomMinutes("１２"), 12)
        XCTAssertEqual(RestDraft.parseCustomMinutes("٣٠"), 30)
        for input in ["", " ", "0", "00", "31", "-5", "+3", "1.5", "2,5", "1 2",
                      "8分钟", "五", "½", "2e1", String(repeating: "9", count: 200)] {
            XCTAssertNil(RestDraft.parseCustomMinutes(input), input)
        }
    }

    func testUnsupportedDurationsCannotStartEvenInTimerMode() {
        for duration in [nil, -1, 0, 31, Int.max] as [Int?] {
            let draft = RestDraft(minutes: duration)
            XCTAssertFalse(draft.supportsAssistance)
            XCTAssertTrue(draft.offers.isEmpty)
            for plan in RestPlan.allCases {
                XCTAssertNil(RestSession(draft: draft, plan: plan, now: start))
            }
        }
    }

    func testEveryLocalMinuteHasOnlyItsPermittedPlans() {
        for m in 1...30 {
            let draft = RestDraft(minutes: m, need: .stiff, canLeave: true, wantsWalk: true, wantsGuide: true)
            XCTAssertTrue(RestPlan.quiet.supports(minutes: m))
            XCTAssertTrue(RestPlan.timer.supports(minutes: m))
            XCTAssertEqual(RestPlan.view.supports(minutes: m), m <= 5)
            XCTAssertEqual(RestPlan.ease.supports(minutes: m), m <= 3)
            XCTAssertEqual(RestPlan.walk.supports(minutes: m), (3...5).contains(m))
            XCTAssertEqual(RestPlan.guide.supports(minutes: m), [3, 5].contains(m))
            XCTAssertEqual(draft.offers.contains(.walk), m >= 3)
            XCTAssertEqual(draft.offers.contains(.guide), [3, 5].contains(m))
            for plan in draft.offers {
                let routine = draft.routine(for: plan)
                XCTAssertTrue(routine.isValid(for: m))
                XCTAssertEqual(routine.steps.first?.plan, plan)
                XCTAssertNotNil(RestSession(draft: draft, plan: plan, now: start, routine: routine))
            }
        }
    }

    func testBasicOptionsAndTimerRequireNoOtherInput() throws {
        for minutes in 1...30 {
            let draft = RestDraft(minutes: minutes)
            XCTAssertEqual(draft.offers, [.quiet, .view])
            let timer = try XCTUnwrap(RestSession(draft: draft, plan: .timer, now: start))
            XCTAssertEqual(timer.remaining(at: start), minutes * 60)
            XCTAssertEqual(timer.note, "")
            XCTAssertNil(timer.feedback)
        }
    }

    func testWalkRequiresBothPermissionAndIntentAndAtLeastThreeMinutes() {
        var draft = RestDraft(minutes: 3, canLeave: true)
        XCTAssertFalse(draft.offers.contains(.walk))
        draft.wantsWalk = true
        XCTAssertEqual(draft.offers.first, .walk)
        draft.minutes = 5
        XCTAssertEqual(draft.offers.first, .walk)
        draft.canLeave = false
        XCTAssertNil(RestSession(draft: draft, plan: .walk, now: start))
        draft.canLeave = true
        draft.minutes = 1
        XCTAssertFalse(draft.offers.contains(.walk))
    }

    func testStretchNeedsStiffnessAndDoesNotFillLongBreaks() {
        var draft = RestDraft(minutes: 1, need: .stiff)
        XCTAssertEqual(draft.offers.first, .ease)
        draft.minutes = 3
        XCTAssertEqual(draft.offers.first, .ease)
        draft.minutes = 5
        XCTAssertEqual(draft.routine(for: .ease), .shoulders)
        XCTAssertFalse(RestPlan.ease.supports(minutes: 5))
        draft.minutes = 3
        draft.need = .quiet
        XCTAssertFalse(draft.offers.contains(.ease))
    }

    func testGuideRequiresExplicitOptInAndThreeOrFiveMinutes() {
        var draft = RestDraft(minutes: 3, canLeave: true, wantsWalk: true)
        XCTAssertNil(RestSession(draft: draft, plan: .guide, now: start))
        draft.wantsGuide = true
        for minutes in [3, 5] {
            draft.minutes = minutes
            XCTAssertEqual(draft.offers, [.guide, .walk, .quiet, .view])
            XCTAssertNotNil(RestSession(draft: draft, plan: .guide, now: start))
            XCTAssertNotNil(RestSession(draft: draft, plan: .quiet, now: start))
        }
        draft.minutes = 1
        XCTAssertEqual(draft.offers, [.quiet, .view])
        XCTAssertNil(RestSession(draft: draft, plan: .guide, now: start))
    }

    func testOfflineMessagePreventsAudioEvenAfterOptIn() {
        let draft = RestDraft(minutes: 5, note: "室友睡了，别出声。", wantsGuide: true)
        XCTAssertEqual(draft.offers, [.quiet])
        XCTAssertNil(RestSession(draft: draft, plan: .guide, now: start))
        XCTAssertEqual(RestSession(draft: draft, plan: .timer, now: start)?.note, draft.note)
    }

    func testOfflineTextOverridesMovementAndOnlyWhitespaceIsDiscarded() throws {
        var draft = RestDraft(minutes: 3, need: .stiff, canLeave: true, wantsWalk: true)
        draft.note = "  今天不能出去。\n回来先看第 42 页。\n"
        XCTAssertEqual(draft.offers, [.quiet])
        XCTAssertNil(RestSession(draft: draft, plan: .walk, now: start))
        let timer = try XCTUnwrap(RestSession(draft: draft, plan: .timer, now: start))
        XCTAssertEqual(timer.note, draft.note)
        draft.note = " \t\n"
        XCTAssertFalse(draft.hasNote)
        XCTAssertEqual(draft.offers, [.walk, .ease, .quiet, .view])
        XCTAssertEqual(RestSession(draft: draft, plan: .quiet, now: start)?.note, "")
    }
}
