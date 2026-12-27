import Foundation

enum RestScene: String, Codable, CaseIterable, Hashable {
    case library, study, classroom, dorm
}

enum RestNeed: String, Codable, CaseIterable, Hashable {
    case tired, stiff, mood, quiet

    var feeling: RestFeeling {
        switch self {
        case .tired: .tired
        case .stiff: .stiff
        case .mood: .mood
        case .quiet: .quiet
        }
    }
}

/// Full feeling sets stay on the device. The relay only accepts a single RestNeed.
enum RestFeeling: String, CaseIterable, Hashable, Codable {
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

    /// Duration for one uninterrupted activity, not a whole schedule.
    func supports(minutes: Int) -> Bool {
        switch self {
        case .quiet, .timer: return RestDraft.localMinutes.contains(minutes)
        case .view: return (1...5).contains(minutes)
        case .ease: return (1...3).contains(minutes)
        case .walk: return (3...5).contains(minutes)
        case .guide: return minutes == 3 || minutes == 5
        }
    }
}

struct RestDraft: Equatable {
    static let localMinutes = 1...30
    static let shortcuts = [5, 10, 15]
    static let fresh = RestDraft(minutes: 5, usesDefaultDuration: true)

    static func parseCustomMinutes(_ input: String) -> Int? {
        // Accept localized decimal digits, but never turn e.g. "1.5" into "15".
        var minutes = 0
        for scalar in input.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            guard scalar.properties.numericType == .decimal,
                  let digit = scalar.properties.numericValue else { return nil }
            minutes = minutes * 10 + Int(digit)
            guard minutes <= localMinutes.upperBound else { return nil }
        }
        return localMinutes.contains(minutes) ? minutes : nil
    }

    var minutes: Int?
    var scene: RestScene?
    var need: RestNeed?
    var canLeave = false
    var wantsWalk = false
    var note = "" {
        didSet {
            if note != oldValue { supersededStretchPermission = false }
        }
    }
    var wantsGuide = false
    // Distinguish an explicit restriction from the same safe initial default.
    var movementChosen = false
    var soundChosen = false
    // Keep a text veto separate from the selected state, e.g. stiff but unwilling to stretch.
    var excludesStretch = false
    var usesDefaultDuration = false
    var isPersonalNote = false
    // Local facts are never added to the text sent to the model.
    var excludesView = false
    var declinedExercise = false
    // Re-reading the same note must not undo a later refusal. Editing the
    // note allows a new explicit request, without clearing the refusal itself.
    var supersededStretchPermission = false
    var verifiedEyes = false
    var verifiedStiffness = false
    var watchingComputer = false
    var quietOnly = false
    // A checked reply or a locally revalidated history match can supply a split.
    // Neither is part of a new request.
    private(set) var suggestedRoutine: RestRoutine?
    private(set) var feelings: Set<RestFeeling> = []

    mutating func setFeelings(_ selection: Set<RestFeeling>) {
        feelings = selection
        need = selection.count == 1 ? selection.first?.exactNeed : nil
    }

    // Only a new, explicit choice can replace a restriction from the text.
    // An independently selected quiet feeling still takes priority.
    mutating func releaseTextQuietRestriction() {
        quietOnly = false
        if need == .quiet && !feelings.contains(.quiet) { need = nil }
    }

    var localOnlyFeelings: Bool {
        !feelings.isEmpty && (feelings.count > 1 || feelings.first?.exactNeed == nil)
    }

    // A model may infer a need even when the buttons have no exact match.
    // Never collapse a multi-selection into the old single-need field.
    var contextNeed: RestNeed? { localOnlyFeelings ? nil : need }
    var quietRequested: Bool { quietOnly || feelings.contains(.quiet) || need == .quiet }
    var unverifiedDescription: Bool { hasNote && !isPersonalNote }
    var wantsEyeRest: Bool { verifiedEyes || feelings.contains(.eyes) }
    var wantsStretch: Bool {
        !excludesStretch && !declinedExercise && (verifiedStiffness || need == .stiff || feelings.contains(.stiff))
    }

    // History lookup and recording must use the same set, including needs
    // verified from text that didn't come from a tap.
    var sessionFeelings: Set<RestFeeling> {
        var result = feelings
        if let need { result.insert(need.feeling) }
        if wantsEyeRest { result.insert(.eyes) }
        if verifiedStiffness { result.insert(.stiff) }
        if quietRequested { result.insert(.quiet) }
        return result
    }

    // Local schedule for taps, preview and older replies without a split.
    // An unavailable activity never gets extended to fill a long break.
    var combination: RestRoutine? {
        guard supportsAssistance, !unverifiedDescription, !quietRequested, wantsStretch else { return nil }
        let result = routine(for: .ease)
        return result.isCombination ? result : nil
    }

    func allows(_ routine: RestRoutine) -> Bool {
        guard let minutes, routine.isValid(for: minutes),
              let first = routine.steps.first?.plan, offers.contains(first) else { return false }
        // Only the first activity is ranked. A second active step needs
        // its own evidence, even if the assistant returned two candidates.
        return !routine.hasView || (!excludesView && (!routine.hasStretch || wantsEyeRest))
    }

    mutating func acceptSchedule(_ routine: RestRoutine) throws {
        guard allows(routine) else { throw SuggestionRejection.invalidPlans }
        suggestedRoutine = routine
    }

    mutating func resetSchedule() { suggestedRoutine = nil }

    func routine(for plan: RestPlan) -> RestRoutine {
        guard let minutes, Self.localMinutes.contains(minutes) else { return .single(.quiet, minutes: 0) }
        if let suggestedRoutine, suggestedRoutine.steps.first?.plan == plan, allows(suggestedRoutine) {
            return suggestedRoutine
        }
        let includeEyes = plan == .ease && wantsEyeRest && !excludesView && minutes >= 2
        if plan.supports(minutes: minutes) && !includeEyes { return .single(plan, minutes: minutes) }
        var steps: [RestStep] = []
        var remaining = minutes
        func append(_ activity: RestPlan, _ length: Int) {
            let used = min(remaining, length)
            guard used > 0 else { return }
            steps.append(RestStep(plan: activity, seconds: used * 60))
            remaining -= used
        }
        switch plan {
        case .ease:
            append(.ease, minutes >= 8 ? 2 : 1)
            if includeEyes { append(.view, minutes >= 8 ? 3 : 2) }
        case .view: append(.view, 3)
        case .walk: append(.walk, 5)
        default: break
        }
        append(.quiet, remaining)
        return RestRoutine(steps: steps)
    }

    var customMinutes: Int? {
        guard let minutes, Self.localMinutes.contains(minutes), !Self.shortcuts.contains(minutes) else { return nil }
        return minutes
    }

    var supportsAssistance: Bool {
        minutes.map(Self.localMinutes.contains) ?? false
    }

    var supportsWalk: Bool { supportsAssistance && (minutes ?? 0) >= 3 }

    // Never ask the user to consent to audio or walking for a duration
    // that cannot offer it. Keep any explicit restrictions in place.
    mutating func limitActivitiesToDuration() {
        guard let minutes else { return }
        if !supportsWalk { wantsWalk = false }
        if !RestPlan.guide.supports(minutes: minutes) { wantsGuide = false }
    }

    var hasNote: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 「只计时」单独提供。离线时无法确认原话中的限制，只推荐原位静休。
    var offers: [RestPlan] {
        guard let minutes, Self.localMinutes.contains(minutes) else { return [] }
        if unverifiedDescription || quietRequested { return [.quiet] }

        var plans: [RestPlan] = []
        if wantsGuide && RestPlan.guide.supports(minutes: minutes) { plans.append(.guide) }
        if supportsWalk && canLeave && wantsWalk && !declinedExercise { plans.append(.walk) }
        if minutes == 1 && wantsEyeRest { plans.append(.view) }
        if wantsStretch { plans.append(.ease) }
        if (wantsEyeRest || feelings.contains(.sleepy) || feelings.contains(.mood) || need == .mood)
            && !plans.contains(.view) { plans.append(.view) }
        plans.append(.quiet)
        if !plans.contains(.view) { plans.append(.view) }
        return plans.filter { !excludesView || $0 != .view }
    }
}
