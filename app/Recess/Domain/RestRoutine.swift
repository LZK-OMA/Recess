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

    var canSkip: Bool { count > 1 && index < count - 1 && plan != .quiet && secondsRemaining > 0 }
}

/// The app owns the only two multi-step schedules. A ranked list from the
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

    // The original steps are immutable. Each skip moves only the unused
    // part of its step into the final quiet period, even at t = 0.
    func accepts(skips: [Int: Int]) -> Bool {
        skips.allSatisfy { index, seconds in
            steps.indices.contains(index) && index < steps.count - 1
                && seconds > 0 && seconds <= steps[index].seconds
        }
    }

    func phase(remaining: Int, skips: [Int: Int]) -> RestPhase {
        // Count backwards from the one authoritative deadline. Crossing a
        // boundary in the background needs no timer or replay on resume.
        var after = 0
        for index in steps.indices.reversed() {
            let step = steps[index]
            let duration = step.seconds + (index == steps.count - 1
                ? skips.values.reduce(0, +) : -(skips[index] ?? 0))
            if remaining <= after + duration || index == 0 {
                return RestPhase(plan: step.plan, index: index, count: steps.count,
                                 secondsRemaining: min(duration, max(0, remaining - after)))
            }
            after += duration
        }
        return RestPhase(plan: .quiet, index: 0, count: 1, secondsRemaining: remaining)
    }
}
