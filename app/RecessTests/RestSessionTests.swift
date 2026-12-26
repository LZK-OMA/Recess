import Foundation
import XCTest
@testable import Recess

final class RestSessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func restored(_ session: RestSession) throws -> RestSession {
        let data = try JSONEncoder().encode(session)
        return try JSONDecoder().decode(RestSession.self, from: data)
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
        XCTAssertEqual(session.need, .tired)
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
