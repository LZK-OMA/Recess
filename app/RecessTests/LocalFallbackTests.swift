import XCTest
@testable import Recess

final class LocalFallbackTests: XCTestCase {
    private func fallback(_ draft: RestDraft, correction: String? = nil) -> RestDraft {
        RestDraft.localFallback(for: AssistanceRequest(draft: draft, correction: correction),
                                constrained: draft)
    }

    func testSittingDiscomfortProducesASeatedSilentBreakWithoutChangingTheDraft() throws {
        let draft = RestDraft(minutes: 10, canLeave: true, wantsWalk: true,
                              note: "坐太久了有点不舒服，怎么休息？", wantsGuide: true)
        let local = fallback(draft)
        XCTAssertEqual(local.offers.first, .ease)
        XCTAssertEqual(local.routine(for: .ease).steps, [
            RestStep(plan: .ease, seconds: 120), RestStep(plan: .quiet, seconds: 480)
        ])
        XCTAssertFalse(local.canLeave || local.wantsWalk || local.wantsGuide)
        let session = try XCTUnwrap(RestSession(draft: local, plan: .ease, now: Date()))
        XCTAssertFalse(session.allowsAmbientSound)
        XCTAssertNil(session.card)
        XCTAssertTrue(draft.unverifiedDescription && draft.wantsWalk && draft.wantsGuide)
        XCTAssertEqual(draft.offers, [.quiet])
    }

    func testExplicitNeedsUseTheLocalSplitForEveryDuration() throws {
        let note = "眼睛酸，肩膀有点僵。想走走，可电脑没人看。刚写好报告，回来检查图表。"
        for minutes in RestDraft.localMinutes {
            let local = fallback(RestDraft(minutes: minutes, scene: .study, note: note))
            let first = try XCTUnwrap(local.offers.first)
            XCTAssertEqual(first, minutes == 1 ? .view : .ease)
            let routine = local.routine(for: first)
            XCTAssertTrue(local.allows(routine))
            XCTAssertTrue(routine.hasView)
            XCTAssertEqual(routine.hasStretch, minutes >= 2)
            if minutes == 15 { XCTAssertEqual(routine.steps.map(\.seconds), [120, 180, 600]) }
        }
    }

    func testAmbiguousTaskOnlyAndRefusedActivitiesStayQuiet() {
        for note in [
            "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。",
            "回来核对久坐和眼睛酸的原因。", "同学说坐久了，眼睛不酸。",
            "没坐很久，眼睛也不酸。", "坐久了，不想活动。", "眼睛酸，不方便远眺。",
            "坐久了，眼睛酸，只想安静坐着。", "想听语音引导。", "坐久了" + String(repeating: "测", count: 2731)
        ] {
            let local = fallback(RestDraft(minutes: 3, canLeave: true, wantsWalk: true,
                                           note: note, wantsGuide: true))
            XCTAssertEqual(local.offers, [.quiet], note)
            XCTAssertFalse(local.canLeave || local.wantsGuide || local.wantsWalk, note)
        }
        let personal = RestDraft(minutes: 5, note: "坐久了，眼睛酸。", isPersonalNote: true)
        XCTAssertEqual(fallback(personal).offers.first, .quiet)
    }

    func testTapsAndVetoesSurviveWithoutGrantingNewPermissions() {
        var draft = RestDraft(minutes: 5, note: "我想原地活动一下，想听语音引导。")
        draft.setFeelings([.stiff, .eyes])
        draft.excludesStretch = true
        let eyes = fallback(draft)
        XCTAssertEqual(eyes.offers.first, .view)
        XCTAssertFalse(eyes.wantsGuide || eyes.wantsStretch)
        draft.excludesStretch = false
        draft.excludesView = true
        let stretch = fallback(draft)
        XCTAssertEqual(stretch.routine(for: .ease), .shoulders)
        XCTAssertFalse(stretch.offers.contains(.view))
        draft.setFeelings([.quiet, .eyes, .stiff])
        XCTAssertEqual(fallback(draft).offers, [.quiet])
    }

    func testFailedCorrectionUsesCurrentConstraintsAndOnlyLatestTextOrManualChoices() {
        let original = RestDraft(minutes: 5, note: "坐久了，眼睛酸。")
        var current = original
        current.minutes = 3
        var request = AssistanceRequest(draft: original, correction: "改成三分钟。")
        let quiet = RestDraft.localFallback(for: request, constrained: current)
        XCTAssertEqual(quiet.minutes, 3)
        XCTAssertEqual(quiet.offers, [.quiet])
        request.correction = "改成三分钟，眼睛酸。"
        let eyes = RestDraft.localFallback(for: request, constrained: current)
        XCTAssertEqual(eyes.offers.first, .view)
        XCTAssertFalse(eyes.wantsStretch)
        current.setFeelings([.stiff])
        request.correction = "改成三分钟，不方便远眺。"
        let stretch = RestDraft.localFallback(for: request, constrained: current)
        XCTAssertEqual(stretch.offers.first, .ease)
        XCTAssertFalse(stretch.offers.contains(.view))
        request.correction = "只想安静坐着。"
        XCTAssertEqual(RestDraft.localFallback(for: request, constrained: current).offers, [.quiet])
    }
}
