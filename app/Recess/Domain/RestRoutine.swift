import Foundation

struct RestStep: Codable, Equatable {
    let plan: RestPlan
    let seconds: Int
}

struct RestPhase: Equatable {
    let plan: RestPlan
    let index: Int
    let count: Int
    let secondsRemaining: Int

    var canSkip: Bool { count > 1 && plan != .quiet && secondsRemaining > 0 }
}

/// The app owns the multi-step schedules. A ranked list from the
/// assistant must never be interpreted as a sequence of activities.
struct RestRoutine: Codable, Equatable {
    let steps: [RestStep]

    static func single(_ plan: RestPlan, minutes: Int) -> Self {
        let seconds = RestDraft.localMinutes.contains(minutes) ? minutes * 60 : 0
        return Self(steps: [RestStep(plan: plan, seconds: seconds)])
    }

    static let shoulders = Self(steps: [
        RestStep(plan: .ease, seconds: 60),
        RestStep(plan: .quiet, seconds: 240)
    ])
    static let shouldersAndEyes = Self(steps: [
        RestStep(plan: .ease, seconds: 60),
        RestStep(plan: .view, seconds: 120),
        RestStep(plan: .quiet, seconds: 120)
    ])

    var isCombination: Bool { steps.count > 1 }
    var hasView: Bool { steps.contains { $0.plan == .view } }
    var hasStretch: Bool { steps.contains { $0.plan == .ease } }

    /// Check the original schedule, before any skipped seconds are redistributed.
    func isValid(for minutes: Int) -> Bool {
        guard RestDraft.localMinutes.contains(minutes), (1...3).contains(steps.count) else { return false }
        let total = minutes * 60
        // Bound each value before adding it. Decoded Ints can be arbitrarily large.
        guard steps.allSatisfy({ (60...total).contains($0.seconds) && $0.seconds.isMultiple(of: 60) }),
              steps.reduce(0, { $0 + $1.seconds }) == total else { return false }
        if !isCombination { return steps[0].plan.supports(minutes: minutes) }

        switch steps.map(\.plan) {
        case [.ease, .view]:
            return (2...3).contains(minutes)
        case [.ease, .quiet]:
            return steps[0].seconds <= 120
        case [.view, .quiet]:
            return steps[0].seconds <= 180
        case [.ease, .view, .quiet]:
            return steps[0].seconds <= 120 && steps[1].seconds <= 180
        case [.walk, .quiet]:
            return (180...300).contains(steps[0].seconds)
        default:
            return false
        }
    }

    // The original steps are immutable. Each skip moves only the unused
    // part of its step into the final quiet period, even at t = 0.
    func accepts(skips: [Int: Int]) -> Bool {
        skips.allSatisfy { index, seconds in
            isCombination && steps.indices.contains(index) && steps[index].plan != .quiet
                && seconds > 0 && seconds <= steps[index].seconds
        }
    }

    func phase(remaining: Int, skips: [Int: Int]) -> RestPhase {
        // Count backwards from the one authoritative deadline. Crossing a
        // boundary in the background needs no timer or replay on resume.
        let unused = skips.values.reduce(0, +)
        // Short shoulder/eye routines have no quiet tail until the first skip.
        let appendQuiet = unused > 0 && steps.last?.plan != .quiet
        let count = steps.count + (appendQuiet ? 1 : 0)
        var after = appendQuiet ? unused : 0
        if appendQuiet && remaining <= after {
            return RestPhase(plan: .quiet, index: steps.count, count: count, secondsRemaining: remaining)
        }
        for index in steps.indices.reversed() {
            let step = steps[index]
            let duration = step.seconds + (step.plan == .quiet ? unused : -(skips[index] ?? 0))
            if remaining <= after + duration || index == 0 {
                return RestPhase(plan: step.plan, index: index, count: count,
                                 secondsRemaining: min(duration, max(0, remaining - after)))
            }
            after += duration
        }
        return RestPhase(plan: .quiet, index: 0, count: 1, secondsRemaining: remaining)
    }
}
