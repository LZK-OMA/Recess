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
    private var skips: [Int: Int] = [:]
    var note: String
    var card: ReturnCard?
    var feedback: Energy?
    private(set) var endAt: Date
    private(set) var extensionMinutes = 0

    var extended: Bool { extensionMinutes > 0 }
    /// 反馈仍归于最初的方案，延长段统一静休，不重播引导。
    var currentPlan: RestPlan { extended ? .quiet : plan }

    init?(draft: RestDraft, plan: RestPlan, now: Date, routine: RestRoutine? = nil) {
        guard let minutes = draft.minutes, RestDraft.localMinutes.contains(minutes) else { return nil }
        let selected = routine ?? .single(plan, minutes: minutes)
        if selected.isCombination {
            guard plan == .ease, selected == draft.combination else { return nil }
        } else {
            guard selected == .single(plan, minutes: minutes), plan.supports(minutes: minutes),
                  plan == .timer || draft.offers.contains(plan) else { return nil }
        }

        self.plan = plan
        self.routine = selected
        var prompts = draft.feelings
        if draft.wantsEyeRest { prompts.insert(.eyes) }
        if draft.wantsStretch { prompts.insert(.stiff) }
        if draft.quietRequested { prompts.insert(.quiet) }
        self.feelings = prompts
        self.minutes = minutes
        scene = draft.scene
        need = draft.contextNeed
        note = draft.hasNote ? draft.note : ""
        endAt = now.addingTimeInterval(TimeInterval(minutes * 60))
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        minutes = try box.decode(Int.self, forKey: .minutes)
        scene = try box.decodeIfPresent(RestScene.self, forKey: .scene)
        note = try box.decode(String.self, forKey: .note)
        card = try box.decodeIfPresent(ReturnCard.self, forKey: .card)
        feedback = try box.decodeIfPresent(Energy.self, forKey: .feedback)
        endAt = try box.decode(Date.self, forKey: .endAt)
        extensionMinutes = try box.decode(Int.self, forKey: .extensionMinutes)
        feelings = (try? box.decode(Set<RestFeeling>.self, forKey: .feelings)) ?? []
        let stored = try? box.decode(RestPlan.self, forKey: .plan)
        let savedNeed = try box.decodeIfPresent(RestNeed.self, forKey: .need)
        if let stored, !(stored == .ease && minutes == 5), !box.contains(.routine) || !stored.supports(minutes: minutes) {
            // Old single-plan snapshots have no schedule or skip metadata.
            // Keep rejecting invalid single-plan durations via isValid.
            plan = stored
            routine = .single(stored, minutes: minutes)
            need = savedNeed
        } else if let stored, let saved = try? box.decode(RestRoutine.self, forKey: .routine),
                  let changes = try? box.decode([Int: Int].self, forKey: .skips),
                  saved.accepts(skips: changes),
                  (stored.supports(minutes: minutes) && saved == .single(stored, minutes: minutes)) ||
                    (stored == .ease && minutes == 5 && (saved == .shoulders || saved == .shouldersAndEyes)) {
            plan = stored
            routine = saved
            skips = changes
            need = savedNeed
        } else {
            // Do not lose a valid note/deadline over a corrupt sequence or
            // train a preference for the recovery plan.
            plan = .quiet
            routine = .single(.quiet, minutes: minutes)
            need = nil
        }
    }

    /// 从磁盘解码时不会经过上面的初始化方法，恢复前需校验记录。
    var isValid: Bool {
        (plan.supports(minutes: minutes) || (routine.isCombination && minutes == 5))
            && extensionMinutes >= 0 && extensionMinutes < Int.max
            && endAt > .distantPast && endAt < .distantFuture
    }

    func remaining(at now: Date) -> Int {
        guard isValid, now < endAt else { return 0 }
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
        if now < endAt { endAt = now }
    }

    mutating func extend(at now: Date) {
        guard isValid, now >= endAt, !isExpired(at: now) else { return }
        // 用户可能在到点很久后才回到结束页，延长从点击时开始。
        endAt = now.addingTimeInterval(60)
        extensionMinutes += 1
    }
}
