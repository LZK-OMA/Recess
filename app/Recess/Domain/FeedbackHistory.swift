/// 只保存匹配条件和反馈。数组按最近一次在前排序，不记录时间或学习留言。
struct FeedbackHistory: Codable, Equatable {
    private struct Context: Codable, Hashable {
        let scene: RestScene
        let need: RestNeed
        let minutes: Int
    }

    private struct Entry: Codable, Equatable {
        let plan: RestPlan
        let feedback: Energy
        let extended: Bool
    }

    private var groups: [Context: [Entry]] = [:]
    private static let limit = 3

    init() {}

    var count: Int { groups.values.reduce(0) { $0 + $1.count } }

    mutating func record(_ session: RestSession) {
        guard session.isValid, !session.routine.isCombination, let scene = session.scene, let need = session.need,
              let feedback = session.feedback else { return }

        let context = Context(scene: scene, need: need, minutes: session.minutes)
        let entry = Entry(plan: session.plan, feedback: feedback, extended: session.extended)
        var entries = groups[context] ?? []
        entries.insert(entry, at: 0)
        groups[context] = Array(entries.prefix(Self.limit))
    }

    func preferred(for draft: RestDraft, excludingView: Bool = false) -> RestPlan? {
        let offers = draft.offers.filter { !excludingView || $0 != .view }
        guard !draft.unverifiedDescription, !draft.quietRequested, offers.first != .guide,
              let scene = draft.scene, let need = draft.contextNeed,
              let minutes = draft.minutes else { return nil }

        let context = Context(scene: scene, need: need, minutes: minutes)
        guard let recent = groups[context] else { return nil }

        // 同一方案只看最新反馈。只计时和本次不可执行的方案不会出现在 offers 中。
        var candidates = Set(offers)
        for entry in recent.prefix(Self.limit) {
            if candidates.remove(entry.plan) != nil && entry.feedback == .better {
                return entry.plan
            }
        }
        return nil
    }
}
