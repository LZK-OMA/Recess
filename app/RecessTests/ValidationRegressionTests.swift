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

    func testSampleCFinalPeriodPreservesExactReadingPosition() throws {
        let position = "接着看教材第 42 页图 3 下面那段"
        let reply = AssistanceReply(plans: [.walk], card: ReturnCard(nextAction: position + "。"),
                                    need: .stiff, movement: .walk)
        let result = try XCTUnwrap(checked(sampleC, reply, minutes: 5, scene: .classroom))
        XCTAssertEqual(result.first, .walk)
        XCTAssertEqual(result.card, ReturnCard(nextAction: position))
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

    func testFutureCountCannotBecomeProgressOrGrantSound() {
        let note = "表里有 7 行，稍后核对剩 3 行的数据。"
        for card in [ReturnCard(progress: "稍后核对剩 3 行的数据"),
                     ReturnCard(progress: "表里有 7 行", nextAction: "核对剩 3 行的数据"),
                     ReturnCard(progress: "表里有 7 行")] {
            XCTAssertNil(checked(note, AssistanceReply(plans: [.quiet], card: card)))
        }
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

    func testG4QuestionAndG5DeferralAcceptNoTaskButNeverBecomeTasks() throws {
        let empty = AssistanceReply(plans: [.quiet], card: ReturnCard())
        for note in ["结果到底有几条？", "先歇一下，回来再说。"] {
            let result = try XCTUnwrap(checked(note, empty), note)
            XCTAssertEqual(result.card, ReturnCard())
        }
        let deferral = AssistanceReply(plans: [.quiet], card: ReturnCard(nextAction: "再说"))
        XCTAssertNil(checked("先歇一下，回来再说。", deferral))
        let answer = AssistanceReply(plans: [.quiet], card: ReturnCard(progress: "结果有 5 条"))
        XCTAssertNil(checked("结果到底有几条？", answer))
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
