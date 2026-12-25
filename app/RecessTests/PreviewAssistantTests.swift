import XCTest
@testable import Recess

final class PreviewAssistantTests: XCTestCase {
    private let assistant = PreviewAssistant()

    private func interpret(_ note: String, minutes: Int = 3, correction: String? = nil) -> AssistanceReply {
        let draft = RestDraft(minutes: minutes, note: note)
        let reply = assistant.interpret(AssistanceRequest(draft: draft, correction: correction))
        for excerpt in [reply.card?.progress, reply.card?.nextAction].compactMap({ $0 }) {
            XCTAssertTrue(note.contains(excerpt))
        }
        return reply
    }

    func testSampleAConstraintBeatsWishAndResultRemainsUnknown() {
        let reply = interpret("脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。")
        XCTAssertEqual(reply.movement, .stay)
        XCTAssertEqual(reply.need, .tired)
        XCTAssertEqual(reply.plans.first, .quiet)
        XCTAssertFalse(reply.plans.contains(.walk))
        XCTAssertEqual(reply.card, ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条"))
        XCTAssertNil(reply.minutes)
    }

    func testSampleBNegationIsPartOfTheProgress() {
        let reply = interpret("脑子有点累，想出去走走，可电脑没人看。还没看接口，回来先检查请求。")
        XCTAssertEqual(reply.card, ReturnCard(progress: "还没看接口", nextAction: "先检查请求"))
        XCTAssertEqual(reply.plans.first, .quiet)
    }

    func testSampleCCorrectionChangesOnlyTwoFieldsAndKeepsReadingPosition() {
        let note = "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。"
        let initial = interpret(note, minutes: 5)
        XCTAssertEqual(initial.plans.first, .walk)
        XCTAssertEqual(initial.need, .stiff)
        XCTAssertEqual(initial.card, ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段"))

        let changed = interpret(note, minutes: 5, correction: "只剩一分钟，也不能出去了。")
        XCTAssertEqual(changed.minutes, 1)
        XCTAssertEqual(changed.movement, .stay)
        XCTAssertNil(changed.need)
        XCTAssertNil(changed.wantsGuide)
        XCTAssertEqual(changed.plans.first, .ease)
        XCTAssertFalse(changed.plans.contains(.walk))
        XCTAssertEqual(changed.card, initial.card)
    }

    func testSampleDRestOnlyHasNoReturnTask() {
        let reply = interpret("室友睡了，别出声。我只想在座位上安静一会儿。")
        XCTAssertEqual(reply.card, ReturnCard())
        XCTAssertEqual(reply.wantsGuide, false)
        XCTAssertEqual(reply.movement, .stay)
        XCTAssertEqual(reply.plans.first, .quiet)
    }

    func testSampleFOptInAndProgressOnly() {
        let reply = interpret("我戴着耳机，想听一段放松引导。刚写好报告标题。", minutes: 5)
        XCTAssertEqual(reply.wantsGuide, true)
        XCTAssertEqual(reply.plans.first, .guide)
        XCTAssertEqual(reply.card, ReturnCard(progress: "刚写好报告标题"))
    }

    func testRestrictionsWinEvenWithExplicitWishes() {
        let reply = interpret("我可以出去走走，也想听引导，但电脑无人照看，室友正在睡觉。")
        XCTAssertEqual(reply.movement, .stay)
        XCTAssertEqual(reply.wantsGuide, false)
        XCTAssertFalse(reply.plans.contains(.walk))
        XCTAssertFalse(reply.plans.contains(.guide))
        XCTAssertFalse(interpret("想走走，我戴着耳机。").plans.contains(.walk))
        XCTAssertFalse(interpret("不想听引导，也不能出去走走。").plans.contains(.guide))
        XCTAssertFalse(interpret("不可以走动，不愿意听引导。").plans.contains(.walk))
        XCTAssertFalse(interpret("不可以走动，不愿意听引导。").plans.contains(.guide))
    }

    func testExplicitManualRestrictionsSurviveRanking() {
        let draft = RestDraft(minutes: 3, note: "我可以出去走走，我想听引导。", movementChosen: true, soundChosen: true)
        let reply = assistant.interpret(AssistanceRequest(draft: draft))
        XCTAssertEqual(reply.movement, .walk)
        XCTAssertEqual(reply.wantsGuide, true)
        XCTAssertEqual(reply.plans, [.quiet, .view])
    }

    func testLearningTaskDoesNotSetBreakDurationOrAudio() {
        let reply = interpret("读到第 18 页，回来后想听 5 分钟课程引导。")
        XCTAssertEqual(reply.card, ReturnCard(progress: "读到第 18 页", nextAction: "想听 5 分钟课程引导"))
        XCTAssertNil(reply.minutes)
        XCTAssertNil(reply.wantsGuide)
        XCTAssertFalse(reply.plans.contains(.guide))
    }

    func testUncertainOrAmbiguousInputFallsBackToVerbatimNote() {
        XCTAssertNil(interpret("接头暗号是青柠汽水。").card)
        XCTAssertNil(interpret("有 24 条数据吗？").card)
        XCTAssertNil(interpret("写完第 3 题，读到第 21 页。").card)
        XCTAssertNil(interpret("还没写实验记录，回来先看笔记。回来再找老师。").card)
    }

    func testExplicitWholeMinutesAndManualSelection() {
        let reply = interpret("我能出去走走，只剩 1 分钟。", minutes: 5)
        XCTAssertEqual(reply.minutes, 1)
        XCTAssertEqual(reply.plans.first, .walk)
        XCTAssertNil(interpret("还剩 1.5 分钟").minutes)
        XCTAssertNil(interpret("一分钟还是三分钟").minutes)
        XCTAssertEqual(interpret("想歇三分钟。").minutes, 3)
    }
}
