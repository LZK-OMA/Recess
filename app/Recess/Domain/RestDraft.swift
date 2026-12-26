import Foundation

enum RestScene: String, Codable, CaseIterable, Hashable {
    case library, study, classroom, dorm
}

enum RestNeed: String, Codable, CaseIterable, Hashable {
    case tired, stiff, mood, quiet
}

/// UI selections live only in this draft. The archive and relay still use RestNeed.
enum RestFeeling: String, CaseIterable, Hashable {
    case tired, eyes, stiff, sleepy, upset, mood, stuck, quiet

    static let common: [Self] = [.tired, .eyes, .stiff, .sleepy]

    var exactNeed: RestNeed? {
        switch self {
        case .tired: .tired
        case .stiff: .stiff
        case .mood: .mood
        case .quiet: .quiet
        case .eyes, .sleepy, .upset, .stuck: nil
        }
    }
}

enum RestPlan: String, Codable, CaseIterable, Hashable {
    case quiet, view, ease, walk, guide, timer

    func supports(minutes: Int) -> Bool {
        switch self {
        case .quiet, .timer: return RestDraft.localMinutes.contains(minutes)
        case .view: return [1, 3, 5].contains(minutes)
        case .ease: return minutes == 1 || minutes == 3
        case .walk, .guide: return minutes == 3 || minutes == 5
        }
    }
}

struct RestDraft: Equatable {
    static let localMinutes = 1...30
    static let shortcuts = [1, 3, 5]
    static let assistantMinutes = [1, 3, 5]
    static let fresh = RestDraft(minutes: 5, usesDefaultDuration: true)

    var minutes: Int?
    var scene: RestScene?
    var need: RestNeed?
    var canLeave = false
    var wantsWalk = false
    var note = ""
    var wantsGuide = false
    // Distinguish an explicit restriction from the same safe initial default.
    var movementChosen = false
    var soundChosen = false
    // Keep a text veto separate from the selected state, e.g. stiff but unwilling to stretch.
    var excludesStretch = false
    var usesDefaultDuration = false
    private(set) var feelings: Set<RestFeeling> = []

    mutating func setFeelings(_ selection: Set<RestFeeling>) {
        feelings = selection
        need = selection.count == 1 ? selection.first?.exactNeed : nil
    }

    var localOnlyFeelings: Bool {
        !feelings.isEmpty && (feelings.count > 1 || feelings.first?.exactNeed == nil)
    }

    // A model may infer a need from text even when the buttons have no exact
    // match. Never let that inference identify a multi-selection in history.
    var contextNeed: RestNeed? { localOnlyFeelings ? nil : need }
    var quietRequested: Bool { feelings.contains(.quiet) || need == .quiet }

    var supportsAssistance: Bool {
        minutes.map(Self.assistantMinutes.contains) ?? false
    }

    var hasNote: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 「只计时」单独提供。离线时无法确认原话中的限制，只推荐原位静休。
    var offers: [RestPlan] {
        guard let minutes, Self.localMinutes.contains(minutes) else { return [] }
        if hasNote { return [.quiet] }

        var plans: [RestPlan] = []
        if !quietRequested {
            if wantsGuide { plans.append(.guide) }
            if canLeave && wantsWalk { plans.append(.walk) }
            if feelings.contains(.eyes) { plans.append(.view) }
            if (need == .stiff || feelings.contains(.stiff)) && !excludesStretch { plans.append(.ease) }
            if feelings.contains(.sleepy) && !plans.contains(.view) { plans.append(.view) }
        }
        plans.append(.quiet)
        if !plans.contains(.view) { plans.append(.view) }
        return plans.filter { $0.supports(minutes: minutes) }
    }
}
