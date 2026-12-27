import Foundation

enum Energy: String, Codable, CaseIterable, Hashable {
    case better, same, worse
}

struct RestSession: Codable, Equatable {
    let plan: RestPlan
    let minutes: Int
    let scene: RestScene?
    let need: RestNeed?
    let feelings: Set<RestFeeling>
    let routine: RestRoutine
    let allowsAmbientSound: Bool
    private var skips: [Int: Int] = [:]
    // Older sessions didn't distinguish an early finish from a natural deadline.
    private(set) var endedEarly: Bool? = false
    // Feedback uses the whole session. The result heading describes only
    // the most recent countdown, even after reopening an extended break.
    private var extensionEndedEarly: Bool?
    var latestEndedEarly: Bool? { extended ? extensionEndedEarly : endedEarly }
    var note: String
    var card: ReturnCard?
    var feedback: Energy?
    private(set) var endAt: Date
    private(set) var extensionMinutes = 0

    var extended: Bool { extensionMinutes > 0 }
    var skipped: Bool { !skips.isEmpty }
    /// 反馈仍归于最初的方案，延长段统一静休，不重播引导。
    var currentPlan: RestPlan { extended ? .quiet : plan }

    init?(draft: RestDraft, plan: RestPlan, now: Date, routine: RestRoutine? = nil) {
        guard let minutes = draft.minutes, RestDraft.localMinutes.contains(minutes),
              plan == .timer || draft.offers.contains(plan) else { return nil }
        let expected = draft.routine(for: plan)
        let selected = routine ?? expected
        guard selected.steps.first?.plan == plan, selected == expected,
              selected.isValid(for: minutes) else { return nil }

        self.plan = plan
        self.routine = selected
        self.feelings = draft.sessionFeelings
        allowsAmbientSound = plan != .timer && plan != .guide && !draft.quietRequested
            && !draft.soundChosen && !draft.unverifiedDescription && !draft.wantsGuide
        self.minutes = minutes
        scene = draft.scene
        need = draft.contextNeed
        note = draft.hasNote ? draft.note : ""
        endAt = now.addingTimeInterval(TimeInterval(minutes * 60))
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        minutes = try box.decode(Int.self, forKey: .minutes)
        note = try box.decode(String.self, forKey: .note)
        endAt = try box.decode(Date.self, forKey: .endAt)
        extensionMinutes = try box.decode(Int.self, forKey: .extensionMinutes)
        // A damaged optional field must not discard the timer or its source note.
        scene = try? box.decode(RestScene.self, forKey: .scene)
        card = try? box.decode(ReturnCard.self, forKey: .card)
        feedback = try? box.decode(Energy.self, forKey: .feedback)
        extensionEndedEarly = try? box.decode(Bool.self, forKey: .extensionEndedEarly)
        let savedFeelings = try? box.decode(Set<RestFeeling>.self, forKey: .feelings)
        feelings = savedFeelings ?? []
        let savedEarlyFinish = try? box.decode(Bool.self, forKey: .endedEarly)
        endedEarly = savedEarlyFinish
        let stored = try? box.decode(RestPlan.self, forKey: .plan)
        let savedNeed = try? box.decode(RestNeed.self, forKey: .need)
        let unknownNeed = box.contains(.need) && savedNeed == nil
        let saved = try? box.decode(RestRoutine.self, forKey: .routine)
        let legacy = !box.contains(.feelings) && !box.contains(.routine) && !box.contains(.skips)
            && !box.contains(.endedEarly) && !box.contains(.allowsAmbientSound)
        // A lone step shorter than the claimed time can be the surviving
        // prefix of a damaged combination. Never stretch it to fill the gap.
        let overrun = RestDraft.localMinutes.contains(minutes) && saved?.steps.count == 1
            && (saved?.steps.first?.seconds ?? 0) > minutes * 60
        if let stored, legacy || (overrun && saved?.steps.first?.plan == stored && !stored.supports(minutes: minutes)) {
            plan = stored
            routine = .single(stored, minutes: minutes)
            need = savedNeed
            allowsAmbientSound = false
        } else if let stored, let saved, saved.steps.first?.plan == stored, saved.isValid(for: minutes),
                  let changes = try? box.decode([Int: Int].self, forKey: .skips),
                  saved.accepts(skips: changes) {
            plan = stored
            routine = saved
            skips = changes
            // Missing feelings in a modern snapshot could hide a second need.
            need = savedFeelings == nil ? nil : savedNeed
            allowsAmbientSound = stored != .guide && stored != .timer && savedEarlyFinish != nil
                && !unknownNeed && savedNeed != .quiet && savedFeelings?.contains(.quiet) == false
                && (try? box.decode(Bool.self, forKey: .allowsAmbientSound)) == true
        } else {
            // Do not lose a valid note/deadline over a corrupt sequence or
            // train a preference for the recovery plan.
            plan = .quiet
            routine = .single(.quiet, minutes: minutes)
            need = nil
            allowsAmbientSound = false
        }
    }

    /// 从磁盘解码时不会经过上面的初始化方法，恢复前需校验记录。
    var isValid: Bool {
        routine.steps.first?.plan == plan && routine.isValid(for: minutes) && routine.accepts(skips: skips)
            && extensionMinutes >= 0 && extensionMinutes < Int.max
            && endAt > .distantPast && endAt < .distantFuture
    }

    // An explicit finish survives a wall-clock rollback. An extension starts
    // a new countdown, independent of how the original rest ended.
    func hasEnded(at now: Date) -> Bool {
        latestEndedEarly == true || now >= endAt
    }

    func remaining(at now: Date) -> Int {
        guard isValid, !hasEnded(at: now) else { return 0 }
        return Int(endAt.timeIntervalSince(now).rounded(.up))
    }

    func phase(at now: Date) -> RestPhase {
        let seconds = remaining(at: now)
        if extended {
            return RestPhase(plan: .quiet, index: 0, count: 1, secondsRemaining: seconds)
        }
        return routine.phase(remaining: seconds, skips: skips)
    }

    mutating func skipStep(_ index: Int, at now: Date) -> Bool {
        let current = phase(at: now)
        guard current.canSkip, current.index == index, skips[index] == nil else { return false }
        skips[index] = current.secondsRemaining
        return true
    }

    func isExpired(at now: Date) -> Bool {
        now.timeIntervalSince(endAt) >= 24 * 60 * 60
    }

    mutating func finishEarly(at now: Date) {
        if !hasEnded(at: now) {
            endedEarly = true
            if extended { extensionEndedEarly = true }
            endAt = now
        }
    }

    mutating func extend(at now: Date) {
        guard isValid, hasEnded(at: now), !isExpired(at: now) else { return }
        // 用户可能在到点很久后才回到结束页，延长从点击时开始。
        endAt = now.addingTimeInterval(60)
        extensionMinutes += 1
        extensionEndedEarly = false
    }
}
