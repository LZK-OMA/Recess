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
    static let maxBytes = 8192
    static let correctionTooLong = "本次调整太长，原方案未变。请缩短调整内容后重试。"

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
    var schedule: RestRoutine?
    // Local evidence only. Not a field of the model response.
    var excludesStretch = false
    var routineSignals = RoutineSignals()
}

enum MovementIntent: String, Decodable { case stay, walk }

protocol RestAssistant {
    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply
}

enum CorrectionIssue: Error {
    case unsupportedDuration
    case noChanges
}

/// These are the only validation details allowed in Debug diagnostics.
/// Never attach the draft, a model value or a decoding error to a code.
enum SuggestionRejection: Error, Equatable {
    enum ProgressIssue: String {
        case missing, outsideSource, partialClause, multipleClauses, wrongRole, conflictingFacts
    }

    enum ActionIssue: String {
        case missing, outsideSource, partialClause, multipleClauses, wrongRole
    }

    case invalidPlans, noFeasiblePlan
    case missingCard, emptyCard, progressMismatch(ProgressIssue), actionMismatch(ActionIssue)
    case durationMismatch, needMismatch, movementMismatch, soundMissing, soundMismatch

    #if DEBUG
    var code: String {
        switch self {
        case .invalidPlans: "invalidPlans"
        case .noFeasiblePlan: "noFeasiblePlan"
        case .missingCard: "missingCard"
        case .emptyCard: "emptyCard"
        case .progressMismatch: "progressMismatch"
        case .actionMismatch: "actionMismatch"
        case .durationMismatch: "durationMismatch"
        case .needMismatch: "needMismatch"
        case .movementMismatch: "movementMismatch"
        case .soundMissing, .soundMismatch: "soundMismatch"
        }
    }
    #endif
}

extension RestAssistant {
    /// Parsing and validation both run away from the main actor.
    func checkedSuggestion(_ request: AssistanceRequest, mode: PreviewMode,
                           online: Bool = false) async throws -> CheckedSuggestion {
        if mode == .slow { try await Task.sleep(for: .seconds(5)) }
        var reply = try await analyze(request)
        if mode == .invalid { reply.plans = [] }
        return try CheckedSuggestion(validating: request, reply: reply, online: online)
    }
}

/// Local test modes only. No network provider or stored consent.
enum PreviewMode: String, CaseIterable {
    case off = "关闭模拟"
    case local = "本机规则模拟"
    case slow = "模拟等待超时"
    case invalid = "模拟错误结果"
}

/// The original text is never replaced by the assistant's interpretation.
/// Only reviewed conditions can be used to expand beyond the offline default.
struct CheckedSuggestion {
    var conditions: RestDraft
    let first: RestPlan
    let card: ReturnCard?
    let differences: [String]
    let reasonQuote: String?
    let online: Bool

    init?(request: AssistanceRequest, reply: AssistanceReply, online: Bool = false) {
        try? self.init(validating: request, reply: reply, online: online)
    }

    init(validating request: AssistanceRequest, reply raw: AssistanceReply, online: Bool) throws {
        var reply = raw
        guard !request.draft.isPersonalNote, let duration = request.draft.minutes, request.draft.supportsAssistance
        else { throw SuggestionRejection.durationMismatch }

        let evidence = PreviewAssistant().interpret(request)
        let isCorrection = request.correction != nil
        if online {
            reply.removeEchoes(of: request, evidence: evidence)
            if isCorrection {
                guard reply.minutes == evidence.minutes else { throw SuggestionRejection.durationMismatch }
                guard reply.movement == evidence.movement else { throw SuggestionRejection.movementMismatch }
                guard reply.wantsGuide == evidence.wantsGuide else {
                    throw reply.wantsGuide == nil ? SuggestionRejection.soundMissing : .soundMismatch
                }
                guard reply.need == evidence.need else { throw SuggestionRejection.needMismatch }
            }
        }
        if isCorrection {
            if let minutes = reply.minutes, !RestDraft.localMinutes.contains(minutes) {
                throw CorrectionIssue.unsupportedDuration
            }
            if reply.minutes == nil, reply.need == nil, reply.movement == nil, reply.wantsGuide == nil,
               evidence.routineSignals == RoutineSignals() {
                throw CorrectionIssue.noChanges
            }
        }

        // An unsupported correction intentionally has no offers. Report its
        // duration before checking the plan list so the user can reselect.
        guard !reply.plans.isEmpty, !reply.plans.contains(.timer),
              Set(reply.plans).count == reply.plans.count else { throw SuggestionRejection.invalidPlans }
        guard var card = reply.card else { throw SuggestionRejection.missingCard }
        if online {
            card = try PreviewAssistant.verifiedCard(card, in: request.draft.note, known: evidence.card)
        } else if card != evidence.card { throw SuggestionRejection.progressMismatch(.conflictingFacts) }
        self.online = online
        let quote = online ? PreviewAssistant.verifiedReason(reply.reasonQuote, for: request, card: card) : nil
        var selected = request.draft
        selected.resetSchedule()
        if isCorrection, evidence.need != .quiet, evidence.movement == .walk || evidence.wantsGuide == true {
            selected.releaseTextQuietRestriction()
        }
        var differences = [String]()
        if let minutes = reply.minutes ?? evidence.minutes {
            guard evidence.minutes == minutes else { throw SuggestionRejection.durationMismatch }
            if isCorrection {
                selected.minutes = minutes
                selected.usesDefaultDuration = false
            } else if duration != minutes {
                differences.append("你提到了 \(minutes) 分钟，本次按你选择的 \(duration) 分钟安排。")
            }
        }
        if let need = reply.need ?? evidence.need {
            guard evidence.need == need ||
                    (online && !isCorrection && evidence.need == nil && quote != nil && need != .stiff)
            else { throw SuggestionRejection.needMismatch }
            if selected.need == nil || isCorrection {
                selected.need = need
            } else if selected.need != need {
                differences.append("留言和你选择的状态不同，已按你的选择安排。")
            }
        }
        if evidence.movement == .stay || reply.movement == .stay {
            if selected.canLeave && !isCorrection { differences.append("你提到不能离开座位，这次就坐着休息。") }
            selected.canLeave = false
            selected.wantsWalk = false
        } else if reply.movement == .walk {
            guard evidence.movement == .walk else { throw SuggestionRejection.movementMismatch }
            if !selected.movementChosen || isCorrection {
                selected.canLeave = true
                selected.wantsWalk = true
            } else if !selected.wantsWalk {
                differences.append("按你的选择，这次不安排走动。")
            }
        }
        // The user's explicit request can rank guidance even if the model
        // omitted it. Corrections already require agreement on every change.
        if evidence.wantsGuide == true {
            if !selected.soundChosen || isCorrection {
                selected.wantsGuide = true
            } else if !selected.wantsGuide {
                differences.append("你选了静音，这次不播放声音。")
            }
        } else if evidence.wantsGuide == false || reply.wantsGuide == false {
            if selected.wantsGuide && !isCorrection { differences.append("按你的要求，这次保持静音。") }
            selected.wantsGuide = false
            // A verified sound veto also excludes the optional ambient player.
            selected.soundChosen = true
        } else if reply.wantsGuide == true {
            throw SuggestionRejection.soundMismatch
        }
        if isCorrection {
            if reply.movement != nil { selected.movementChosen = true }
            if reply.wantsGuide != nil { selected.soundChosen = true }
        }
        // Use only these verified options for ranking, never a model-supplied plan list.
        selected.note = ""
        selected.limitActivitiesToDuration()
        selected.excludesStretch = evidence.excludesStretch
        selected.applyVerified(evidence.routineSignals)
        if evidence.routineSignals.rejectsMovement && !evidence.routineSignals.wantsStillness {
            // "不想动" rules out exercises, not looking out of a window.
            selected.need = request.draft.need
        }
        if evidence.routineSignals.stiff == false && selected.need == .stiff && !selected.feelings.contains(.stiff) {
            selected.need = nil
        }
        if selected.quietOnly {
            selected.canLeave = false
            selected.wantsWalk = false
            selected.wantsGuide = false
        }
        let offers = selected.offers
        // A ranking is not a sequence. An explicit sequence is binding only
        // after both its duration and every activity have been checked.
        if let schedule = reply.schedule {
            guard schedule.steps.first?.plan == reply.plans.first else {
                throw SuggestionRejection.invalidPlans
            }
            // A valid proposal can still miss one of two confirmed needs.
            // Validate it in full before preferring an existing local option.
            // Never splice an extra activity into a model's time allocation.
            let localPair = selected.combination
            try selected.acceptSchedule(schedule)
            if !schedule.hasStretch || !schedule.hasView,
               let localPair, localPair.hasView, offers.first == .ease {
                try selected.acceptSchedule(localPair)
            }
        }
        if let supported = reply.plans.first(where: offers.contains) {
            if offers.contains(.guide) {
                first = .guide
            } else if let checkedFirst = selected.suggestedRoutine?.steps.first?.plan {
                first = checkedFirst
            } else if isCorrection, request.draft.canLeave, request.draft.wantsWalk,
                      evidence.movement == .stay, offers.contains(.ease) {
                // A new seat restriction can rule out a requested walk while
                // leaving a short, in-place stretch available for stiffness.
                first = .ease
            } else {
                first = supported
            }
        } else if !online && (!differences.isEmpty || evidence.movement == .stay || evidence.wantsGuide == false) {
            first = .quiet
        } else {
            throw SuggestionRejection.noFeasiblePlan
        }
        // A reason for the model's first pick must not justify a different plan.
        reasonQuote = first == reply.plans.first ? quote : nil
        conditions = selected
        self.card = card
        self.differences = differences
    }
}

private extension AssistanceReply {
    /// Ignore a repeated setting only if nothing in this turn changes it.
    /// Never treat a copied setting as evidence for walking or audible guidance.
    mutating func removeEchoes(of request: AssistanceRequest, evidence: AssistanceReply) {
        let current = request.draft
        let source = request.correction ?? current.note
        if evidence.minutes == nil, minutes == current.minutes, !source.contains("分钟") {
            minutes = nil
        }
        if evidence.need == nil, need == current.need { need = nil }
        guard request.correction != nil else { return }
        if evidence.movement == nil, movement == .stay, !current.canLeave { movement = nil }
        if evidence.wantsGuide == nil, wantsGuide == false, !current.wantsGuide { wantsGuide = nil }
    }
}
