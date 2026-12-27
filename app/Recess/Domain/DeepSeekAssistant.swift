import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An in-memory snapshot. Editing the draft or leaving the flow revokes it.
struct DeepSeekConsent: Identifiable {
    let id = UUID()
    let request: AssistanceRequest
    var duration = BreakDuration.unspecified
    var mentionedMinutes: Int? { duration.value }

    var requiresReselection: Bool {
        request.correction != nil && duration.needsReselection
    }
}

/// Only the explicit wire fields go to the simulator's companion process.
/// Never encode RestArchive, RestSession or a manually edited return card here.
struct DeepSeekAssistant: RestAssistant {
    enum Failure: Error { case invalidInput, tooLong, invalidReply, unavailable, relayTimeout }

    private struct Payload: Encodable {
        let note: String
        let minutes: Int
        let scene: RestScene?
        let need: RestNeed?
        let movement: String
        let sound: String
        let correction: String?
    }

    private struct Response: Decodable {
        let plans: [RestPlan]
        let progress: String?
        let nextAction: String?
        let need: RestNeed?
        let movement: MovementIntent?
        let wantsGuide: Bool?
        let minutes: Int?
        let reasonQuote: String?
    }

    static func makeRequest(_ input: AssistanceRequest) throws -> URLRequest {
        let draft = input.draft
        guard draft.unverifiedDescription, let minutes = draft.minutes, draft.supportsAssistance,
              input.correction?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != true
        else { throw Failure.invalidInput }
        if let correction = input.correction, PreviewAssistant.requestedDuration(in: correction).needsReselection {
            throw Failure.invalidInput
        }

        let payload = Payload(
            note: draft.note, minutes: minutes, scene: draft.scene, need: draft.contextNeed,
            movement: draft.canLeave ? (draft.wantsWalk ? "walk" : "canLeave")
                : (draft.movementChosen ? "stay" : "unspecified"),
            sound: draft.wantsGuide ? "guide" : (draft.soundChosen ? "silent" : "unspecified"),
            correction: input.correction
        )
        let body = try JSONEncoder().encode(payload)
        guard body.count <= 8192 else { throw Failure.tooLong }
        #if RECESS_FIXTURE
        let relay = URL(string: "http://127.0.0.1:18787/v1/rest")!
        #else
        let relay = URL(string: "http://127.0.0.1:8787/v1/rest")!
        #endif
        var request = URLRequest(url: relay, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.httpBody = body
        return request
    }

    // Allocate the ephemeral transport when the disclosure is opened. No
    // URLRequest, user data, connection or task is created by this step.
    static func prepareTransport() { _ = session }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = 3
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    func analyze(_ input: AssistanceRequest) async throws -> AssistanceReply {
        let request = try Self.makeRequest(input)
        try Task.checkCancellation()
        let (data, response) = try await Self.session.data(for: request)
        try Task.checkCancellation()
        return try Self.decode(data, response: response)
    }

    static func decode(_ data: Data, response: URLResponse) throws -> AssistanceReply {
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidReply }
        if http.statusCode == 504 { throw Failure.relayTimeout }
        guard http.statusCode == 200 else { throw Failure.unavailable }
        let expected: Set<String> = ["plans", "progress", "nextAction", "need", "movement",
                                     "wantsGuide", "minutes", "reasonQuote"]
        guard http.mimeType == "application/json", data.count <= 65536,
              let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(fields.keys) == expected else { throw Failure.invalidReply }
        let output = try JSONDecoder().decode(Response.self, from: data)
        guard !output.plans.isEmpty, !output.plans.contains(.timer),
              Set(output.plans).count == output.plans.count,
              [output.progress, output.nextAction, output.reasonQuote].compactMap({ $0 })
                .allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw Failure.invalidReply }
        return AssistanceReply(plans: output.plans,
                               card: ReturnCard(progress: output.progress, nextAction: output.nextAction),
                               need: output.need, movement: output.movement, wantsGuide: output.wantsGuide,
                               minutes: output.minutes, reasonQuote: output.reasonQuote)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
