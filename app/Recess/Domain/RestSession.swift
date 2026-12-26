import Foundation

enum Energy: String, Codable, CaseIterable, Hashable {
    case better, same, worse
}

struct RestSession: Codable, Equatable {
    let plan: RestPlan
    let minutes: Int
    let scene: RestScene?
    let need: RestNeed?
    var note: String
    var card: ReturnCard?
    var feedback: Energy?
    private(set) var endAt: Date
    private(set) var extensionMinutes = 0

    var extended: Bool { extensionMinutes > 0 }
    /// 反馈仍归于最初的方案，延长段统一静休，不重播引导。
    var currentPlan: RestPlan { extended ? .quiet : plan }

    init?(draft: RestDraft, plan: RestPlan, now: Date) {
        guard let minutes = draft.minutes, plan.supports(minutes: minutes),
              plan == .timer || draft.offers.contains(plan) else { return nil }

        self.plan = plan
        self.minutes = minutes
        scene = draft.scene
        need = draft.contextNeed
        note = draft.hasNote ? draft.note : ""
        endAt = now.addingTimeInterval(TimeInterval(minutes * 60))
    }

    /// 从磁盘解码时不会经过上面的初始化方法，恢复前需校验记录。
    var isValid: Bool {
        plan.supports(minutes: minutes)
            && extensionMinutes >= 0 && extensionMinutes < Int.max
            && endAt > .distantPast && endAt < .distantFuture
    }

    func remaining(at now: Date) -> Int {
        guard isValid, now < endAt else { return 0 }
        return Int(endAt.timeIntervalSince(now).rounded(.up))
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
