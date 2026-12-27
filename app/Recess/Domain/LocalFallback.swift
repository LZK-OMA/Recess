extension RestDraft {
    /// A display and session snapshot only. The editable draft keeps its note,
    /// preferences and any previously reviewed study record.
    static func localFallback(for request: AssistanceRequest, constrained: RestDraft) -> RestDraft {
        var local = constrained
        local.resetSchedule()
        local.canLeave = false
        local.wantsWalk = false
        local.wantsGuide = false
        local.movementChosen = true
        local.soundChosen = true

        // A failed correction may use the user's taps and the latest explicit
        // needs, never a previous model's interpretation or allocation.
        let text = request.correction ?? request.draft.note
        guard local.supportsAssistance, local.unverifiedDescription, !local.quietRequested,
              !request.draft.isPersonalNote, local.note == request.draft.note,
              local.note.utf8.count <= AssistanceRequest.maxBytes,
              text.utf8.count <= AssistanceRequest.maxBytes else { return local }
        let evidence = PreviewAssistant().interpret(AssistanceRequest(draft: RestDraft(note: text)))
        let signals = evidence.routineSignals
        guard !signals.wantsStillness, evidence.need != .quiet || signals.rejectsMovement else {
            return local
        }

        // A permission in the text cannot lift a veto in the constrained draft.
        local.excludesStretch = local.excludesStretch || signals.rejectsMovement
        local.excludesView = local.excludesView || signals.rejectsView
        local.verifiedStiffness = signals.stiff == true
        local.verifiedEyes = signals.eyes == true
        if signals.watchingComputer == true { local.watchingComputer = true }

        // As for a checked suggestion, only the separate plan snapshot can
        // unlock active offers. Unclear input keeps the original quiet-only path.
        if local.wantsStretch || (local.wantsEyeRest && !local.excludesView) {
            local.note = ""
        }
        return local
    }
}
