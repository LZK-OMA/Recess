import XCTest
@testable import Recess

final class VoiceInputTests: XCTestCase {
    func testCancelledPermissionAndLateResultsCannotReopenRecording() throws {
        var draft = VoiceInputDraft()
        let cancelled = try XCTUnwrap(draft.begin())
        XCTAssertNil(draft.begin())
        draft.cancel()
        let current = try XCTUnwrap(draft.begin())
        XCTAssertFalse(draft.authorized(cancelled))
        XCTAssertTrue(draft.authorized(current))
        draft.receive("过期内容", for: cancelled)
        draft.finish(cancelled)
        XCTAssertEqual(draft.phase, .recording)
        XCTAssertTrue(draft.transcript.isEmpty)
        draft.receive("尚未确认", for: current)
        draft.cancel()
        draft.finish(current)
        XCTAssertEqual(draft.phase, .ready)
        XCTAssertTrue(draft.transcript.isEmpty)
        XCTAssertNil(draft.add(to: "原话"))
    }

    func testOnlyReviewedTextCanBeAppendedOnceWithoutOverwritingTheNote() throws {
        var draft = VoiceInputDraft()
        let id = try XCTUnwrap(draft.begin())
        XCTAssertTrue(draft.authorized(id))
        draft.receive("先核对", for: id)
        let original = "还没查完第 10 条。"
        XCTAssertNil(draft.add(to: original))
        XCTAssertEqual(draft.stop(), id)
        XCTAssertNil(draft.stop())
        XCTAssertNil(draft.add(to: original))
        draft.receive("先核对第二列", for: id)
        draft.finish(id)
        XCTAssertEqual(draft.phase, .review)
        XCTAssertEqual(draft.transcript, "先核对第二列")
        draft.edit(" \n")
        XCTAssertFalse(draft.canAdd)
        draft.edit(" 先核对第三列。\n")
        draft.receive("迟到结果", for: id)
        XCTAssertEqual(draft.add(to: original), original + "\n先核对第三列。")
        XCTAssertNil(draft.add(to: original))
        XCTAssertTrue(draft.transcript.isEmpty)
    }

    func testInterruptionKeepsPartialWordsOnlyForReviewAndAllowsDiscard() throws {
        var draft = VoiceInputDraft()
        let denied = try XCTUnwrap(draft.begin())
        draft.finish(denied)
        XCTAssertEqual(draft.phase, .ready)
        XCTAssertFalse(draft.canAdd)
        let interrupted = try XCTUnwrap(draft.begin())
        XCTAssertTrue(draft.authorized(interrupted))
        draft.receive("不加入留言", for: interrupted)
        draft.finish(interrupted)
        XCTAssertEqual(draft.phase, .review)
        draft.cancel()
        XCTAssertNil(draft.add(to: "原话"))
        XCTAssertTrue(draft.transcript.isEmpty)
        for prefix in ["", "原话\n"] {
            let id = try XCTUnwrap(draft.begin())
            XCTAssertTrue(draft.authorized(id))
            draft.receive("回来查题", for: id)
            draft.finish(id)
            XCTAssertEqual(draft.phase, .review)
            XCTAssertNil(draft.begin())
            XCTAssertEqual(draft.add(to: prefix), prefix + "回来查题")
        }
    }
}
