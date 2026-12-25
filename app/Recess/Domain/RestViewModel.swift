import Foundation
import Observation

/// The UI sends actions here. Tests supply a clock and a temporary store.
@Observable
final class RestViewModel {
    enum Page { case home, confirm, resting, result }

    private let store: RestStore
    private let now: () -> Date
    private var archive = RestArchive()
    private var excludedView = false

    private(set) var page = Page.home
    private(set) var plan = RestPlan.quiet
    var draft = RestDraft()
    var errorMessage: String?

    var session: RestSession? { archive.session }
    var reminderDate: Date? { page == .resting ? session?.endAt : nil }
    var personalized: Bool { archive.history != nil }
    var historyCount: Int { archive.history?.count ?? 0 }
    var matchesHistory: Bool { archive.history?.preferred(for: draft) == plan }
    var canSwap: Bool { options.count > 1 }

    private var options: [RestPlan] {
        draft.offers.filter { !excludedView || $0 != .view }
    }

    init(store: RestStore, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
        do {
            archive = try store.read()
            refresh()
        } catch is DecodingError {
            save(RestArchive())
            errorMessage = "本地记录无法读取，已回到首页。"
        } catch {
            errorMessage = "暂时无法读取本地记录，请解锁设备后重新打开。"
        }
    }

    func suggest() {
        guard page == .home, let first = options.first else { return }
        if let preferred = archive.history?.preferred(for: draft), options.contains(preferred) {
            plan = preferred
        } else {
            plan = first
        }
        page = .confirm
    }

    func changeConditions() {
        guard page == .confirm else { return }
        page = .home
    }

    func swap() {
        let choices = options
        guard page == .confirm, let index = choices.firstIndex(of: plan) else { return }
        plan = choices[(index + 1) % choices.count]
    }

    func excludeDistantView() {
        guard page == .confirm, plan == .view else { return }
        excludedView = true
        plan = options.first ?? .quiet
    }

    func start(timerOnly: Bool = false) {
        guard page == .confirm || (page == .home && timerOnly),
              session == nil,
              let active = RestSession(draft: draft, plan: timerOnly ? .timer : plan, now: now()) else {
            return
        }
        var next = archive
        next.session = active
        guard save(next) else { return }
        draft = RestDraft()
        page = .resting
    }

    /// Called on cold launch, when returning from the background and at deadlines.
    func refresh() {
        guard let session else { return }
        let time = now()
        if !session.isValid || session.isExpired(at: time) {
            var next = archive
            next.session = nil
            // Never render an expired card, even if the file system is unavailable.
            if !save(next) { archive = next }
            resetHome()
        } else {
            page = session.endAt > time ? .resting : .result
        }
    }

    func finishEarly() {
        guard page == .resting else { return }
        var next = archive
        next.session?.finishEarly(at: now())
        if save(next) { refresh() }
    }

    func extend() {
        guard page == .result else { return }
        var next = archive
        next.session?.extend(at: now())
        if save(next) { refresh() }
    }

    func editNote(_ text: String) {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text
        if page == .confirm || page == .home {
            draft.note = note
            if page == .confirm && !options.contains(plan) {
                plan = options.first ?? .quiet
            }
        } else {
            refresh()
            guard session != nil else { return }
            var next = archive
            next.session?.note = note
            save(next)
        }
    }

    func rate(_ energy: Energy) {
        guard page == .result else { return }
        var next = archive
        next.session?.feedback = session?.feedback == energy ? nil : energy
        save(next)
    }

    /// Both exit choices mean that the note can be discarded. Neither implies a rating.
    func leave() {
        guard page == .result, let session else { return }
        var next = archive
        if !session.isExpired(at: now()) { next.history?.record(session) }
        next.session = nil
        if save(next) { resetHome() }
    }

    func setPersonalization(_ enabled: Bool) {
        guard enabled != personalized else { return }
        var next = archive
        next.history = enabled ? FeedbackHistory() : nil
        save(next)
    }

    func clearHistory() {
        guard personalized else { return }
        var next = archive
        next.history = FeedbackHistory()
        save(next)
    }

    private func resetHome() {
        excludedView = false
        draft = RestDraft()
        plan = .quiet
        page = .home
    }

    @discardableResult
    private func save(_ next: RestArchive) -> Bool {
        do {
            try store.write(next)
            archive = next
            return true
        } catch {
            errorMessage = "无法更新本机记录。请检查可用空间后重试。"
            return false
        }
    }
}
