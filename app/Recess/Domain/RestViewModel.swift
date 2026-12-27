import Foundation
import Observation

/// The UI sends actions here. Tests supply a clock and a temporary store.
@Observable
final class RestViewModel {
    enum Page { case home, confirm, resting, result }

    private let store: RestStore
    private let now: () -> Date
    private let assistant: any RestAssistant
    private let cloud: any RestAssistant
    private let timeout: Duration?
    private var archive = RestArchive()
    private var lastSkip: Date?
    private var preview: CheckedSuggestion?
    private var localSelection: RestDraft?
    private var pendingLocal: RestDraft?
    private var draftCard: ReturnCard?
    private var hasManualCard = false
    private var pendingID: UUID?
    private var sendingOnline = false
    private(set) var consent: DeepSeekConsent?
    private(set) var lastSentCorrectionID: UUID?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    #if DEBUG
    @ObservationIgnored var failNextResultEditForTesting = false
    @ObservationIgnored private(set) var lastReviewCode: String?
    @ObservationIgnored private(set) var lastProgressIssue: SuggestionRejection.ProgressIssue?
    @ObservationIgnored private(set) var lastActionIssue: SuggestionRejection.ActionIssue?
    @ObservationIgnored private var sendTime: ContinuousClock.Instant?
    @ObservationIgnored private var fallbackSendTime: ContinuousClock.Instant?
    @ObservationIgnored private(set) var lastTerminalMs: Int?
    private(set) var lastVisibleMs: Int?
    private(set) var consentSheetClosed = false

    // A piped console can buffer print() until after the app is terminated.
    // Write each complete line directly, without changing process-wide buffering.
    @ObservationIgnored var reviewOutput = FileHandle.standardOutput

    private func emitReviewLine(_ line: String) {
        try? reviewOutput.write(contentsOf: Data((line + "\n").utf8))
    }

    // Relative times only. Never emit wall time, identifiers or request data.
    private enum TimingStage: String { case analyze, terminal, localVisible }

    @discardableResult
    private func trace(_ stage: TimingStage, since start: ContinuousClock.Instant) -> Int {
        let parts = start.duration(to: .now).components
        let ms = Int(parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000)
        emitReviewLine("[Recess.timing] stage=\(stage.rawValue) ms=\(ms)")
        return ms
    }

    func consentSheetDidClose() {
        consentSheetClosed = true
    }

    func localPlanBecameVisible() {
        guard let start = fallbackSendTime, consentSheetClosed, page == .confirm,
              !preparing, !isPreview else { return }
        fallbackSendTime = nil
        lastVisibleMs = trace(.localVisible, since: start)
    }
    #endif

    private enum ReviewEvent: String {
        case acceptedCard, acceptedNoTask, preservedManual
        case rejected, unsupportedDuration, noChanges, invalidInput
        case clientDeadline, transportTimeout, relayTimeout, transportFailure, relayFailure, decodingFailure
        case keyUnavailable, authenticationFailed, accessDenied, quotaExceeded, rateLimited, serviceFailure
    }

    /// Emit only a fixed category for a current, authorized request.
    /// Timing markers are separate from this single terminal event.
    private func record(_ event: ReviewEvent, reason: SuggestionRejection? = nil) {
        #if DEBUG
        guard sendingOnline else { return }
        let code = event.rawValue + (reason.map { "." + $0.code } ?? "")
        if case let .progressMismatch(issue)? = reason {
            lastProgressIssue = issue
            emitReviewLine("[Recess.review] progress.\(issue.rawValue)")
        } else if case let .actionMismatch(issue)? = reason {
            lastActionIssue = issue
            emitReviewLine("[Recess.review] action.\(issue.rawValue)")
        } else if reason == .soundMissing {
            emitReviewLine("[Recess.review] sound.missing")
        } else if reason == .soundMismatch {
            emitReviewLine("[Recess.review] sound.conflict")
        }
        lastReviewCode = code
        emitReviewLine("[Recess.ai] \(code)")
        if let sendTime { lastTerminalMs = trace(.terminal, since: sendTime) }
        #endif
    }

    private(set) var page = Page.home
    private(set) var plan = RestPlan.quiet
    var draft = RestDraft.fresh {
        didSet {
            guard draft != oldValue else { return }
            cancelRequest()
            preview = nil
            localSelection = nil
            previewNotice = nil
            if oldValue.note != draft.note {
                draftCard = nil
                hasManualCard = false
            }
            if page == .home || page == .confirm {
                // Adding a personal reminder cannot undo a manually swapped
                // recommendation, even when the default would rank higher.
                var comparison = oldValue
                comparison.note = draft.note
                comparison.isPersonalNote = draft.isPersonalNote
                if draft.isPersonalNote, oldValue.isPersonalNote || !oldValue.hasNote,
                   comparison == draft, options.contains(plan) { return }
                selectPlan()
            }
        }
    }
    var previewMode = PreviewMode.off {
        didSet { if oldValue != previewMode { dismissConsent() } }
    }
    private(set) var previewNotice: String?
    var errorMessage: String?

    var preparing: Bool { pendingID != nil }
    var isPreview: Bool { preview != nil }
    var usingDeepSeek: Bool { preparing ? sendingOnline : preview?.online == true }
    var reasonQuote: String? { !routine.isCombination && preview?.first == plan ? preview?.reasonQuote : nil }
    var differences: [String] { preview?.differences ?? [] }
    var conditions: RestDraft { preview?.conditions ?? localSelection ?? draft }
    var isLocalRecommendation: Bool { localSelection != nil }
    var localWhileWaiting: RestRoutine? {
        guard let pendingLocal, let first = pendingLocal.offers.first else { return nil }
        return pendingLocal.routine(for: first)
    }
    var returnCard: ReturnCard? { session == nil ? draftCard : session?.card }
    var session: RestSession? { archive.session }
    var reminderDate: Date? { page == .resting ? session?.endAt : nil }
    var personalized: Bool { archive.history != nil }
    var historyCount: Int { archive.history?.count ?? 0 }
    var combinationHistoryCount: Int { archive.history?.combinationCount ?? 0 }
    var totalHistoryCount: Int { historyCount + combinationHistoryCount }
    private var historyPick: RestRoutine? {
        localSelection == nil ? archive.history?.preferredRoutine(for: conditions) : nil
    }
    var matchesHistory: Bool { session == nil && historyPick == routine }
    // Apply history only to the displayed selection. A correction, a swap
    // or clearing history can always return to the original checked reply.
    private var selectedDraft: RestDraft {
        var selected = conditions
        if let match = historyPick, match.isCombination, match.steps.first?.plan == plan {
            try? selected.acceptSchedule(match)
        }
        return selected
    }
    var isPersonalNote: Bool { draft.isPersonalNote }
    var routine: RestRoutine {
        if let session { return session.extended ? .single(.quiet, minutes: 1) : session.routine }
        return selectedDraft.routine(for: plan)
    }
    var canSwap: Bool { options.count > 1 }

    private var options: [RestPlan] { conditions.offers }

    private static var appService: any RestAssistant {
        #if RECESS_FIXTURE
        return DeepSeekAssistant()
        #else
        return TongjiAssistant()
        #endif
    }

    init(store: RestStore, now: @escaping () -> Date = Date.init,
         assistant: any RestAssistant = PreviewAssistant(),
         cloud: any RestAssistant = appService, timeout: Duration? = nil) {
        self.store = store
        self.now = now
        self.assistant = assistant
        self.cloud = cloud
        self.timeout = timeout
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

    func chooseMinutes(_ minutes: Int) {
        guard page == .home, RestDraft.localMinutes.contains(minutes) else { return }
        var updated = draft
        updated.minutes = minutes
        updated.usesDefaultDuration = false
        updated.limitActivitiesToDuration()
        draft = updated
    }

    func setMovement(leave: Bool, walk: Bool) {
        guard page == .home, !walk || (leave && draft.supportsWalk) else { return }
        var updated = draft
        updated.canLeave = leave
        updated.wantsWalk = walk
        if walk {
            updated.releaseTextQuietRestriction()
            // Walking does not imply permission to stretch.
            updated.declinedExercise = false
        }
        updated.movementChosen = true
        draft = updated
    }

    func setGuide(_ enabled: Bool) {
        guard page == .home, !enabled || RestPlan.guide.supports(minutes: draft.minutes ?? 0) else { return }
        var updated = draft
        if enabled { updated.releaseTextQuietRestriction() }
        updated.wantsGuide = enabled
        updated.soundChosen = true
        draft = updated
    }

    func toggleFeeling(_ feeling: RestFeeling) {
        guard page == .home else { return }
        var selected = draft.feelings
        if !selected.insert(feeling).inserted { selected.remove(feeling) }
        draft.setFeelings(selected)
    }

    func clearFeelings() {
        guard page == .home else { return }
        draft.setFeelings([])
    }

    func setPersonalNote(_ value: Bool) {
        guard page == .home || page == .confirm, isPersonalNote != value else { return }
        if !hasManualCard { draftCard = nil }
        draft.isPersonalNote = value
    }

    /// A local refinement changes the checked schedule, not the verified
    /// study card. It must not create a second AI request.
    private func refine(_ change: (inout RestDraft) -> Void) {
        guard page == .home || page == .confirm, !preparing else { return }
        dismissConsent()
        let reviewed = preview
        let previousLocal = localSelection
        var revised = draft
        change(&revised)
        draft = revised
        if var checked = reviewed {
            change(&checked.conditions)
            checked.conditions.resetSchedule()
            preview = checked
        } else if var local = previousLocal {
            change(&local)
            local.resetSchedule()
            localSelection = local
        }
        selectPlan()
    }

    func canAddFeeling(_ feeling: RestFeeling) -> Bool {
        guard page == .confirm, !preparing, (conditions.minutes ?? 0) >= 2,
              !conditions.unverifiedDescription, !conditions.quietRequested,
              plan != .guide && plan != .walk else { return false }
        switch feeling {
        case .stiff: return !conditions.wantsStretch && !conditions.excludesStretch
        case .eyes: return !conditions.wantsEyeRest && !conditions.excludesView
        default: return false
        }
    }

    func addFeeling(_ feeling: RestFeeling) {
        guard canAddFeeling(feeling) else { return }
        refine { selection in
            let existing = selection.wantsStretch
            selection.setFeelings(selection.feelings.union([feeling]))
            if existing && !selection.feelings.contains(.stiff) { selection.verifiedStiffness = true }
        }
        // A new choice on the confirmation page outranks the earlier suggestion.
        // Short breaks can fit a single stretch even without a quiet tail.
        if feeling == .stiff, options.contains(.ease) {
            plan = .ease
        } else if feeling == .eyes, conditions.combination == nil, options.contains(.view) {
            plan = .view
        }
    }

    func chooseQuiet() {
        refine { selection in
            selection.setFeelings(selection.feelings.union([.quiet]))
            selection.canLeave = false
            selection.wantsWalk = false
            selection.wantsGuide = false
            selection.soundChosen = true
            selection.movementChosen = true
        }
    }

    func suggest(simulate: Bool = true) {
        guard page == .home, !options.isEmpty else { return }
        dismissConsent()
        if simulate && draft.unverifiedDescription && draft.supportsAssistance && previewMode != .off {
            guard let snapshot = initialSelection(PreviewAssistant.requestedDuration(in: draft.note)) else { return }
            let request = AssistanceRequest(draft: snapshot)
            draft = tightenedDraft(for: request)
            page = .confirm
            analyze(request)
        } else {
            page = .confirm
        }
    }

    private func initialSelection(_ duration: BreakDuration) -> RestDraft? {
        var snapshot = draft
        if snapshot.usesDefaultDuration, duration != .unspecified {
            snapshot.minutes = duration.value
            snapshot.usesDefaultDuration = false
            snapshot.limitActivitiesToDuration()
            guard snapshot.supportsAssistance else {
                reselectDuration(keeping: snapshot)
                return nil
            }
        }
        return snapshot
    }

    func requestDeepSeek() {
        guard page == .home, draft.unverifiedDescription, draft.supportsAssistance, previewMode == .off,
              consent == nil else { return }
        let duration = PreviewAssistant.requestedDuration(in: draft.note)
        guard let snapshot = initialSelection(duration) else { return }
        if cloud is DeepSeekAssistant || cloud is TongjiAssistant { DeepSeekAssistant.prepareTransport() }
        consent = DeepSeekConsent(request: AssistanceRequest(draft: snapshot), duration: duration)
    }

    func dismissConsent() {
        consent = nil
    }

    func stayLocal(_ id: UUID) {
        guard !isPersonalNote, let snapshot = consent, snapshot.id == id else { return }
        dismissConsent()
        guard applyLocalLimits(snapshot.request) else { return }
        if page == .home {
            draft = tightenedDraft(for: snapshot.request)
            suggest(simulate: false)
        } else {
            keepOriginal()
        }
        localSelection = .localFallback(for: snapshot.request, constrained: draft)
        selectPlan()
    }

    func sendOnce(_ id: UUID) {
        guard !isPersonalNote, let snapshot = consent, snapshot.id == id else { return }
        let tapped = ContinuousClock.now
        dismissConsent()
        if snapshot.request.correction == nil {
            // Any draft edit already invalidates consent. Adopt the duration
            // shown on the sheet only after this explicit decision.
            guard page == .home, snapshot.request.draft.supportsAssistance else { return }
            draft = tightenedDraft(for: snapshot.request)
            selectPlan()
            page = .confirm
        } else {
            guard page == .confirm, usingDeepSeek, !preparing,
                  applyLocalLimits(snapshot.request) else { return }
            lastSentCorrectionID = id
        }
        analyze(snapshot.request, authorizedAt: tapped)
    }

    /// Keep all confirmed restrictions together, even when the requested
    /// duration will need to be replaced. Never grant new permissions here.
    private func tightenedDraft(for request: AssistanceRequest) -> RestDraft {
        // A correction's request contains the last interpretation. Start
        // from the user's local settings instead. Only confirmed restrictions
        // should outlive that interpretation if the text is edited or removed.
        var updated = request.correction == nil ? request.draft : draft
        let text = request.correction ?? request.draft.note
        guard text.utf8.count <= AssistanceRequest.maxBytes else { return updated }
        let limits = PreviewAssistant().interpret(AssistanceRequest(draft: RestDraft(note: text)))
        if request.correction != nil {
            if let minutes = limits.minutes {
                updated.minutes = minutes
                updated.usesDefaultDuration = false
            } else if PreviewAssistant.requestedDuration(in: text) == .invalid {
                updated.minutes = nil
            }
        }
        updated.limitActivitiesToDuration()
        if limits.routineSignals.rejectsView { updated.excludesView = true }
        if limits.routineSignals.wantsStillness { updated.quietOnly = true }
        if limits.movement == .stay || updated.quietOnly {
            updated.canLeave = false
            updated.wantsWalk = false
            updated.movementChosen = true
            if limits.excludesStretch {
                updated.excludesStretch = true
                if request.correction != nil { updated.supersededStretchPermission = true }
            }
        }
        if limits.wantsGuide == false || updated.quietOnly {
            updated.wantsGuide = false
            updated.soundChosen = true
        }
        return updated
    }

    /// Cancelling the disclosure sheet never reaches this point.
    private func applyLocalLimits(_ request: AssistanceRequest, keepUnchangedPreview: Bool = false) -> Bool {
        guard request.correction != nil else { return true }
        let updated = tightenedDraft(for: request)
        guard updated.supportsAssistance else {
            reselectDuration(keeping: updated)
            return false
        }
        // A local correction with no recognized limits may be a no-op. In
        // that case keep the preview and the user's selection until review.
        if !keepUnchangedPreview || updated != draft { draft = updated }
        return true
    }

    private func reselectDuration(keeping confirmed: RestDraft) {
        // Discard the old preview before installing the stricter settings.
        changeConditions()
        var updated = confirmed
        updated.minutes = nil
        draft = updated
        previewNotice = "请重新选择 1～30 分钟，按整分钟计。"
    }

    private func selectPlan() {
        let choices = options
        if conditions.quietRequested {
            plan = .quiet
        } else if let explicit = choices.first, explicit == .guide || explicit == .walk {
            plan = explicit
        } else if let preferred = historyPick?.steps.first?.plan {
            plan = preferred
        } else if conditions.localOnlyFeelings, let local = choices.first {
            // The request intentionally omits these taps. Keep them when
            // ranking the verified schedules on this device.
            plan = local
        } else if let proposed = conditions.suggestedRoutine?.steps.first?.plan, choices.contains(proposed) {
            plan = proposed
        } else if conditions.combination != nil {
            plan = .ease
        } else if conditions.excludesStretch && conditions.wantsEyeRest && choices.contains(.view) {
            plan = .view
        } else if let first = preview?.first, choices.contains(first) {
            plan = first
        } else {
            plan = choices.first ?? .quiet
        }
    }

    @discardableResult
    func correct(_ input: String) -> Bool {
        let correction = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard page == .confirm, isPreview, !correction.isEmpty, !preparing, consent == nil else { return false }
        // Both paths must be able to check the entire correction before it is
        // offered for confirmation. A truncated prefix could omit a veto.
        guard correction.utf8.count <= AssistanceRequest.maxBytes else {
            previewNotice = AssistanceRequest.correctionTooLong
            return false
        }
        var current = conditions
        current.resetSchedule()
        current.note = draft.note
        let request = AssistanceRequest(draft: current, correction: correction)
        if usingDeepSeek {
            consent = DeepSeekConsent(request: request, duration: PreviewAssistant.requestedDuration(in: correction))
        } else if applyLocalLimits(request, keepUnchangedPreview: true) {
            // Skip, direct start and editing must see the new restrictions
            // even if they happen before the analysis task gets to run.
            analyze(request)
        }
        return true
    }

    /// Direct requests offer a usable local choice while waiting. Controlled
    /// relay tests reserve the last 100 ms of three seconds for rendering.
    static func analysisBudget(_ timeout: Duration, online: Bool, direct: Bool = false) -> Duration {
        guard online else { return timeout }
        return min(timeout, direct ? .seconds(TongjiAssistant.limit) : .milliseconds(2900))
    }

    private func analyze(_ request: AssistanceRequest, authorizedAt: ContinuousClock.Instant? = nil) {
        cancelRequest()
        let online = authorizedAt != nil
        let id = UUID()
        let mode = online ? PreviewMode.off : previewMode
        let provider = online ? cloud : assistant
        sendingOnline = online
        #if DEBUG
        lastReviewCode = nil
        lastProgressIssue = nil
        lastActionIssue = nil
        lastTerminalMs = nil
        lastVisibleMs = nil
        if let authorizedAt {
            sendTime = authorizedAt
            consentSheetClosed = false
            emitReviewLine("[Recess.timing] stage=send ms=0")
            trace(.analyze, since: authorizedAt)
        }
        #endif
        // Include local preparation after the one-time send action in the budget.
        let direct = provider is TongjiAssistant
        let limit = timeout ?? (direct ? .seconds(TongjiAssistant.limit) : .seconds(3))
        let budget = Self.analysisBudget(limit, online: online, direct: direct)
        let deadline = (authorizedAt ?? ContinuousClock.now).advanced(by: budget)
        pendingID = id
        if online { pendingLocal = .localFallback(for: request, constrained: draft) }
        previewNotice = nil
        // Independent deadline: even a provider that ignores cancellation cannot
        // delay the local fallback, or publish a late result after this ID expires.
        watchdog = Task { @MainActor [weak self] in
            // Don't request any scheduling slack at the UI deadline. The
            // main actor and rendering can still add measurable delay.
            do { try await Task.sleep(until: deadline, tolerance: .zero, clock: .continuous) }
            catch { return }
            self?.expire(id: id)
        }
        // Dispatch the authorized work immediately. Waiting for the sheet and
        // navigation changes on the main actor can eat into the review budget.
        work = Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<CheckedSuggestion, Error>
            do {
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else {
                    await self?.expire(id: id)
                    return
                }
                result = .success(try await provider.checkedSuggestion(request, mode: mode, online: online))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            await self?.resolve(result, request: request, id: id, deadline: deadline)
        }
    }

    private var timeoutNotice: String {
        if let pendingLocal, !pendingLocal.unverifiedDescription {
            return "AI 响应超时，已根据你的需求安排本机方案。"
        }
        #if DEBUG && RECESS_FIXTURE
        return "等待超时，已为你安排安静休息。"
        #else
        return sendingOnline ? "AI 响应超时，已为你安排安静休息。" : "等待超时，已为你安排安静休息。"
        #endif
    }

    @MainActor
    private func expire(id: UUID) {
        fallback(id: id, event: .clientDeadline, notice: timeoutNotice)
    }

    @MainActor
    private func resolve(_ result: Result<CheckedSuggestion, Error>, request: AssistanceRequest,
                         id: UUID, deadline: ContinuousClock.Instant) {
        guard pendingID == id, page == .confirm else { return }
        guard ContinuousClock.now < deadline else { return expire(id: id) }
        let online = sendingOnline
        do {
            let checked = try result.get()
            // A correction only revises the break. Its reply still has to pass
            // all checks, but can't replace the card already shown for this note.
            let card = request.correction == nil ? checked.card : draftCard
            let noTask = card?.isEmpty == true && !hasManualCard
            record(hasManualCard ? .preservedManual : (noTask ? .acceptedNoTask : .acceptedCard))
            cancelRequest()
            // A note can authorize a suggestion for this review, but cannot
            // silently opt the local draft into moving, sound or new feelings.
            var local = draft
            local.quietOnly = checked.conditions.quietOnly
            local.excludesView = checked.conditions.excludesView
            local.excludesStretch = checked.conditions.excludesStretch
            if !checked.conditions.canLeave && local.canLeave {
                local.canLeave = false
                local.wantsWalk = false
                local.movementChosen = true
            }
            if !checked.conditions.wantsGuide && local.wantsGuide {
                local.wantsGuide = false
                local.soundChosen = true
            }
            draft = local
            preview = checked
            if !hasManualCard { draftCard = card }
            if online && noTask {
                previewNotice = "已保留你的留言，你也可以手动补充学习进度。"
            }
            selectPlan()
        } catch let reason as SuggestionRejection {
            fallback(id: id, event: .rejected, reason: reason,
                     notice: localNotice("这次的建议不太符合你的需求。"))
        } catch CorrectionIssue.unsupportedDuration {
            record(.unsupportedDuration)
            reselectDuration(keeping: tightenedDraft(for: request))
        } catch CorrectionIssue.noChanges {
            if online {
                fallback(id: id, event: .noChanges, notice: "暂时没看懂你想调整什么。你可以返回首页调整。")
                return
            }
            cancelRequest()
            previewNotice = "暂时没看懂你想调整什么，已保留原方案。"
        } catch DeepSeekAssistant.Failure.tooLong {
            fallback(id: id, event: .invalidInput, notice: "内容太长，未发送。请缩短留言后重试。")
        } catch let error as TongjiAssistant.Failure {
            let event: ReviewEvent
            switch error {
            case .missingKey, .locked, .projectFile: event = .keyUnavailable
            case .unauthorized: event = .authenticationFailed
            case .forbidden: event = .accessDenied
            case .quota: event = .quotaExceeded
            case .busy: event = .rateLimited
            case .unavailable: event = .serviceFailure
            case .invalidResponse: event = .decodingFailure
            }
            fallback(id: id, event: event, notice: localNotice(error.notice))
        } catch DeepSeekAssistant.Failure.relayTimeout {
            fallback(id: id, event: .relayTimeout, notice: timeoutNotice)
        } catch let error as URLError where error.code == .timedOut {
            fallback(id: id, event: .transportTimeout, notice: timeoutNotice)
        } catch is URLError {
            fallback(id: id, event: .transportFailure, notice: localNotice("暂时无法连接 AI 服务。"))
        } catch DeepSeekAssistant.Failure.unavailable {
            fallback(id: id, event: .relayFailure, notice: localNotice("暂时无法生成建议。"))
        } catch {
            fallback(id: id, event: .decodingFailure, notice: localNotice("暂时无法生成建议。"))
        }
    }

    private func localNotice(_ message: String) -> String {
        message + (draftCard?.isEmpty == false
            ? "学习记录已保留，可以直接休息。"
            : "可以直接休息，也可以手动记录学习进度。")
    }

    /// Leave the proposed routine behind, retaining any previously checked
    /// card. Changing the source text or switching to a personal note clears it.
    func keepOriginal() {
        // A tap rendered just before a timeout may arrive after its fallback.
        guard page == .confirm, localSelection == nil else { return }
        let local = pendingLocal
        cancelRequest()
        if let minutes = preview?.conditions.minutes, minutes != draft.minutes {
            draft.minutes = minutes
        }
        preview = nil
        localSelection = local
        previewNotice = nil
        selectPlan()
    }

    private func fallback(id: UUID, event: ReviewEvent, reason: SuggestionRejection? = nil, notice: String) {
        guard pendingID == id else { return }
        #if DEBUG
        let start = sendTime
        #endif
        record(event, reason: reason)
        keepOriginal()
        previewNotice = notice
        #if DEBUG
        fallbackSendTime = start
        #endif
    }

    private func cancelRequest() {
        dismissConsent()
        #if DEBUG
        sendTime = nil
        fallbackSendTime = nil
        #endif
        pendingID = nil
        pendingLocal = nil
        sendingOnline = false
        watchdog?.cancel()
        watchdog = nil
        work?.cancel()
        work = nil
    }

    func changeConditions() {
        guard page == .confirm else { return }
        cancelRequest()
        preview = nil
        localSelection = nil
        previewNotice = nil
        page = .home
        selectPlan()
    }

    func swap() {
        let choices = options
        guard page == .confirm || page == .home, let index = choices.firstIndex(of: plan) else { return }
        plan = choices[(index + 1) % choices.count]
    }

    func excludeDistantView() {
        guard routine.hasView else { return }
        refine { $0.excludesView = true }
    }

    func excludeStretch() {
        guard routine.hasStretch || plan == .walk else { return }
        refine {
            $0.excludesStretch = true
            $0.declinedExercise = true
            $0.canLeave = false
            $0.wantsWalk = false
            $0.movementChosen = true
        }
    }

    func start(timerOnly: Bool = false) {
        guard page == .confirm || page == .home,
              session == nil else { return }
        if preparing { keepOriginal() }
        guard var active = RestSession(draft: selectedDraft, plan: timerOnly ? .timer : plan, now: now(),
                                       routine: timerOnly ? nil : routine) else {
            return
        }
        active.note = draft.hasNote ? draft.note : ""
        active.card = draft.hasNote ? draftCard : nil
        var next = archive
        next.session = active
        guard save(next) else { return }
        cancelRequest()
        lastSkip = nil
        page = .resting
        draft = RestDraft()
        draftCard = nil
        hasManualCard = false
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
            page = session.hasEnded(at: time) ? .result : .resting
        }
    }

    func skipStep(_ index: Int) {
        let time = now()
        guard page == .resting, lastSkip.map({ time.timeIntervalSince($0) >= 0.45 }) ?? true else { return }
        var next = archive
        guard next.session?.skipStep(index, at: time) == true else { return }
        if save(next) { lastSkip = time }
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

    @discardableResult
    func editNote(_ text: String) -> Bool {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text
        if page == .confirm || page == .home {
            draft.note = note
            if page == .confirm && !options.contains(plan) {
                plan = options.first ?? .quiet
            }
            return true
        } else {
            refresh()
            guard session != nil else { return false }
            var next = archive
            next.session?.note = note
            next.session?.card = nil
            return save(next)
        }
    }

    @discardableResult
    func editCard(_ card: ReturnCard) -> Bool {
        if page == .confirm && draft.hasNote {
            if preparing { keepOriginal() } else { dismissConsent() }
            // A saved edit supersedes any notice about the previous card.
            previewNotice = nil
            hasManualCard = true
            draftCard = card.isEmpty ? nil : card
            return true
        }
        guard page == .result else { return false }
        refresh()
        guard page == .result, session?.note.isEmpty == false else { return false }
        var next = archive
        next.session?.card = card.isEmpty ? nil : card
        return save(next)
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
        let time = now()
        if !session.isExpired(at: time) { next.history?.record(session, at: time) }
        next.session = nil
        if save(next) { resetHome() }
    }

    func setPersonalization(_ enabled: Bool) {
        guard enabled != personalized else { return }
        var next = archive
        next.history = enabled ? FeedbackHistory() : nil
        if save(next) { selectPlan() }
    }

    func clearHistory() {
        guard personalized else { return }
        var next = archive
        next.history = FeedbackHistory()
        if save(next) { selectPlan() }
    }

    private func resetHome() {
        lastSkip = nil
        draft = .fresh
        draftCard = nil
        hasManualCard = false
        plan = .quiet
        page = .home
    }

    @discardableResult
    private func save(_ next: RestArchive) -> Bool {
        do {
            #if DEBUG
            if failNextResultEditForTesting, page == .result, let edited = next.session,
               edited.card != session?.card || edited.note != session?.note {
                failNextResultEditForTesting = false
                throw CocoaError(.fileWriteOutOfSpace)
            }
            #endif
            try store.write(next)
            archive = next
            return true
        } catch {
            errorMessage = "无法更新本机记录。请检查可用空间后重试。"
            return false
        }
    }
}
