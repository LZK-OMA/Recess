import Foundation

/// One newest-first list per exact context preserves the order between single
/// plans and routines. Each kind has its own three slots. There are no dates,
/// identifiers, notes, cards or model responses in this archive.
struct FeedbackHistory: Codable, Equatable {
    private struct Context: Codable, Hashable {
        let scene: RestScene
        let feelings: Set<RestFeeling>
        let minutes: Int

        init?(scene: RestScene?, feelings: Set<RestFeeling>, minutes: Int?) {
            guard let scene, let minutes, RestDraft.localMinutes.contains(minutes),
                  !feelings.isEmpty else { return nil }
            self.scene = scene
            self.feelings = feelings
            self.minutes = minutes
        }

        var singleNeed: RestNeed? { feelings.count == 1 ? feelings.first?.exactNeed : nil }
    }

    private struct Entry: Codable, Equatable {
        let routine: RestRoutine
        let feedback: Energy
        let extended: Bool
        let skipped: Bool
        let endedEarly: Bool

        var reusable: Bool {
            feedback == .better && (!routine.isCombination || (!skipped && !endedEarly))
        }
    }

    private var records: [Context: [Entry]] = [:]
    private static let limit = 3

    init() {}

    // Keep the original single-plan count separate from whole-routine ratings.
    var count: Int { records.values.reduce(0) { $0 + $1.filter { !$0.routine.isCombination }.count } }
    var combinationCount: Int { records.values.reduce(0) { $0 + $1.filter { $0.routine.isCombination }.count } }

    mutating func record(_ session: RestSession, at now: Date = Date()) {
        guard session.isValid, session.hasEnded(at: now), let feedback = session.feedback else { return }
        var feelings = session.feelings
        // Single-plan sessions from before the buttons only carry a need.
        if let need = session.need { feelings.insert(need.feeling) }
        guard let context = Context(scene: session.scene, feelings: feelings, minutes: session.minutes) else { return }
        if session.routine.isCombination {
            // An older in-progress routine may have no evidence of completion.
            guard session.endedEarly != nil else { return }
        } else {
            guard let need = session.need, need == context.singleNeed else { return }
        }
        let entry = Entry(routine: session.routine, feedback: feedback, extended: session.extended,
                          skipped: session.skipped, endedEarly: session.endedEarly == true)
        records[context] = Self.recent([entry] + (records[context] ?? []))
    }

    private static func recent(_ entries: [Entry]) -> [Entry] {
        var singles = 0, combinations = 0
        return entries.filter {
            if $0.routine.isCombination {
                combinations += 1
                return combinations <= limit
            }
            singles += 1
            return singles <= limit
        }
    }

    func preferredRoutine(for draft: RestDraft, excludingView: Bool = false) -> RestRoutine? {
        guard !draft.unverifiedDescription, !draft.quietRequested, draft.offers.first != .guide,
              let context = Context(scene: draft.scene, feelings: draft.sessionFeelings, minutes: draft.minutes),
              let entries = records[context] else { return nil }

        var seen: [RestRoutine] = []
        for entry in entries {
            let routine = entry.routine
            // A newer incomplete or non-positive rating also supersedes an
            // earlier rating for precisely this sequence and allocation.
            guard !seen.contains(routine) else { continue }
            seen.append(routine)
            guard entry.reusable, let first = routine.steps.first?.plan,
                  !excludingView || !routine.hasView,
                  draft.offers.first != .walk || first == .walk,
                  draft.allows(routine) else { continue }
            if !routine.isCombination {
                // A rating for a full single activity cannot rank a split
                // starting with the same activity, or any mixed feeling set.
                guard let need = draft.contextNeed, context.singleNeed == need,
                      draft.routine(for: first) == routine else { continue }
            }
            return routine
        }
        return nil
    }

    func preferred(for draft: RestDraft, excludingView: Bool = false) -> RestPlan? {
        preferredRoutine(for: draft, excludingView: excludingView)?.steps.first?.plan
    }

    // A damaged rating (e.g. an unknown activity) must not discard an
    // unrelated active session, its return card, or the other valid ratings.
    private struct Saved<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) { value = try? Value(from: decoder) }
    }

    // Codable writes a dictionary with structured keys as alternating keys
    // and values. Always consume the whole pair, even for an unknown context.
    private struct SavedGroups<Key: Decodable, Rating: Decodable>: Decodable {
        var pairs: [(Key, [Saved<Rating>])] = []

        init(from decoder: Decoder) throws {
            var list = try decoder.unkeyedContainer()
            while !list.isAtEnd {
                let key = try list.decode(Saved<Key>.self).value
                guard !list.isAtEnd else { break }
                let ratings = try list.decode(Saved<[Saved<Rating>]>.self).value
                if let key, let ratings { pairs.append((key, ratings)) }
            }
        }
    }

    /// The previous format stored only a single, mappable need per group.
    /// Migrate in order without interpreting an old rating as a combination.
    private struct LegacyHistory: Decodable {
        struct Key: Decodable, Hashable {
            let scene: RestScene
            let need: RestNeed
            let minutes: Int
        }
        struct Rating: Decodable {
            let plan: RestPlan
            let feedback: Energy
            let extended: Bool
        }
        let groups: SavedGroups<Key, Rating>
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        if box.contains(.records) {
            guard let decoded = try? box.decode(SavedGroups<Context, Entry>.self, forKey: .records) else { return }
            for (context, entries) in decoded.pairs where !context.feelings.isEmpty {
                let valid = entries.compactMap(\.value).filter {
                    $0.routine.isValid(for: context.minutes)
                        && ($0.routine.isCombination || (context.singleNeed != nil && !$0.skipped))
                }
                if !valid.isEmpty { records[context] = Self.recent(valid) }
            }
        } else {
            guard let legacy = try? LegacyHistory(from: decoder) else { return }
            for (old, ratings) in legacy.groups.pairs {
                guard let context = Context(scene: old.scene, feelings: [old.need.feeling],
                                            minutes: old.minutes) else { continue }
                let valid = ratings.prefix(Self.limit).compactMap(\.value)
                    .filter { $0.plan.supports(minutes: old.minutes) }
                if !valid.isEmpty {
                    records[context] = valid.map {
                        Entry(routine: .single($0.plan, minutes: old.minutes), feedback: $0.feedback,
                              extended: $0.extended, skipped: false, endedEarly: false)
                    }
                }
            }
        }
    }
}
