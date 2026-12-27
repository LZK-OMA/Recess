import XCTest
@testable import Recess

/// 固定虚构回复，直接验证客户端采纳条件，不创建网络请求。
final class ValidationRegressionTests: XCTestCase {
    private let sampleC = "坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。"
    private let sampleE = "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。"
    private let sampleF = "我戴着耳机，想听一段放松引导。刚写好报告标题。"

    private func checked(_ note: String, _ reply: AssistanceReply, minutes: Int = 3,
                         scene: RestScene = .library) -> CheckedSuggestion? {
        let draft = RestDraft(minutes: minutes, scene: scene, note: note)
        return CheckedSuggestion(request: AssistanceRequest(draft: draft), reply: reply, online: true)
    }

    private func assertRejectedCards(_ cases: [(ReturnCard, SuggestionRejection)],
                                     request: AssistanceRequest, reply: AssistanceReply,
                                     file: StaticString = #filePath, line: UInt = #line) {
        for (card, issue) in cases {
            var invalid = reply
            invalid.card = card
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: invalid, online: true),
                                 file: file, line: line) {
                XCTAssertEqual($0 as? SuggestionRejection, issue, file: file, line: line)
            }
        }
    }

    func testSampleCFinalPeriodPreservesExactReadingPosition() throws {
        let position = "接着看教材第 42 页图 3 下面那段"
        let reply = AssistanceReply(plans: [.walk], card: ReturnCard(nextAction: position + "。"),
                                    need: .stiff, movement: .walk)
        let result = try XCTUnwrap(checked(sampleC, reply, minutes: 5, scene: .classroom))
        XCTAssertEqual(result.first, .walk)
        XCTAssertEqual(result.card, ReturnCard(nextAction: position))
    }

    func testSampleCReadingPositionStaysAnActionBeforeAndAfterCorrection() throws {
        let action = "接着看教材第 42 页图 3 下面那段"
        let card = ReturnCard(nextAction: action)
        let initial = AssistanceRequest(draft: RestDraft(minutes: 5, scene: .classroom, note: sampleC))
        let walk = AssistanceReply(plans: [.walk], card: card, need: .stiff, movement: .walk)
        let original = try CheckedSuggestion(validating: initial, reply: walk, online: true)
        XCTAssertEqual(original.first, .walk)
        XCTAssertEqual(original.card, card)

        var current = original.conditions
        current.note = sampleC
        let revision = AssistanceRequest(draft: current, correction: "只剩一分钟，也不能出去了。")
        let stay = AssistanceReply(plans: [.ease], card: card, movement: .stay, minutes: 1)
        let revised = try CheckedSuggestion(validating: revision, reply: stay, online: true)
        XCTAssertEqual(revised.card, card)
        XCTAssertEqual(revised.conditions.minutes, 1)
        XCTAssertFalse(revised.conditions.canLeave)
        XCTAssertFalse(revised.conditions.wantsGuide)

        for (request, reply) in [(initial, walk), (revision, stay)] {
            assertRejectedCards([
                (ReturnCard(progress: "第 42 页图 3", nextAction: action), .progressMismatch(.partialClause)),
                (ReturnCard(progress: action), .progressMismatch(.wrongRole)),
                (ReturnCard(progress: "回来" + action, nextAction: action), .progressMismatch(.wrongRole)),
                (ReturnCard(nextAction: "接着看教材第 42 页图 3"), .actionMismatch(.partialClause)),
                (ReturnCard(nextAction: "接着看教材第 42 页图 2 下面那段"), .actionMismatch(.outsideSource)),
                (ReturnCard(nextAction: "接着看教材第 43 页图 3 下面那段"), .actionMismatch(.outsideSource))
            ], request: request, reply: reply)
        }
        assertRejectedCards([
            (ReturnCard(progress: "只剩一分钟", nextAction: action), .progressMismatch(.outsideSource))
        ], request: revision, reply: stay)
    }

    func testReadingPositionCannotReplaceOrHidePreviousProgress() throws {
        let action = "接着看教材第 42 页图 3 下面那段"
        for (fact, shortened) in [("我已经看到教材第 41 页", "看到教材第 41 页"),
                                  ("刚看到了第 41 页", "看到了第 41 页"),
                                  ("还没看教材第 41 页", "看教材第 41 页")] {
            let note = "\(fact)，回来\(action)。"
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: note))
            let card = ReturnCard(progress: fact, nextAction: action)
            let reply = AssistanceReply(plans: [.quiet], card: card)
            XCTAssertEqual(try CheckedSuggestion(validating: request, reply: reply, online: true).card, card)
            let punctuated = AssistanceReply(plans: [.quiet], card: ReturnCard(
                progress: fact + "，", nextAction: action + "。"))
            XCTAssertEqual(try CheckedSuggestion(validating: request, reply: punctuated, online: true).card, card)
            assertRejectedCards([
                (ReturnCard(nextAction: action), .progressMismatch(.missing)),
                (ReturnCard(progress: shortened, nextAction: action), .progressMismatch(.partialClause)),
                (ReturnCard(progress: "第 41 页", nextAction: action), .progressMismatch(.partialClause)),
                (ReturnCard(progress: "回来" + action, nextAction: fact), .progressMismatch(.wrongRole)),
                (ReturnCard(progress: fact, nextAction: "接着看教材第 41 页图 3 下面那段"), .actionMismatch(.outsideSource)),
                (ReturnCard(progress: fact, nextAction: "接着看教材第 42 页图 3"), .actionMismatch(.partialClause)),
                (ReturnCard(progress: fact), .actionMismatch(.missing))
            ], request: request, reply: reply)
        }
    }

    func testV3PlannedAppendixNeedsBothTheIntentAndTheCompleteObject() throws {
        let action = "我打算找出共 6 页的附录"
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, scene: .library, note: action + "。"))
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: action + "。"))
        let accepted = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(accepted.card, ReturnCard(nextAction: action))
        assertRejectedCards([
            (ReturnCard(nextAction: "打算找出共 6 页的附录"), .actionMismatch(.partialClause)),
            (ReturnCard(nextAction: "我打算找出共 6 页"), .actionMismatch(.partialClause)),
            (ReturnCard(nextAction: "我打算找出共 8 页的附录"), .actionMismatch(.outsideSource)),
            (ReturnCard(progress: "共 6 页", nextAction: action), .progressMismatch(.partialClause))
        ], request: request, reply: reply)
    }

    func testFutureStudyActionRetainsItsIntentAndDoesNotAddEyeRest() throws {
        let action = "我打算查眼睛酸的原因"
        let request = AssistanceRequest(draft: RestDraft(minutes: 5, note: "坐久了，\(action)。"))
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: action))
        let checked = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(checked.conditions.combination, .shoulders)
        XCTAssertEqual(checked.card, reply.card)
        assertRejectedCards([
            (ReturnCard(), .emptyCard),
            (ReturnCard(progress: action), .actionMismatch(.wrongRole)),
            (ReturnCard(nextAction: "查眼睛酸的原因"), .actionMismatch(.partialClause)),
            (ReturnCard(nextAction: "我打算查眼睛酸"), .actionMismatch(.partialClause))
        ], request: request, reply: reply)
    }

    func testComputerSupervisionCorrectionRejectsUnchangedWalkingPermission() throws {
        let draft = RestDraft(minutes: 5, need: .stiff, canLeave: true, wantsWalk: true, note: sampleC)
        let request = AssistanceRequest(draft: draft, correction: "电脑需要照看。")
        let card = ReturnCard(nextAction: "接着看教材第 42 页图 3 下面那段")
        var reply = AssistanceReply(plans: [.walk, .quiet], card: card, movement: .stay)
        let checked = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertFalse(checked.conditions.canLeave)
        XCTAssertTrue(checked.conditions.watchingComputer)
        XCTAssertFalse(checked.conditions.offers.contains(.walk))
        XCTAssertEqual(checked.conditions.combination, .shoulders)
        for movement: MovementIntent? in [.walk, nil] {
            reply.movement = movement
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true)) {
                XCTAssertEqual($0 as? SuggestionRejection, .movementMismatch)
            }
        }
    }

    func testOnlineCorrectionsEnforceWalkingAndViewRefusals() throws {
        let refusal = "可以离座，我不想去散步。"
        let walk = AssistanceReply(plans: [.walk], card: ReturnCard(), movement: .walk,
                                   schedule: .single(.walk, minutes: 5))
        XCTAssertNil(checked(refusal, walk, minutes: 5))
        let walking = RestDraft(minutes: 5, canLeave: true, wantsWalk: true, note: "可以离座，想去散步。")
        let stop = AssistanceRequest(draft: walking, correction: refusal)
        let stay = AssistanceReply(plans: [.quiet], card: ReturnCard(), movement: .stay)
        let corrected = try CheckedSuggestion(validating: stop, reply: stay, online: true)
        XCTAssertFalse(corrected.conditions.offers.contains(.walk))
        XCTAssertNil(CheckedSuggestion(request: stop, reply: walk, online: true))

        let seated = RestDraft(minutes: 5, need: .stiff, note: "坐久了，眼睛酸。", verifiedEyes: true)
        let change = AssistanceRequest(draft: seated, correction: "改成三分钟，不方便远眺。")
        var reply = AssistanceReply(plans: [.ease], card: ReturnCard(), minutes: 3)
        let revised = try CheckedSuggestion(validating: change, reply: reply, online: true)
        XCTAssertTrue(revised.conditions.excludesView)
        XCTAssertFalse(revised.conditions.routine(for: .ease).hasView)
        reply.schedule = RestRoutine(steps: [RestStep(plan: .ease, seconds: 60), RestStep(plan: .view, seconds: 120)])
        XCTAssertNil(CheckedSuggestion(request: change, reply: reply, online: true))
    }

    func testOnlinePlannedCompletionRequiresNextAction() throws {
        let action = "我计划写完实验报告"
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: action))
        XCTAssertEqual(try XCTUnwrap(checked(action, reply)).card, reply.card)
        XCTAssertNil(checked(action, AssistanceReply(plans: [.quiet], card: ReturnCard(progress: action))))
        XCTAssertNil(checked(action, AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "写完实验报告"))))
        let fact = "计划书写好了"
        let both = ReturnCard(progress: fact, nextAction: action)
        XCTAssertEqual(checked("\(fact)，\(action)。", AssistanceReply(plans: [.quiet], card: both))?.card, both)
    }

    func testSampleETrailingSeparatorsPreserveBothFieldsAndRestriction() throws {
        let card = ReturnCard(progress: "接口有 10 条，", nextAction: "看看筛完剩几条。")
        let reply = AssistanceReply(plans: [.quiet, .view], card: card, need: .tired, movement: .stay)
        let result = try XCTUnwrap(checked(sampleE, reply))
        XCTAssertEqual(result.card, ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条"))
        XCTAssertFalse(result.conditions.canLeave)
    }

    func testSampleEOmittedNeedUsesExplicitFatigueForHistoryMatching() throws {
        let card = ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条")
        let reply = AssistanceReply(plans: [.quiet, .view], card: card, movement: .stay)
        let result = try XCTUnwrap(checked(sampleE, reply))
        XCTAssertEqual(result.conditions.need, .tired)
        XCTAssertEqual(result.conditions.scene, .library)
        XCTAssertEqual(result.conditions.minutes, 3)
    }

    func testCurrentCountAndFutureCheckRemainSeparateAcrossWordingAndPunctuation() throws {
        let examples = [
            ("接口有 10 条", "回来看看筛完剩几条"),
            ("查询返回十条记录", "回来后核对过滤后还有多少条"),
            ("清单共 18 行", "休息完检查去重后的行数"),
            ("表里有 7 行", "稍后核对剩 3 行的数据")
        ]
        for (fact, action) in examples {
            let note = "想出去走走，可电脑没人看。\(fact)；\n\(action)！"
            let card = ReturnCard(progress: fact, nextAction: action)
            let reply = AssistanceReply(plans: [.walk, .quiet], card: card, movement: .walk)
            let result = try XCTUnwrap(checked(note, reply), action)
            XCTAssertEqual(result.card, card)
            XCTAssertFalse(result.conditions.canLeave)
            XCTAssertEqual(result.first, .quiet)
        }
    }

    func testCountCannotBeOmittedShortenedJoinedOrTakenFromAnotherClause() {
        let fact = "接口有 10 条"
        let action = "回来看看筛完剩几条"
        let invalid: [String?] = [nil, "10 条", "有 10 条", "接口有10条", "接口有 1 条", "接口有 10",
                                  "可电脑没人看", "看看筛完剩几条", fact + "，" + action]
        for value in invalid {
            let card = ReturnCard(progress: value, nextAction: action)
            XCTAssertNil(checked(sampleE, AssistanceReply(plans: [.quiet], card: card)))
        }
        for card in [ReturnCard(progress: action, nextAction: fact), ReturnCard(progress: fact),
                     ReturnCard(progress: fact, nextAction: "筛完剩几条")] {
            XCTAssertNil(checked(sampleE, AssistanceReply(plans: [.quiet], card: card)))
        }
    }

    func testSwappedActionWithoutLeadAndConflictingCountsHaveDistinctCauses() {
        let examples: [(String, ReturnCard, SuggestionRejection.ProgressIssue)] = [
            (sampleE, ReturnCard(progress: "看看筛完剩几条", nextAction: "接口有 10 条"), .wrongRole),
            ("清单有 7 行，表格有 9 行。", ReturnCard(progress: "清单有 7 行"), .conflictingFacts)
        ]
        for (note, card, issue) in examples {
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: note))
            let reply = AssistanceReply(plans: [.quiet], card: card)
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true)) {
                XCTAssertEqual($0 as? SuggestionRejection, .progressMismatch(issue))
            }
        }
    }

    func testV2PlannedCountCannotReplaceTheObservedCountOrLoseItsObject() throws {
        let fact = "表里有 7 行"
        let action = "稍后核对剩 3 行的数据"
        let request = AssistanceRequest(draft: RestDraft(minutes: 3, scene: .library, note: fact + "，" + action + "。"))
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: fact + "，", nextAction: action + "。"))
        let accepted = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(accepted.card, ReturnCard(progress: fact, nextAction: action))
        assertRejectedCards([
            (ReturnCard(progress: action), .progressMismatch(.wrongRole)),
            (ReturnCard(progress: action, nextAction: fact), .progressMismatch(.wrongRole)),
            (ReturnCard(progress: "剩 3 行", nextAction: action), .progressMismatch(.partialClause)),
            (ReturnCard(progress: fact, nextAction: "核对剩 3 行的数据"), .actionMismatch(.partialClause)),
            (ReturnCard(progress: fact, nextAction: "稍后核对剩 3 行"), .actionMismatch(.partialClause)),
            (ReturnCard(progress: fact), .actionMismatch(.missing))
        ], request: request, reply: reply)
    }

    func testFutureTaskCannotGrantSound() {
        let audio = "稍后想听 5 分钟课程引导"
        let reply = AssistanceReply(plans: [.guide], card: ReturnCard(nextAction: audio), wantsGuide: true)
        XCTAssertNil(checked(audio, reply, minutes: 5))
    }

    func testPlanningPrefixesCannotTurnACountIntoAnObservedFact() throws {
        for action in ["稍后复核剩 3 行的数据", "待会儿比对有 8 条记录的表格", "我打算找出共 6 页的附录"] {
            let future = ReturnCard(nextAction: action)
            let asAction = AssistanceReply(plans: [.quiet], card: future)
            XCTAssertEqual(try XCTUnwrap(checked(action, asAction)).card, future)
            let asFact = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: action))
            XCTAssertNil(checked(action, asFact))
        }
        let done = ReturnCard(progress: "准备工作完成了")
        let reply = AssistanceReply(plans: [.quiet], card: done)
        XCTAssertEqual(try XCTUnwrap(checked("准备工作完成了。", reply)).card, done)
    }

    func testSampleFProgressOnlyCanEndWithPeriod() throws {
        let reply = AssistanceReply(plans: [.guide], card: ReturnCard(progress: "刚写好报告标题。"),
                                    wantsGuide: true)
        let result = try XCTUnwrap(checked(sampleF, reply, minutes: 5, scene: .dorm))
        XCTAssertEqual(result.first, .guide)
        XCTAssertEqual(result.card, ReturnCard(progress: "刚写好报告标题"))
    }

    func testOnlyMatchingEchoOfSelectedDurationIsAllowed() throws {
        let card = ReturnCard(progress: "刚写好报告标题")
        var reply = AssistanceReply(plans: [.guide], card: card, wantsGuide: true, minutes: 5)
        let result = try XCTUnwrap(checked(sampleF, reply, minutes: 5, scene: .dorm))
        XCTAssertEqual(result.conditions.minutes, 5)
        reply.minutes = 3
        XCTAssertNil(checked(sampleF, reply, minutes: 5, scene: .dorm))
    }

    func testG4QuestionAcceptsNoTaskAndNeverAnInventedAnswer() throws {
        let empty = AssistanceReply(plans: [.quiet], card: ReturnCard())
        XCTAssertEqual(try XCTUnwrap(checked("结果到底有几条？", empty)).card, ReturnCard())
        let answer = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: "结果有 5 条"))
        XCTAssertNil(checked("结果到底有几条？", answer))
    }

    func testG5DeferralIsNeitherProgressNorAnInstructionToResume() throws {
        let empty = AssistanceReply(plans: [.quiet], card: ReturnCard())
        let deferral = AssistanceRequest(draft: RestDraft(minutes: 3, note: "先歇一下，回来再说。"))
        XCTAssertEqual(try CheckedSuggestion(validating: deferral, reply: empty, online: true).card, ReturnCard())
        assertRejectedCards([
            (ReturnCard(nextAction: "再说"), .actionMismatch(.partialClause)),
            (ReturnCard(nextAction: "回来再说"), .actionMismatch(.wrongRole)),
            (ReturnCard(progress: "回来再说"), .progressMismatch(.wrongRole)),
            (ReturnCard(nextAction: "先歇一下"), .actionMismatch(.wrongRole))
        ], request: deferral, reply: empty)
        let card = ReturnCard(nextAction: "核对表格第二列")
        let reply = AssistanceReply(plans: [.quiet], card: card)
        let updated = deferral.draft.note + "回来核对表格第二列。"
        XCTAssertEqual(try XCTUnwrap(checked(updated, reply)).card, card)
    }

    func testEmptyCardCannotHideUnknownTextOrTasks() {
        let reply = AssistanceReply(plans: [.quiet], card: ReturnCard())
        for note in ["接头暗号是青柠汽水。", sampleC, sampleE, sampleF,
                     "还没看接口，回来再说。", "结果到底有几条？回来先检查请求。",
                     "先歇一下，回来再说。回来核对表格第二列。"] {
            XCTAssertNil(checked(note, reply), note)
        }
    }

    func testPunctuationToleranceCannotDropNegationDigitsOrClauseEnd() {
        let note = "还没看第 12 页，回来核对图 3 下方的说明。"
        for card in [ReturnCard(progress: "看第 12 页，", nextAction: "核对图 3 下方的说明。"),
                     ReturnCard(progress: "还没看第 2 页", nextAction: "核对图 3 下方的说明"),
                     ReturnCard(progress: "还没看第 12 页", nextAction: "核对图 3"),
                     ReturnCard(progress: "核对图 3 下方的说明", nextAction: "还没看第 12 页")] {
            XCTAssertNil(checked(note, AssistanceReply(plans: [.quiet], card: card)))
        }
    }

    func testG1NeitherExplicitClauseMayBeLostOrSwapped() throws {
        let note = "头有点发沉。还没跑通第 17 组实验，稍后重试第 17 组。"
        let progress = "还没跑通第 17 组实验"
        let action = "稍后重试第 17 组"
        let full = ReturnCard(progress: progress, nextAction: action)
        var reply = AssistanceReply(plans: [.view], card: full, need: .tired, reasonQuote: "头有点发沉")
        XCTAssertEqual(try XCTUnwrap(checked(note, reply)).card, full)
        for card in [ReturnCard(progress: progress), ReturnCard(nextAction: action),
                     ReturnCard(progress: action, nextAction: progress)] {
            reply.card = card
            XCTAssertNil(checked(note, reply))
        }
    }

    func testG1VX2AndVX3RequireTheEntirePlannedAction() throws {
        let cases: [(String, String?, String, String)] = [
            ("头有点发沉。还没跑通第 17 组实验，稍后重试第 17 组。",
             "还没跑通第 17 组实验", "稍后重试第 17 组", "重试第 17 组"),
            ("表里有 7 行，稍后核对剩 3 行的数据。", "表里有 7 行", "稍后核对剩 3 行的数据", "核对剩 3 行的数据"),
            ("我打算找出共 6 页的附录。", nil, "我打算找出共 6 页的附录", "找出共 6 页的附录")
        ]
        for (note, fact, action, shortened) in cases {
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: note))
            let full = ReturnCard(progress: fact, nextAction: action)
            var reply = AssistanceReply(plans: [.quiet], card: full)
            XCTAssertEqual(try CheckedSuggestion(validating: request, reply: reply, online: true).card, full)
            reply.card = ReturnCard(progress: fact, nextAction: shortened)
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true)) {
                XCTAssertEqual($0 as? SuggestionRejection, .actionMismatch(.partialClause))
            }
        }
    }

    func testActionFailuresSeparateOmissionsChangedDigitsWrongRoleAndHiddenNegation() {
        let note = "表里有 7 行，稍后核对剩 3 行的数据。"
        let cases: [(String, ReturnCard, SuggestionRejection.ActionIssue)] = [
            (note, ReturnCard(progress: "表里有 7 行"), .missing),
            (note, ReturnCard(progress: "表里有 7 行", nextAction: "稍后核对剩 7 行的数据"), .outsideSource),
            (note, ReturnCard(progress: "表里有 7 行", nextAction: note), .multipleClauses),
            (note, ReturnCard(progress: "表里有 7 行", nextAction: "表里有 7 行"), .wrongRole),
            ("我打算找出共 6 页的附录。", ReturnCard(progress: "我打算找出共 6 页的附录"), .wrongRole),
            ("稍后先不要提交第 17 组。", ReturnCard(nextAction: "提交第 17 组"), .partialClause),
            ("稍后先不要提交第 17 组。", ReturnCard(nextAction: "稍后先提交第 17 组"), .outsideSource)
        ]
        for (source, card, issue) in cases {
            let request = AssistanceRequest(draft: RestDraft(minutes: 3, note: source))
            let reply = AssistanceReply(plans: [.quiet], card: card)
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true)) {
                XCTAssertEqual($0 as? SuggestionRejection, .actionMismatch(issue))
            }
        }
    }

    func testModelCannotGrantPermissionFromNegationOrEquipmentAlone() {
        let guide = AssistanceReply(plans: [.guide, .quiet], card: ReturnCard(), wantsGuide: true)
        for note in ["我没有想听放松引导。", "我不是很想听引导。", "我戴着耳机。"] {
            let result = checked(note, guide)
            XCTAssertNotEqual(result?.conditions.wantsGuide, true, note)
            XCTAssertNotEqual(result?.first, .guide, note)
        }
        let walk = AssistanceReply(plans: [.walk, .quiet], card: ReturnCard(), movement: .walk)
        XCTAssertNotEqual(checked("想出去走走。", walk)?.conditions.canLeave, true)
    }
}
