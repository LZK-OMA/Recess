import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Recess

/// All credentials, HTTP responses and transports in these tests are synthetic.
final class TongjiAssistantTests: XCTestCase {
    private let token = "fictional-recess-test-token"
    private let draft = RestDraft(minutes: 5, scene: .library,
        note: "盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。")
    private let initial = """
    {"plans":["ease","quiet"],"progress":"登录页面写好了","nextAction":"继续调试登录接口","need":"stiff",
     "movement":"stay","wantsGuide":null,"minutes":null,"reasonQuote":"肩膀也有点僵",
     "schedule":[{"plan":"ease","minutes":1},{"plan":"view","minutes":2},{"plan":"quiet","minutes":2}]}
    """
    private let correction = """
    {"plans":["quiet"],"progress":"登录页面写好了","nextAction":"继续调试登录接口","need":"quiet",
     "movement":"stay","wantsGuide":false,"minutes":null,"reasonQuote":"只想安静坐着",
     "schedule":[{"plan":"quiet","minutes":5}]}
    """

    private func response(_ status: Int = 200, mime: String = "application/json") -> HTTPURLResponse {
        HTTPURLResponse(url: TongjiAssistant.endpoint, statusCode: status, httpVersion: nil,
                        headerFields: ["Content-Type": mime])!
    }

    private func envelope(_ content: String, finish: String = "stop") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "choices": [["finish_reason": finish, "message": ["content": content]]]
        ])
    }

    func testEachApprovedTurnSendsOneRestrictedPOSTAndChecksBothStudyFields() async throws {
        var requests = [URLRequest]()
        let service = TongjiAssistant(loadKey: { "\u{FEFF}\(self.token)\n" }) { request in
            requests.append(request)
            return (try self.envelope(requests.count == 1 ? self.initial : self.correction), self.response())
        }
        let first = try await service.checkedSuggestion(AssistanceRequest(draft: draft), mode: .off, online: true)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(first.conditions.routine(for: first.first), .shouldersAndEyes)
        XCTAssertEqual(first.card, ReturnCard(progress: "登录页面写好了", nextAction: "继续调试登录接口"))
        var current = first.conditions
        current.resetSchedule()
        current.note = draft.note
        let adjustment = "我不想动了，只想安静坐着"
        let next = try await service.checkedSuggestion(AssistanceRequest(draft: current, correction: adjustment),
                                                       mode: .off, online: true)
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(next.conditions.routine(for: next.first), .single(.quiet, minutes: 5))
        XCTAssertFalse(next.conditions.canLeave || next.conditions.wantsGuide)
        XCTAssertTrue(next.conditions.soundChosen)
        XCTAssertEqual(next.card, first.card)

        for (index, request) in requests.enumerated() {
            XCTAssertEqual(request.url?.absoluteString, "https://agi.tongji.edu.cn/v1/chat/completions")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + token)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertFalse(request.httpShouldHandleCookies)
            let data = try XCTUnwrap(request.httpBody)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(token))
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(body.keys), ["model", "reasoning_effort", "stream", "max_tokens", "messages"])
            XCTAssertEqual(body["model"] as? String, "DeepSeek-V4.1-Flash")
            let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
            XCTAssertEqual(messages.compactMap { $0["role"] }, ["system", "user"])
            let payload = try XCTUnwrap(messages.last?["content"])
            let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
            var fields: Set<String> = ["note", "scene", "minutes", "movement", "sound"]
            if index == 1 { fields.formUnion(["correction", "need"]) }
            XCTAssertEqual(Set(values.keys), fields)
            XCTAssertEqual(values["note"] as? String, draft.note)
            XCTAssertEqual(values["minutes"] as? Int, 5)
            XCTAssertEqual(values["correction"] as? String, index == 0 ? nil : adjustment)
        }
    }

    func testProjectFileRotationEmptyAndRemovalTakeEffectWithoutRelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("api.md")
        let inferred = try TongjiKey.projectDocument(
            source: directory.appendingPathComponent("app/Recess/Domain/TongjiKey.swift").path,
            schemePath: nil)
        XCTAssertEqual(inferred.path, url.path)
        XCTAssertEqual(try TongjiKey.projectDocument(source: "", schemePath: directory.path + "/app/../api.md").path,
                       url.path)
        var headers = [String]()
        let client = TongjiAssistant(loadKey: { try TongjiKey.readDocument(url) }) { request in
            headers.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
            return (try self.envelope(self.initial), self.response())
        }
        let request = AssistanceRequest(draft: draft)
        for value in [token, token + "-updated"] {
            try Data((value + "\n").utf8).write(to: url, options: .atomic)
            _ = try await client.analyze(request)
            XCTAssertEqual(headers.last, "Bearer " + value)
        }
        for expected in [TongjiKey.Failure.empty, .invalidFormat, .missing] {
            switch expected {
            case .empty: try Data(" \n".utf8).write(to: url)
            case .invalidFormat: try Data("invalid".utf8).write(to: url)
            default: try FileManager.default.removeItem(at: url)
            }
            do {
                _ = try await client.analyze(request)
                XCTFail("An unusable file must never reuse a previous token")
            } catch {
                XCTAssertEqual(error as? TongjiAssistant.Failure, .projectFile(expected))
            }
        }
        XCTAssertEqual(headers.count, 2)
    }

    func testInvalidMissingOrLockedKeyDoesNotSend() async {
        let cases: [(() throws -> String?, TongjiAssistant.Failure)] = [
            ({ nil }, .missingKey), ({ "invalid" }, .missingKey), ({ throw TongjiKey.Failure.keychain }, .locked)
        ]
        for (load, expected) in cases {
            let service = TongjiAssistant(loadKey: load) { _ in
                XCTFail("A missing or unreadable credential must stop before transport")
                throw URLError(.badURL)
            }
            do {
                _ = try await service.analyze(AssistanceRequest(draft: draft))
                XCTFail("Expected a credential error")
            } catch { XCTAssertEqual(error as? TongjiAssistant.Failure, expected) }
        }
    }

    func testStatusAndTimeoutNeverRetry() async {
        let failures: [Int: TongjiAssistant.Failure] = [
            401: .unauthorized, 402: .quota, 403: .forbidden, 429: .busy, 503: .unavailable
        ]
        for status in Array(failures.keys) + [408, 504] {
            var calls = 0
            let service = TongjiAssistant(loadKey: { self.token }) { _ in
                calls += 1
                return (Data(), self.response(status))
            }
            do {
                _ = try await service.analyze(AssistanceRequest(draft: draft))
                XCTFail("Expected HTTP \(status) to fail")
            } catch {
                if let expected = failures[status] {
                    XCTAssertEqual(error as? TongjiAssistant.Failure, expected)
                } else {
                    XCTAssertEqual((error as? URLError)?.code, .timedOut)
                }
            }
            XCTAssertEqual(calls, 1)
        }
    }

    func testMalformedResponseInvalidScheduleAndInventedCardAreRejected() throws {
        let input = AssistanceRequest(draft: draft)
        let invalid = [
            initial.replacingOccurrences(of: #""need":"#, with: #""extra":true,"need":"#),
            initial.replacingOccurrences(of: #""minutes":1"#, with: #""minutes":2"#),
            initial.replacingOccurrences(of: #""plan":"view""#, with: #""plan":"guide""#),
            initial.replacingOccurrences(of: "登录页面写好了", with: "登录写好了")
        ]
        var responses = try invalid.map { try envelope($0) }
        responses.append(try envelope(initial, finish: "length"))
        responses.append(Data(count: TongjiAssistant.responseLimit + 1))
        for data in responses {
            XCTAssertThrowsError(try TongjiAssistant.decode(data, response: response(), input: input)) {
                XCTAssertEqual($0 as? TongjiAssistant.Failure, .invalidResponse)
            }
        }
        XCTAssertThrowsError(try TongjiAssistant.decode(envelope(initial), response: response(mime: "text/html"),
                                                       input: input))
    }

    func testPartialPhraseStillFailsSemanticReview() async {
        let partial = initial.replacingOccurrences(of: "登录页面写好了", with: "页面写好了")
        let service = TongjiAssistant(loadKey: { self.token }) { _ in
            (try self.envelope(partial), self.response())
        }
        do {
            _ = try await service.checkedSuggestion(AssistanceRequest(draft: draft), mode: .off, online: true)
            XCTFail("A substring cannot replace the full progress clause")
        } catch {
            XCTAssertEqual(error as? SuggestionRejection, .progressMismatch(.partialClause))
        }
    }
}
