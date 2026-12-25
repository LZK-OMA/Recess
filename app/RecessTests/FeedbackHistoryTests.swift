import Foundation
import XCTest
@testable import Recess

final class FeedbackHistoryTests: XCTestCase {
    private let library = RestDraft(minutes: 3, scene: .library, need: .tired)

    private func session(_ draft: RestDraft, _ plan: RestPlan, _ feedback: Energy?) throws -> RestSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var result = try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start))
        result.feedback = feedback
        return result
    }

    func testOnlyCompleteContextsWithFeedbackAreSaved() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .quiet, nil))
        history.record(try session(RestDraft(minutes: 3, scene: .library), .quiet, .better))
        history.record(try session(RestDraft(minutes: 3, need: .tired), .quiet, .better))
        XCTAssertEqual(history.count, 0)
        XCTAssertNil(history.preferred(for: library))
    }

    func testMatchingRequiresAllThreeInputsAndOfflineNotesNeverUseHistory() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .quiet, .worse))
        history.record(try session(library, .view, .better))
        XCTAssertEqual(history.preferred(for: library), .view)

        var draft = library
        draft.minutes = 5
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.scene = .dorm
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.need = .stiff
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.note = "电脑没人看。"
        history.record(try session(library, .quiet, .better))
        XCTAssertNil(history.preferred(for: draft))
    }

    func testMostRecentHelpfulFeasibleChoiceWins() throws {
        var history = FeedbackHistory()
        var walking = library
        walking.canLeave = true
        walking.wantsWalk = true
        history.record(try session(library, .view, .better))
        history.record(try session(walking, .walk, .better))
        history.record(try session(library, .timer, .better))
        XCTAssertEqual(history.preferred(for: walking), .walk)
        XCTAssertEqual(history.preferred(for: library), .view)
    }

    func testHistoryCannotOverrideAudioOptInOrEnableAudio() throws {
        var history = FeedbackHistory()
        var guided = library
        guided.wantsGuide = true
        history.record(try session(library, .view, .better))
        XCTAssertNil(history.preferred(for: guided))
        history.record(try session(guided, .guide, .better))
        XCTAssertEqual(history.preferred(for: library), .view)
    }

    func testLimitAppliesPerContextAndNewFeedbackSupersedesEarlierRating() throws {
        var history = FeedbackHistory()
        var dorm = library
        dorm.scene = .dorm
        history.record(try session(library, .view, .better))
        history.record(try session(dorm, .quiet, .better))
        history.record(try session(library, .quiet, .better))
        history.record(try session(library, .quiet, .worse))
        XCTAssertEqual(history.preferred(for: library), .view)
        history.record(try session(library, .timer, .same))
        XCTAssertEqual(history.count, 4)
        XCTAssertNil(history.preferred(for: library))
        XCTAssertEqual(history.preferred(for: dorm), .quiet)
    }

    func testRoundTripRetainsExtensionWithoutStoringNotesOrDates() throws {
        var history = FeedbackHistory()
        var rest = try session(library, .quiet, .better)
        rest.extend(at: rest.endAt)
        rest.note = "PRIVATE-NOTE"
        history.record(rest)

        let data = try JSONEncoder().encode(history)
        let encoded = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(encoded.contains("PRIVATE-NOTE"))
        XCTAssertFalse(encoded.contains("endAt"))
        XCTAssertTrue(encoded.contains("\"extended\":true"))
        let decoded = try JSONDecoder().decode(FeedbackHistory.self, from: data)
        XCTAssertEqual(decoded, history)
        XCTAssertEqual(decoded.preferred(for: library), .quiet)
        XCTAssertNil(FeedbackHistory().preferred(for: library))
    }
}
