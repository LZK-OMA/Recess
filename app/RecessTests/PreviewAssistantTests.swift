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
        for restriction in ["电脑需要照看", "可电脑得有人看着", "我的电脑要照看", "电脑无人照看"] {
            let restricted = interpret("我可以出去走走，\(restriction)。")
            XCTAssertEqual(restricted.movement, .stay, restriction)
            XCTAssertFalse(restricted.plans.contains(.walk), restriction)
        }
        XCTAssertEqual(interpret("我可以出去走走。回来检查电脑需要照看的时间。").movement, .walk)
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

    func testNegatedStiffnessDoesNotAddAStretchToEyeRest() {
        for phrase in ["肩膀并没有发僵", "肩膀没发僵", "肩膀没有觉得发僵", "肩膀不僵硬"] {
            let reply = interpret("眼睛酸，\(phrase)。", minutes: 5)
            XCTAssertEqual(reply.card, ReturnCard(), phrase)
            XCTAssertEqual(reply.routineSignals.stiff, false, phrase)
            XCTAssertEqual(reply.routineSignals.eyes, true, phrase)
            XCTAssertNil(reply.need, phrase)
            XCTAssertEqual(reply.plans.first, .view, phrase)
        }
        XCTAssertEqual(interpret("肩膀发僵，眼睛并没有发酸。").routineSignals.eyes, false)
        XCTAssertEqual(interpret("肩膀原来没发僵，现在肩膀发僵。").routineSignals.stiff, true)
    }

    func testFutureStudyClauseDoesNotDescribeCurrentNeeds() {
        for action in ["我打算查眼睛酸的原因", "稍后核对眼睛酸的原因", "待会儿搜索眼睛酸的原因",
                       "准备研究为什么眼睛酸", "我打算查走动和眼睛酸的关系"] {
            let reply = interpret("坐久了，\(action)。", minutes: 5)
            XCTAssertEqual(reply.card, ReturnCard(nextAction: action), action)
            XCTAssertEqual(reply.routineSignals.stiff, true, action)
            XCTAssertNil(reply.routineSignals.eyes, action)
            XCTAssertNil(reply.movement, action)
        }
        XCTAssertNil(interpret("坐久了，我打算查眼睛酸的原因。回来再复核。").card)
        XCTAssertEqual(interpret("我准备原地舒展。").movement, .stay)
        XCTAssertEqual(interpret("我打算不出去走走了。").movement, .stay)
    }

    func testUncertainOrAmbiguousInputFallsBackToVerbatimNote() {
        XCTAssertNil(interpret("接头暗号是青柠汽水。").card)
        XCTAssertNil(interpret("有 24 条数据吗？").card)
        XCTAssertNil(interpret("写完第 3 题，读到第 21 页。").card)
        XCTAssertNil(interpret("还没写实验记录，回来先看笔记。回来再找老师。").card)
    }

    func testActivityRefusalsAndReportedSpeechCannotAuthorizeLongSchedules() {
        for clause in ["眼睛酸但不想看向远处", "眼睛酸，不打算往远处看", "我不方便看远"] {
            let reply = interpret(clause + "，回来先检查请求。", minutes: 15)
            XCTAssertTrue(reply.routineSignals.rejectsView, clause)
            XCTAssertFalse(reply.plans.contains(.view), clause)
        }
        for clause in ["可以离座但不打算走动", "同学说可以离座走走", "同学说可以舒展", "室友说可以离座散步"] {
            let reply = interpret(clause + "，回来核对表格。", minutes: 15)
            XCTAssertNotEqual(reply.movement, .walk, clause)
            XCTAssertFalse(reply.plans.contains(.walk), clause)
            XCTAssertFalse(reply.plans.contains(.ease), clause)
        }
        XCTAssertEqual(interpret("我可以离座，想出去走走。", minutes: 15).plans.first, .walk)
    }

    func testWalkingRefusalOverridesPermission() {
        for phrase in ["我不想去散步", "不愿意去走走", "不打算去转转", "不太想去走两步"] {
            let reply = interpret("可以离座，\(phrase)。", minutes: 5)
            XCTAssertEqual(reply.movement, .stay, phrase)
            XCTAssertFalse(reply.plans.contains(.walk), phrase)
            XCTAssertFalse(reply.excludesStretch, phrase)
        }
        XCTAssertEqual(interpret("我可以离座，想去散步。").plans.first, .walk)
        XCTAssertEqual(interpret("可以走动，想去散步。").plans.first, .walk)
        XCTAssertNil(interpret("可以走动。").movement)
        XCTAssertNil(interpret("可以散步。").movement)
        XCTAssertEqual(interpret("我可以离座，想去散步。回来核对不想去散步的原因。").movement, .walk)
    }

    func testDistantViewRefusalIsHonoredInNotesAndCorrections() {
        for phrase in ["眼睛酸但不方便远眺", "眼睛酸，我不想远眺", "眼睛酸，不能远眺", "眼睛酸，不要再远眺"] {
            let reply = interpret(phrase)
            XCTAssertTrue(reply.routineSignals.rejectsView, phrase)
            XCTAssertFalse(reply.plans.contains(.view), phrase)
            XCTAssertEqual(reply.card, ReturnCard(), phrase)
        }
        let changed = interpret("眼睛酸。", minutes: 5, correction: "改成三分钟，不方便远眺。")
        XCTAssertEqual(changed.minutes, 3)
        XCTAssertFalse(changed.plans.contains(.view))
        XCTAssertEqual(interpret("眼睛酸，回来核对不方便远眺的原因。").plans.first, .view)
        let allowed = interpret("眼睛酸想远眺一会儿。")
        XCTAssertEqual(allowed.card, ReturnCard())
        XCTAssertEqual(allowed.plans.first, .view)
    }

    func testPlannedCompletionIsNotRecordedAsProgress() {
        for action in ["我计划写完实验报告", "计划先看完教材第 4 章", "我计划核对剩 3 行的数据"] {
            XCTAssertEqual(interpret(action).card, ReturnCard(nextAction: action), action)
        }
        for fact in ["计划已经写完了", "计划书写好了", "我写完了学习计划", "计划完成了", "计划还没写完"] {
            XCTAssertEqual(interpret(fact).card, ReturnCard(progress: fact), fact)
        }
    }

    func testSpokenDurationsRequireUnambiguousWholeBreakMinutes() {
        for phrase in ["只剩半分钟", "只剩两分钟半，不能离座", "改成 2 分钟 30 秒", "只休息三分钟又十秒"] {
            XCTAssertEqual(PreviewAssistant.requestedDuration(in: phrase), .invalid, phrase)
        }
        XCTAssertEqual(PreviewAssistant.requestedDuration(in: "回来先看两分钟半的视频。"), .unspecified)
        XCTAssertEqual(PreviewAssistant.requestedDuration(in: "改成二十七分钟。"), .minutes(27))
        XCTAssertEqual(PreviewAssistant.requestedDuration(in: "我想休息三十分钟。"), .minutes(30))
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
