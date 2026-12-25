import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Start "node server/fixture.mjs" in a separate terminal before running.
// swiftc -swift-version 5 -D RECESS_FIXTURE app/Recess/Domain/*.swift server/Smoke.swift -o /tmp/recess-smoke
@main
struct RelaySmoke {
    enum Failure: Error { case fixtureBuildRequired, unexpectedEndpoint, unexpectedSuggestion }

    static func main() async {
        do {
            try await checkFixture()
        } catch {
            print("样本 A 测试失败。请确认已启用 RECESS_FIXTURE，并已在 18787 端口启动测试服务。")
            exit(1)
        }
    }

    private static func checkFixture() async throws {
        #if RECESS_FIXTURE
        let draft = RestDraft(
            minutes: 3, scene: .library,
            note: "脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。",
            soundChosen: true
        )
        let request = AssistanceRequest(draft: draft)
        let transport = try DeepSeekAssistant.makeRequest(request)
        guard transport.url?.absoluteString == "http://127.0.0.1:18787/v1/rest" else {
            throw Failure.unexpectedEndpoint
        }
        let suggestion = try await DeepSeekAssistant().checkedSuggestion(request, mode: .off, online: true)
        guard let suggestion, suggestion.online, suggestion.first == .quiet,
              suggestion.reasonQuote == "可电脑没人看",
              suggestion.conditions.need == .tired,
              suggestion.conditions.minutes == 3,
              !suggestion.conditions.canLeave, !suggestion.conditions.wantsGuide,
              suggestion.card == ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条") else {
            throw Failure.unexpectedSuggestion
        }
        print("样本 A 本机回环测试通过，使用模拟响应。")
        #else
        throw Failure.fixtureBuildRequired
        #endif
    }
}
