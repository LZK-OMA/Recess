import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Recess

/// Exercise the wire format without creating a URLSession or requiring an API key.
final class RelayTransportTests: XCTestCase {
    private let note = "  还没看第 12 页，回来先看插图。\n"
    private let fields: [String: Any] = [
        "plans": ["quiet", "view"], "progress": "还没看第 12 页", "nextAction": "先看插图",
        "need": "tired", "movement": "stay", "wantsGuide": false, "minutes": 3,
        "reasonQuote": "电脑没人看"
    ]

    private func payload(_ request: URLRequest) throws -> [String: Any] {
        let data = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func response(_ status: Int = 200, mime: String = "application/json; charset=utf-8") -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "http://127.0.0.1:18787/v1/rest")!, statusCode: status,
                        httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime])!
    }

    func testUnspecifiedOptionsSendOnlyFourFieldsWithoutCredentials() throws {
        let draft = RestDraft(minutes: 1, note: note)
        let request = try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: draft))
        #if RECESS_FIXTURE
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:18787/v1/rest")
        #else
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:8787/v1/rest")
        #endif
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 3)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
        for header in ["Authorization", "Cookie", "Proxy-Authorization", "X-API-Key"] {
            XCTAssertNil(request.value(forHTTPHeaderField: header))
        }
        let body = try payload(request)
        XCTAssertEqual(Set(body.keys), ["note", "minutes", "movement", "sound"])
        XCTAssertEqual(body["note"] as? String, note)
        XCTAssertEqual(body["minutes"] as? Int, 1)
        XCTAssertEqual(body["movement"] as? String, "unspecified")
        XCTAssertEqual(body["sound"] as? String, "unspecified")
    }

    func testCorrectionAndExplicitSettingsUseOnlyTheWireVocabulary() throws {
        var draft = RestDraft(minutes: 5, scene: .library, need: .stiff, note: note,
                              movementChosen: true, soundChosen: true)
        let correction = "只剩一分钟，也不能出去了。"
        let request = AssistanceRequest(draft: draft, correction: correction)
        var body = try payload(DeepSeekAssistant.makeRequest(request))
        XCTAssertEqual(Set(body.keys), ["note", "minutes", "movement", "sound", "scene", "need", "correction"])
        XCTAssertEqual(body["note"] as? String, note)
        XCTAssertEqual(body["minutes"] as? Int, 5)
        XCTAssertEqual(body["scene"] as? String, "library")
        XCTAssertEqual(body["need"] as? String, "stiff")
        XCTAssertEqual(body["movement"] as? String, "stay")
        XCTAssertEqual(body["sound"] as? String, "silent")
        XCTAssertEqual(body["correction"] as? String, correction)
        draft.canLeave = true
        body = try payload(DeepSeekAssistant.makeRequest(AssistanceRequest(draft: draft)))
        XCTAssertEqual(body["movement"] as? String, "canLeave")
        draft.wantsWalk = true
        draft.wantsGuide = true
        body = try payload(DeepSeekAssistant.makeRequest(AssistanceRequest(draft: draft)))
        XCTAssertEqual(body["movement"] as? String, "walk")
        XCTAssertEqual(body["sound"] as? String, "guide")
    }

    func testEveryMinuteIsTransmittedWithoutSendingLocalSelectionOrHistory() throws {
        for minutes in 1...30 {
            var draft = RestDraft(minutes: minutes, note: note)
            draft.setFeelings([.eyes, .stiff])
            let request = AssistanceRequest(draft: draft)
            let body = try payload(DeepSeekAssistant.makeRequest(request))
            XCTAssertEqual(body["minutes"] as? Int, minutes)
            XCTAssertEqual(Set(body.keys), ["minutes", "note", "movement", "sound"])
        }
    }

    func testRejectsUnsupportedTimeAndBlankTextBeforeTransmission() {
        for minutes in [nil, -1, 0, 31, Int.max] as [Int?] {
            let request = AssistanceRequest(draft: RestDraft(minutes: minutes, note: note))
            XCTAssertThrowsError(try DeepSeekAssistant.makeRequest(request))
        }
        let blank = RestDraft(minutes: 1, note: " \n\t")
        XCTAssertThrowsError(try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: blank)))
        let draft = RestDraft(minutes: 3, note: note)
        XCTAssertThrowsError(try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: draft, correction: "\n ")))
    }

    func testLimitCountsEncodedBytesIncludingJSONOverhead() throws {
        func request(_ note: String) throws -> URLRequest {
            try DeepSeekAssistant.makeRequest(AssistanceRequest(draft: RestDraft(minutes: 3, note: note)))
        }
        let overhead = try XCTUnwrap(request("a").httpBody).count - 1
        let exactly = String(repeating: "a", count: 8192 - overhead)
        XCTAssertEqual(try request(exactly).httpBody?.count, 8192)
        XCTAssertThrowsError(try request(exactly + "a"))
        XCTAssertThrowsError(try request(String(repeating: "字", count: 3000)))
    }

    func testDecodesStructuredCardAndExplicitEmptyCard() throws {
        let data = try JSONSerialization.data(withJSONObject: fields)
        let result = try DeepSeekAssistant.decode(data, response: response())
        XCTAssertEqual(result.plans, [.quiet, .view])
        XCTAssertEqual(result.card, ReturnCard(progress: "还没看第 12 页", nextAction: "先看插图"))
        XCTAssertEqual(result.need, .tired)
        XCTAssertEqual(result.movement, .stay)
        XCTAssertEqual(result.wantsGuide, false)
        XCTAssertEqual(result.minutes, 3)
        XCTAssertEqual(result.reasonQuote, "电脑没人看")

        var empty = fields
        for name in fields.keys where name != "plans" { empty[name] = NSNull() }
        let onlyConditions = try DeepSeekAssistant.decode(JSONSerialization.data(withJSONObject: empty),
                                                           response: response())
        XCTAssertEqual(onlyConditions.card, ReturnCard())
        XCTAssertNil(onlyConditions.wantsGuide)
        XCTAssertNil(onlyConditions.reasonQuote)
    }

    func testHTTPErrorAndTimeoutCannotMasqueradeAsAValidResponse() throws {
        let data = try JSONSerialization.data(withJSONObject: fields)
        for status in [201, 302, 400, 403, 429, 502] {
            XCTAssertThrowsError(try DeepSeekAssistant.decode(data, response: response(status))) { error in
                guard case DeepSeekAssistant.Failure.unavailable = error else {
                    return XCTFail("Unexpected HTTP error for \(status)")
                }
            }
        }
        XCTAssertThrowsError(try DeepSeekAssistant.decode(data, response: response(504))) { error in
            guard case DeepSeekAssistant.Failure.relayTimeout = error else {
                return XCTFail("A relay timeout must be distinguishable from the client deadline")
            }
        }
    }

    func testRelayExampleUsesVerifiedSplitAndPreservesStudyCard() throws {
        // Keep the earlier 1+2+7 allocation valid alongside newer examples.
        let draft = RestDraft(minutes: 10, note: "坐久了，眼睛酸，想原地舒展。刚写好摘要，回来核对目录。",
                              movementChosen: true, soundChosen: true)
        let json = """
        {"plans":["ease","quiet"],"progress":"刚写好摘要","nextAction":"核对目录","need":"stiff",
         "movement":"stay","wantsGuide":null,"minutes":null,"reasonQuote":"想原地舒展",
         "schedule":[{"plan":"ease","minutes":1},{"plan":"view","minutes":2},{"plan":"quiet","minutes":7}]}
        """
        let reply = try DeepSeekAssistant.decode(Data(json.utf8), response: response())
        let checked = try CheckedSuggestion(validating: AssistanceRequest(draft: draft), reply: reply, online: true)
        XCTAssertEqual(checked.card, ReturnCard(progress: "刚写好摘要", nextAction: "核对目录"))
        XCTAssertEqual(checked.first, .ease)
        XCTAssertEqual(checked.conditions.routine(for: checked.first).steps.map(\.seconds), [60, 120, 420])
    }

    func testQuietCorrectionRequiresAnExplicitSoundVetoAndPreservesBothFields() throws {
        let draft = RestDraft(minutes: 5, scene: .library, need: .stiff,
                              note: "盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。")
        let request = AssistanceRequest(draft: draft, correction: "我不想动了，只想安静坐着")
        let json = """
        {"plans":["quiet"],"progress":"登录页面写好了","nextAction":"继续调试登录接口","need":"quiet",
         "movement":"stay","wantsGuide":false,"minutes":null,"reasonQuote":"只想安静坐着",
         "schedule":[{"plan":"quiet","minutes":5}]}
        """
        var reply = try DeepSeekAssistant.decode(Data(json.utf8), response: response())
        let checked = try CheckedSuggestion(validating: request, reply: reply, online: true)
        XCTAssertEqual(checked.card, ReturnCard(progress: "登录页面写好了", nextAction: "继续调试登录接口"))
        XCTAssertEqual(checked.conditions.offers, [.quiet])
        XCTAssertTrue(checked.conditions.soundChosen)
        XCTAssertFalse(checked.conditions.wantsGuide || checked.conditions.canLeave)
        XCTAssertEqual(checked.conditions.routine(for: checked.first), .single(.quiet, minutes: 5))
        for flag: Bool? in [nil, true] {
            reply.wantsGuide = flag
            XCTAssertThrowsError(try CheckedSuggestion(validating: request, reply: reply, online: true)) {
                XCTAssertEqual($0 as? SuggestionRejection, flag == nil ? .soundMissing : .soundMismatch)
            }
        }
    }

    func testSeatedFifteenMinuteCombinationKeepsTheReportCardAndRejectsInvalidCandidates() throws {
        let draft = RestDraft(minutes: 15, scene: .study,
                              note: "眼睛酸，肩膀有点僵。想走走，可电脑没人看。刚写好报告，回来检查图表。")
        let json = """
        {"plans":["ease","quiet"],"progress":"刚写好报告","nextAction":"检查图表","need":"stiff",
         "movement":"stay","wantsGuide":null,"minutes":null,"reasonQuote":"可电脑没人看",
         "schedule":[{"plan":"ease","minutes":2},{"plan":"view","minutes":3},{"plan":"quiet","minutes":10}]}
        """
        let reply = try DeepSeekAssistant.decode(Data(json.utf8), response: response())
        let checked = try CheckedSuggestion(validating: AssistanceRequest(draft: draft), reply: reply, online: true)
        XCTAssertFalse(checked.conditions.canLeave || checked.conditions.wantsGuide)
        XCTAssertEqual(checked.card, ReturnCard(progress: "刚写好报告", nextAction: "检查图表"))
        XCTAssertEqual(checked.conditions.routine(for: checked.first).steps.map(\.seconds), [120, 180, 600])
        let invalid = json.replacingOccurrences(of: #"["ease","quiet"]"#, with: #"["ease","stay"]"#)
        XCTAssertThrowsError(try DeepSeekAssistant.decode(Data(invalid.utf8), response: response()))
    }

    func testWireScheduleUsesWholeMinutesAndCannotSmuggleFieldsOrLongActivities() throws {
        func decode(_ value: Any) throws -> AssistanceReply {
            var object = fields
            object["plans"] = ["ease", "quiet"]
            object["minutes"] = NSNull()
            object["schedule"] = value
            return try DeepSeekAssistant.decode(JSONSerialization.data(withJSONObject: object), response: response())
        }
        let stretch: [String: Any] = ["plan": "ease", "minutes": 2]
        let view: [String: Any] = ["plan": "view", "minutes": 3]
        let rest: [String: Any] = ["plan": "quiet", "minutes": 10]
        let valid = try decode([stretch, view, rest])
        XCTAssertEqual(valid.schedule?.steps.map(\.seconds), [120, 180, 600])
        let invalid: [Any] = [
            NSNull(), [], [view, rest], [stretch, stretch, rest], [stretch, view, view, rest],
            [["plan": "ease", "minutes": true]], [["plan": "ease", "minutes": 1.5]],
            [["plan": "ease", "minutes": Int.max]], [["plan": "ease", "minutes": 0]],
            [["plan": "ease", "minutes": 30]], [["plan": "ease", "seconds": 1]],
            [["plan": "ease", "minutes": 1, "extra": 0]], [stretch, ["plan": "guide", "minutes": 3]]
        ]
        for value in invalid { XCTAssertThrowsError(try decode(value), "\(value)") }
    }

    func testRejectsMalformedOversizedOrMislabeledResponses() throws {
        let data = try JSONSerialization.data(withJSONObject: fields)
        XCTAssertThrowsError(try DeepSeekAssistant.decode(data, response: response(mime: "text/plain")))
        XCTAssertThrowsError(try DeepSeekAssistant.decode(Data("{".utf8), response: response()))
        XCTAssertThrowsError(try DeepSeekAssistant.decode(Data("[]".utf8), response: response()))
        var padded = data
        padded.append(Data(repeating: 32, count: 65_537 - data.count))
        XCTAssertThrowsError(try DeepSeekAssistant.decode(padded, response: response()))
    }

    func testRejectsUnknownFieldsMissingKeysInvalidPlansAndWrongTypes() throws {
        let changes: [String: Any] = [
            "history": ["quiet"], "plans": ["walk", "imaginary"], "movement": "canLeave",
            "need": "other", "minutes": 1.5, "wantsGuide": "true", "progress": "  ",
            "nextAction": 42, "reasonQuote": "\n"
        ]
        var malformed = changes.map { key, value -> [String: Any] in
            var object = fields
            object[key] = value
            return object
        }
        malformed.append(fields.filter { $0.key != "reasonQuote" })
        for plans in [[], ["timer"], ["quiet", "quiet"]] {
            var object = fields
            object["plans"] = plans
            malformed.append(object)
        }
        for object in malformed {
            let data = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try DeepSeekAssistant.decode(data, response: response()))
        }
    }
}
