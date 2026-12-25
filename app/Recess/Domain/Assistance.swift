import Foundation

/// nil card = show the original words. An explicitly empty card means there
/// were only break conditions, no study task.
struct ReturnCard: Codable, Equatable {
    let progress: String?
    let nextAction: String?

    var isEmpty: Bool { progress == nil && nextAction == nil }

    init(progress: String? = nil, nextAction: String? = nil) {
        func field(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        self.progress = field(progress)
        self.nextAction = field(nextAction)
    }
}

struct AssistanceRequest {
    let draft: RestDraft
    var correction: String? = nil
}

struct AssistanceReply: Equatable {
    var plans: [RestPlan]
    var card: ReturnCard?
    var need: RestNeed?
    var movement: MovementIntent?
    var wantsGuide: Bool?
    var minutes: Int?
    var reasonQuote: String?
}

enum MovementIntent: String, Decodable { case stay, walk }

protocol RestAssistant {
    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply
}

enum CorrectionIssue: Error {
    case unsupportedDuration
    case noChanges
}

extension RestAssistant {
    /// Parsing and validation both run away from the main actor.
    func checkedSuggestion(_ request: AssistanceRequest, mode: PreviewMode,
                           online: Bool = false) async throws -> CheckedSuggestion? {
        if mode == .slow { try await Task.sleep(for: .seconds(5)) }
        var reply = try await analyze(request)
        if mode == .invalid { reply.plans = [] }
        if request.correction != nil {
            if online {
                // A provider cannot ignore a new restriction or make up a change.
                let changes = PreviewAssistant().interpret(request)
                guard changes.minutes == reply.minutes, changes.movement == reply.movement,
                      changes.wantsGuide == reply.wantsGuide, changes.need == reply.need
                else { return nil }
            }
            if let minutes = reply.minutes, !RestDraft.durations.contains(minutes) {
                throw CorrectionIssue.unsupportedDuration
            }
            if reply.minutes == nil, reply.need == nil, reply.movement == nil, reply.wantsGuide == nil {
                throw CorrectionIssue.noChanges
            }
        }
        return CheckedSuggestion(request: request, reply: reply, online: online)
    }
}

/// Local test modes only. No network provider or stored consent.
enum PreviewMode: String, CaseIterable {
    case off = "仅保留原话"
    case local = "本机规则模拟"
    case slow = "模拟等待超时"
    case invalid = "模拟错误结果"
}

/// The original text is never replaced by the assistant's interpretation.
/// Only reviewed conditions can be used to expand beyond the offline default.
struct CheckedSuggestion {
    let conditions: RestDraft
    let first: RestPlan
    let card: ReturnCard?
    let differences: [String]
    let reasonQuote: String?
    let online: Bool

    init?(request: AssistanceRequest, reply: AssistanceReply, online: Bool = false) {
        guard !reply.plans.isEmpty, !reply.plans.contains(.timer),
              let duration = request.draft.minutes, RestDraft.durations.contains(duration)
        else { return nil }

        let evidence = PreviewAssistant().interpret(request)
        guard let card = reply.card else { return nil }
        if online {
            guard PreviewAssistant.verifies(card, in: request.draft.note, known: evidence.card)
            else { return nil }
        } else if card != evidence.card { return nil }
        self.online = online
        reasonQuote = online ? PreviewAssistant.verifiedReason(reply.reasonQuote, for: request, card: card) : nil
        let isCorrection = request.correction != nil
        var selected = request.draft
        var differences = [String]()
        if let minutes = reply.minutes {
            guard evidence.minutes == minutes else { return nil }
            if isCorrection {
                guard RestDraft.durations.contains(minutes) else { return nil }
                selected.minutes = minutes
            } else if duration != minutes {
                differences.append("原话提到 \(minutes) 分钟，保留手选的 \(duration) 分钟。")
            }
        }
        if let need = reply.need {
            guard evidence.need == need ||
                    (online && !isCorrection && evidence.need == nil && reasonQuote != nil)
            else { return nil }
            if selected.need == nil || isCorrection {
                selected.need = need
            } else if selected.need != need {
                differences.append("留言和所选状态有差异，保留手选状态。")
            }
        }
        if evidence.movement == .stay || reply.movement == .stay {
            if selected.canLeave && !isCorrection { differences.append("原话限制离座，这次留在原地。") }
            selected.canLeave = false
            selected.wantsWalk = false
        } else if reply.movement == .walk {
            guard evidence.movement == .walk else { return nil }
            if !selected.movementChosen || isCorrection {
                selected.canLeave = true
                selected.wantsWalk = true
            } else if !selected.wantsWalk {
                differences.append("保留你手选的离座条件，这次不安排走动。")
            }
        }
        if evidence.wantsGuide == false || reply.wantsGuide == false {
            if selected.wantsGuide && !isCorrection { differences.append("原话限制声音，这次保持静音。") }
            selected.wantsGuide = false
        } else if reply.wantsGuide == true {
            guard evidence.wantsGuide == true else { return nil }
            if !selected.soundChosen || isCorrection {
                selected.wantsGuide = true
            } else if !selected.wantsGuide {
                differences.append("保留你手选的静音设置。")
            }
        }
        if isCorrection {
            if reply.movement != nil { selected.movementChosen = true }
            if reply.wantsGuide != nil { selected.soundChosen = true }
        }
        // Use only these verified options for ranking, never a model-supplied plan list.
        selected.note = ""
        let offers = selected.offers
        if let supported = reply.plans.first(where: offers.contains) {
            first = supported
        } else if !differences.isEmpty || evidence.movement == .stay || evidence.wantsGuide == false {
            first = .quiet
        } else {
            return nil
        }
        conditions = selected
        self.card = card
        self.differences = differences
    }
}
