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
            print("回环测试失败。请确认已启用 RECESS_FIXTURE，并已在 18787 端口启动测试服务。")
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
        guard suggestion.online, suggestion.first == .quiet,
              suggestion.reasonQuote == "可电脑没人看",
              suggestion.conditions.need == .tired,
              suggestion.conditions.minutes == 3,
              !suggestion.conditions.canLeave, !suggestion.conditions.wantsGuide,
              suggestion.card == ReturnCard(progress: "接口有 10 条", nextAction: "看看筛完剩几条") else {
            throw Failure.unexpectedSuggestion
        }
        print("样本 A 本机回环测试通过，使用模拟响应。")
        let assistant = DeepSeekAssistant()
        for minutes in RestDraft.localMinutes {
            let quiet = RestDraft(minutes: minutes, note: "只想安静。回来核对目录。")
            let result = try await assistant.checkedSuggestion(AssistanceRequest(draft: quiet), mode: .off, online: true)
            guard result.conditions.suggestedRoutine == .single(.quiet, minutes: minutes),
                  result.card == ReturnCard(nextAction: "核对目录") else { throw Failure.unexpectedSuggestion }
        }
        print("1～30 分钟的 30 次本机回环测试通过。")

        let combined = RestDraft(minutes: 10, note: "坐久了，眼睛酸，想原地舒展。刚写好摘要，回来核对目录。",
                                 movementChosen: true, soundChosen: true)
        let initial = try await assistant.checkedSuggestion(AssistanceRequest(draft: combined), mode: .off, online: true)
        guard initial.conditions.routine(for: initial.first).steps.map(\.seconds) == [60, 120, 420],
              initial.card == ReturnCard(progress: "刚写好摘要", nextAction: "核对目录") else {
            throw Failure.unexpectedSuggestion
        }
        var revised = initial.conditions
        revised.resetSchedule()
        revised.note = combined.note
        let correction = AssistanceRequest(draft: revised, correction: "只剩两分钟，不能离座。")
        let result = try await assistant.checkedSuggestion(correction, mode: .off, online: true)
        guard result.conditions.minutes == 2, !result.conditions.canLeave, result.card == initial.card,
              result.conditions.suggestedRoutine?.steps.map(\.seconds) == [60, 60] else {
            throw Failure.unexpectedSuggestion
        }
        print("10 分钟三段安排与 2 分钟改口回环通过。")
        #else
        throw Failure.fixtureBuildRequired
        #endif
    }
}
