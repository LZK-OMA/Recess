import Foundation
import XCTest
@testable import Recess

final class RestSessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func restored(_ session: RestSession) throws -> RestSession {
        let data = try JSONEncoder().encode(session)
        return try JSONDecoder().decode(RestSession.self, from: data)
    }

    private func routine(_ entries: (RestPlan, Int)...) -> RestRoutine {
        RestRoutine(steps: entries.map { RestStep(plan: $0.0, seconds: $0.1) })
    }

    func testAmbientSoundAvailabilityIsLockedAtStartAndPersistsOnlyForEligibleRests() throws {
        var multi = RestDraft(minutes: 10)
        multi.setFeelings([.stiff, .eyes])
        let cases: [(RestDraft, RestPlan, Bool)] = [
            (.fresh, .quiet, true), (multi, .ease, true), (.fresh, .timer, false),
            (RestDraft(minutes: 5, wantsGuide: true), .guide, false),
            (RestDraft(minutes: 5, wantsGuide: true), .quiet, false),
            (RestDraft(minutes: 5, soundChosen: true), .view, false),
            (RestDraft(minutes: 5, need: .quiet), .quiet, false),
            (RestDraft(minutes: 5, quietOnly: true), .quiet, false),
            (RestDraft(minutes: 5, note: "别开声音"), .quiet, false),
            (RestDraft(minutes: 5, note: "私人便签", isPersonalNote: true), .quiet, true)
        ]
        for (draft, plan, expected) in cases {
            let session = try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start))
            XCTAssertEqual(session.allowsAmbientSound, expected)
            XCTAssertEqual(try restored(session).allowsAmbientSound, expected)
        }
        let session = try XCTUnwrap(RestSession(draft: multi, plan: .ease, now: start))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as? [String: Any])
        for field in ["allowsAmbientSound", "routine", "skips", "feelings", "endedEarly"] {
            var damaged = saved
            damaged[field] = nil
            let copy = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: damaged))
            XCTAssertFalse(copy.allowsAmbientSound)
        }
    }

    func testEveryOfferedScheduleRestoresAtItsActualDuration() throws {
        for minutes in 1...30 {
            var draft = RestDraft(minutes: minutes, canLeave: true, wantsWalk: true, wantsGuide: true)
            draft.setFeelings([.eyes, .stiff])
            for plan in draft.offers + [.timer] {
                let expected = draft.routine(for: plan)
                XCTAssertTrue(expected.isValid(for: minutes))
                let session = try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start, routine: expected))
                let copy = try restored(session)
                XCTAssertEqual(copy, session)
                XCTAssertEqual(copy.remaining(at: start), minutes * 60)
                var boundary = start
                for step in expected.steps {
                    XCTAssertEqual(copy.phase(at: boundary).plan, step.plan)
                    XCTAssertEqual(copy.phase(at: boundary).secondsRemaining, step.seconds)
                    boundary.addTimeInterval(TimeInterval(step.seconds))
                }
                XCTAssertEqual(boundary, copy.endAt)
                XCTAssertEqual(copy.remaining(at: boundary), 0)
                XCTAssertFalse(copy.phase(at: boundary).canSkip)
            }
        }
    }

    func testValidSchedulesRequireBoundedWholeMinutesAndAllowedOrder() {
        for minutes in [Int.min, 0] + Array(1...31) + [Int.max] {
            for plan in RestPlan.allCases {
                XCTAssertEqual(RestRoutine.single(plan, minutes: minutes).isValid(for: minutes),
                               plan.supports(minutes: minutes))
            }
        }
        XCTAssertTrue(routine((.ease, 120), (.view, 60)).isValid(for: 3))
        XCTAssertTrue(routine((.walk, 180), (.quiet, 60)).isValid(for: 4))
        XCTAssertTrue(routine((.view, 180), (.quiet, 1620)).isValid(for: 30))
        XCTAssertTrue(routine((.ease, 120), (.view, 180), (.quiet, 1500)).isValid(for: 30))
        let invalid: [(Int, RestRoutine)] = [
            (5, routine()),
            (5, routine((.quiet, 240))),
            (5, routine((.ease, Int.max), (.quiet, Int.max))),
            (5, routine((.ease, 90), (.quiet, 210))),
            (5, routine((.ease, 0), (.quiet, 300))),
            (5, routine((.view, -60), (.quiet, 360))),
            (4, routine((.ease, 60), (.view, 180))),
            (5, routine((.ease, 180), (.quiet, 120))),
            (5, routine((.view, 240), (.quiet, 60))),
            (5, routine((.walk, 120), (.quiet, 180))),
            (7, routine((.walk, 360), (.quiet, 60))),
            (5, routine((.guide, 180), (.quiet, 120))),
            (5, routine((.timer, 180), (.quiet, 120))),
            (5, routine((.view, 60), (.ease, 60), (.quiet, 180))),
            (5, routine((.ease, 60), (.view, 60), (.view, 60), (.quiet, 120)))
        ]
        for (minutes, schedule) in invalid {
            XCTAssertFalse(schedule.isValid(for: minutes), "\(schedule)")
        }
    }

    func testStartAcceptsOnlyTheReviewedScheduleForCurrentChoices() throws {
        var draft = RestDraft(minutes: 3)
        draft.setFeelings([.eyes, .stiff])
        let checked = routine((.ease, 120), (.view, 60))
        try draft.acceptSchedule(checked)
        let rest = try XCTUnwrap(RestSession(draft: draft, plan: .ease, now: start, routine: checked))
        XCTAssertEqual(try restored(rest).routine, checked)
        XCTAssertNil(RestSession(draft: draft, plan: .view, now: start, routine: checked))
        XCTAssertNil(RestSession(draft: draft, plan: .ease, now: start, routine: .single(.ease, minutes: 3)))
        XCTAssertNil(RestSession(draft: draft, plan: .walk, now: start))
        draft.excludesView = true
        XCTAssertNil(RestSession(draft: draft, plan: .ease, now: start, routine: checked))
    }

    func testSkippingEitherActiveStepAddsJustOneQuietTail() throws {
        var draft = RestDraft(minutes: 2)
        draft.setFeelings([.stiff, .eyes])
        let initial = try XCTUnwrap(RestSession(draft: draft, plan: .ease, now: start))
        XCTAssertEqual(initial.routine, routine((.ease, 60), (.view, 60)))
        let skipFirst = start.addingTimeInterval(20)
        let skipLast = start.addingTimeInterval(80)
        var first = initial
        XCTAssertTrue(first.skipStep(0, at: skipFirst))
        XCTAssertFalse(first.skipStep(0, at: skipFirst))
        first = try restored(first)
        XCTAssertEqual(first.phase(at: skipFirst), RestPhase(plan: .view, index: 1, count: 3, secondsRemaining: 60))
        XCTAssertEqual(first.phase(at: skipLast), RestPhase(plan: .quiet, index: 2, count: 3, secondsRemaining: 40))
        XCTAssertEqual(first.endAt, initial.endAt)

        var last = initial
        XCTAssertEqual(last.phase(at: skipLast), RestPhase(plan: .view, index: 1, count: 2, secondsRemaining: 40))
        XCTAssertTrue(last.skipStep(1, at: skipLast))
        last = try restored(last)
        XCTAssertEqual(last.phase(at: skipLast), first.phase(at: skipLast))
        XCTAssertFalse(last.skipStep(2, at: skipLast))
        XCTAssertEqual(last.endAt, initial.endAt)

        var both = first
        let secondTap = start.addingTimeInterval(30)
        XCTAssertTrue(both.skipStep(1, at: secondTap))
        both = try restored(both)
        XCTAssertEqual(both.phase(at: secondTap), RestPhase(plan: .quiet, index: 2, count: 3, secondsRemaining: 90))
        XCTAssertEqual(both.endAt, initial.endAt)
        both.extend(at: initial.endAt)
        XCTAssertEqual(both.phase(at: initial.endAt), RestPhase(plan: .quiet, index: 0, count: 1, secondsRemaining: 60))
    }

    func testLongWalkSkipMergesIntoExistingQuietTail() throws {
        let draft = RestDraft(minutes: 30, canLeave: true, wantsWalk: true)
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .walk, now: start))
        let tap = start.addingTimeInterval(77)
        XCTAssertTrue(session.skipStep(0, at: tap))
        let copy = try restored(session)
        XCTAssertEqual(copy.phase(at: tap), RestPhase(plan: .quiet, index: 1, count: 2, secondsRemaining: 1723))
        XCTAssertFalse(copy.phase(at: tap).canSkip)
        XCTAssertEqual(copy.endAt, start.addingTimeInterval(1800))
    }

    func testDamagedCombinationCannotExpandIntoItsFirstActivity() throws {
        let draft = RestDraft(minutes: 2, scene: .library, need: .stiff, note: "回来先检查请求",
                              isPersonalNote: true, verifiedEyes: true)
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .ease, now: start))
        session.card = ReturnCard(nextAction: "先检查请求")
        let data = try JSONEncoder().encode(session)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let damage: [(String, Any?)] = [
            ("routine", nil), ("routine", NSNull()), ("plan", "view"),
            ("skips", ["0": 61]), ("skips", ["1": -1]), ("skips", ["2": 1]),
            ("routine", ["steps": [["plan": "ease", "seconds": Int.max],
                                   ["plan": "view", "seconds": Int.max]]])
        ]
        for (key, value) in damage {
            var broken = saved
            broken[key] = value
            let copy = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: broken))
            XCTAssertTrue(copy.isValid)
            XCTAssertEqual(copy.routine, .single(.quiet, minutes: 2))
            XCTAssertEqual(copy.endAt, session.endAt)
            XCTAssertEqual(copy.note, draft.note)
            XCTAssertEqual(copy.card, session.card)
            XCTAssertNil(copy.need)
            XCTAssertFalse(copy.allowsAmbientSound)
        }
    }

    func testTruncatedSchedulesDoNotLoseTheCardOrResumeAnUnverifiedActivity() throws {
        let short = RestDraft(minutes: 2, need: .stiff, verifiedEyes: true)
        let walk = RestDraft(minutes: 15, canLeave: true, wantsWalk: true)
        for (draft, plan) in [(short, RestPlan.ease), (walk, .walk)] {
            var session = try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start))
            session.note = "回来先检查请求"
            session.card = ReturnCard(nextAction: "先检查请求")
            let data = try JSONEncoder().encode(session)
            var broken = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if plan == .ease {
                broken["routine"] = nil
                broken["skips"] = nil
            } else {
                broken["routine"] = ["steps": [["plan": "walk", "seconds": 300]]]
            }
            let copy = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: broken))
            XCTAssertTrue(copy.isValid)
            XCTAssertEqual(copy.routine, .single(.quiet, minutes: session.minutes))
            XCTAssertEqual(copy.endAt, session.endAt)
            XCTAssertEqual(copy.note, session.note)
            XCTAssertEqual(copy.card, session.card)
            XCTAssertNil(copy.need)
        }
    }

    func testDamagedOptionalFieldsPreserveTheRestAndOriginalNote() throws {
        let draft = RestDraft(minutes: 5, scene: .library, need: .stiff, note: "回来核对表格", isPersonalNote: true)
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .ease, now: start))
        session.card = ReturnCard(nextAction: "核对表格")
        session.feedback = .better
        let data = try JSONEncoder().encode(session)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["scene", "need", "card", "feedback"] {
            var damaged = saved
            damaged[key] = "unknown"
            let decoded = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: damaged))
            XCTAssertTrue(decoded.isValid, key)
            XCTAssertEqual(decoded.endAt, session.endAt, key)
            XCTAssertEqual(decoded.note, session.note, key)
            XCTAssertEqual(decoded.routine, session.routine, key)
            XCTAssertEqual(decoded.scene, key == "scene" ? nil : session.scene, key)
            XCTAssertEqual(decoded.need, key == "need" ? nil : session.need, key)
            XCTAssertEqual(decoded.card, key == "card" ? nil : session.card, key)
            XCTAssertEqual(decoded.feedback, key == "feedback" ? nil : session.feedback, key)
            if key == "need" { XCTAssertFalse(decoded.allowsAmbientSound) }
        }
    }

    func testSampleGRestoresOriginalMessageThroughBackgroundAndExtension() throws {
        let rawNote = "别开声音。回来核对表格第二列。"
        let draft = RestDraft(minutes: 1, scene: .library, note: rawNote)
        XCTAssertEqual(draft.offers, [.quiet])
        let session = try XCTUnwrap(RestSession(draft: draft, plan: .quiet, now: start))
        var copy = try restored(session)

        XCTAssertEqual(copy, session)
        XCTAssertEqual(copy.remaining(at: start.addingTimeInterval(33.8)), 27)
        XCTAssertEqual(copy.remaining(at: start.addingTimeInterval(59.9)), 1)
        XCTAssertEqual(copy.remaining(at: start.addingTimeInterval(60)), 0)
        XCTAssertEqual(copy.remaining(at: start.addingTimeInterval(90)), 0)
        XCTAssertEqual(copy.note, rawNote)

        let tap = start.addingTimeInterval(90)
        copy.extend(at: tap)
        copy.extend(at: tap.addingTimeInterval(0.1))
        XCTAssertEqual(copy.endAt, tap.addingTimeInterval(60))
        XCTAssertEqual(copy.minutes, 1)
        XCTAssertEqual(copy.extensionMinutes, 1)
        XCTAssertTrue(copy.extended)
        let ended = try restored(copy)
        XCTAssertEqual(ended.remaining(at: tap.addingTimeInterval(60)), 0)
        XCTAssertEqual(ended.note, rawNote)
        XCTAssertNil(ended.feedback)
    }

    func testEarlyFinishUsesActualEndForExpiryAndCannotReviveAnExpiredNote() throws {
        let draft = RestDraft(minutes: 5, note: "回来读下一段")
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .quiet, now: start))
        session.extend(at: start)
        XCTAssertFalse(session.extended)
        let earlyEnd = start.addingTimeInterval(10)
        session.finishEarly(at: earlyEnd)
        session.finishEarly(at: earlyEnd.addingTimeInterval(30))
        XCTAssertEqual(session.endAt, earlyEnd)
        XCTAssertFalse(session.isExpired(at: earlyEnd.addingTimeInterval(86_399)))
        let expiry = earlyEnd.addingTimeInterval(86_400)
        XCTAssertTrue(session.isExpired(at: expiry))
        session.extend(at: expiry)
        XCTAssertEqual(session.endAt, earlyEnd)
        XCTAssertFalse(session.extended)
    }

    func testResultTracksTheLatestCountdownWithoutReplacingEarlyFinishHistory() throws {
        var session = try XCTUnwrap(RestSession(draft: RestDraft(minutes: 1), plan: .quiet, now: start))
        var natural = session
        natural.finishEarly(at: natural.endAt)
        XCTAssertEqual(try restored(natural).latestEndedEarly, false)

        session.finishEarly(at: start.addingTimeInterval(10))
        XCTAssertEqual(try restored(session).latestEndedEarly, true)
        session.extend(at: session.endAt)
        session = try restored(session)
        session.finishEarly(at: session.endAt)
        XCTAssertEqual(session.latestEndedEarly, false)
        XCTAssertEqual(session.endedEarly, true)

        session.extend(at: session.endAt)
        session.finishEarly(at: session.endAt.addingTimeInterval(-10))
        XCTAssertEqual(try restored(session).latestEndedEarly, true)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as? [String: Any])
        old.removeValue(forKey: "extensionEndedEarly")
        let legacy = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(legacy.latestEndedEarly)
        XCTAssertEqual(legacy.endedEarly, true)
        XCTAssertEqual(legacy.endAt, session.endAt)
    }

    func testLatestChoiceAndNoteDeletionSurviveExtensions() throws {
        let draft = RestDraft(minutes: 3, note: "原话")
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .timer, now: start))
        session.note = "改写"
        session.feedback = .same
        session.extend(at: start.addingTimeInterval(180))
        XCTAssertEqual(try restored(session).note, "改写")
        XCTAssertEqual(session.feedback, .same)
        session.note = ""
        session.feedback = .better
        session.extend(at: start.addingTimeInterval(240))
        let copy = try restored(session)
        XCTAssertEqual(copy.minutes, 3)
        XCTAssertEqual(copy.extensionMinutes, 2)
        XCTAssertEqual(copy.note, "")
        XCTAssertEqual(copy.feedback, .better)
        XCTAssertFalse(copy.isExpired(at: start.addingTimeInterval(86_400 + 180)))
        XCTAssertTrue(copy.isExpired(at: start.addingTimeInterval(86_400 + 300)))
    }

    func testDecodedSessionWithIncompatibleDurationIsInvalid() throws {
        let draft = RestDraft(minutes: 3, canLeave: true, wantsWalk: true)
        let session = try XCTUnwrap(RestSession(draft: draft, plan: .walk, now: start))
        let data = try JSONEncoder().encode(session)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["minutes"] = 1
        let damagedData = try JSONSerialization.data(withJSONObject: object)
        let damaged = try JSONDecoder().decode(RestSession.self, from: damagedData)
        XCTAssertFalse(damaged.isValid)
    }

    func testLegacySnapshotAndNonIntegralDurations() throws {
        let json = #"{"session":{"plan":"view","minutes":3,"scene":"library","need":"tired","note":"旧留言","endAt":700000000,"extensionMinutes":0}}"#
        let archive = try JSONDecoder().decode(RestArchive.self, from: Data(json.utf8))
        let session = try XCTUnwrap(archive.session)
        XCTAssertTrue(session.isValid)
        XCTAssertEqual(session.note, "旧留言")
        XCTAssertNil(session.latestEndedEarly)
        XCTAssertEqual(session.need, .tired)
        XCTAssertFalse(session.allowsAmbientSound)
        XCTAssertEqual(session.remaining(at: Date(timeIntervalSinceReferenceDate: 699999990)), 10)
        let fractional = json.replacingOccurrences(of: "\"minutes\":3", with: "\"minutes\":2.5")
        XCTAssertThrowsError(try JSONDecoder().decode(RestArchive.self, from: Data(fractional.utf8)))
    }

    func testGuidedBreakExtensionStaysSilentAcrossRestore() throws {
        let draft = RestDraft(minutes: 5, wantsGuide: true)
        var rest = try XCTUnwrap(RestSession(draft: draft, plan: .guide, now: start))
        XCTAssertEqual(rest.currentPlan, .guide)
        rest.extend(at: start.addingTimeInterval(300))
        let copy = try restored(rest)
        XCTAssertEqual(copy.plan, .guide)
        XCTAssertEqual(copy.currentPlan, .quiet)
    }
}
