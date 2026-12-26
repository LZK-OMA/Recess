import Foundation

enum RestScene: String, Codable, CaseIterable, Hashable {
    case library, study, classroom, dorm
}

enum RestNeed: String, Codable, CaseIterable, Hashable {
    case tired, stiff, mood, quiet
}

enum RestPlan: String, Codable, CaseIterable, Hashable {
    case quiet, view, ease, walk, guide, timer

    func supports(minutes: Int) -> Bool {
        guard RestDraft.durations.contains(minutes) else { return false }
        switch self {
        case .quiet, .view, .timer: return true
        case .ease: return minutes <= 3
        case .walk, .guide: return minutes >= 3
        }
    }
}

struct RestDraft: Equatable {
    static let durations = [1, 3, 5]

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

    var hasNote: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 「只计时」单独提供。离线时无法确认原话中的限制，只推荐原位静休。
    var offers: [RestPlan] {
        guard let minutes, Self.durations.contains(minutes) else { return [] }
        if hasNote { return [.quiet] }

        var plans: [RestPlan] = []
        if wantsGuide { plans.append(.guide) }
        if canLeave && wantsWalk { plans.append(.walk) }
        if need == .stiff && !excludesStretch { plans.append(.ease) }
        plans += [.quiet, .view]
        return plans.filter { $0.supports(minutes: minutes) }
    }
}
