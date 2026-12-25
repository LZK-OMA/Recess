import Foundation
import XCTest
@testable import Recess

final class GuideScriptTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testThreeAndFiveMinuteGuidesUseTheClockWithoutReplayingSkippedCues() throws {
        for minutes in [3, 5] {
            let draft = RestDraft(minutes: minutes, wantsGuide: true)
            let session = try XCTUnwrap(RestSession(draft: draft, plan: .guide, now: start))
            XCTAssertEqual(GuideScript.cue(for: session, at: start)?.index, 0)
            XCTAssertEqual(GuideScript.cue(for: session, at: start.addingTimeInterval(29.9))?.index, 0)
            XCTAssertEqual(GuideScript.cue(for: session, at: start.addingTimeInterval(95))?.index, 3)
            XCTAssertEqual(GuideScript.cue(for: session, at: session.endAt.addingTimeInterval(-29))?.index, 9)
            XCTAssertNil(GuideScript.cue(for: session, at: session.endAt.addingTimeInterval(-5)))
            XCTAssertNil(GuideScript.cue(for: session, at: session.endAt))
        }
    }

    func testNothingToSpeakAfterEarlyEndDuringExtensionOrWhenTimerOnly() throws {
        let draft = RestDraft(minutes: 5, wantsGuide: true)
        var session = try XCTUnwrap(RestSession(draft: draft, plan: .guide, now: start))
        let tap = start.addingTimeInterval(15)
        session.finishEarly(at: tap)
        XCTAssertNil(GuideScript.cue(for: session, at: tap))
        session.extend(at: tap)
        XCTAssertNil(GuideScript.cue(for: session, at: tap))
        let timer = try XCTUnwrap(RestSession(draft: draft, plan: .timer, now: start))
        XCTAssertNil(GuideScript.cue(for: timer, at: start))
    }
}
