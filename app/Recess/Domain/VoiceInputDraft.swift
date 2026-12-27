import Foundation

/// Ephemeral dictation. Neither the recording nor a partial result is a note.
struct VoiceInputDraft {
    enum Phase { case ready, requesting, recording, finishing, review }

    private(set) var phase = Phase.ready
    private(set) var transcript = ""
    private(set) var requestID: UUID?

    var canAdd: Bool {
        phase == .review && !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func begin() -> UUID? {
        guard phase == .ready else { return nil }
        let id = UUID()
        phase = .requesting
        requestID = id
        return id
    }

    mutating func authorized(_ id: UUID) -> Bool {
        guard requestID == id, phase == .requesting else { return false }
        phase = .recording
        return true
    }

    mutating func stop() -> UUID? {
        guard phase == .recording else { return nil }
        phase = .finishing
        return requestID
    }

    mutating func receive(_ text: String, for id: UUID) {
        guard requestID == id, phase == .recording || phase == .finishing else { return }
        transcript = text
    }

    mutating func finish(_ id: UUID) {
        guard requestID == id else { return }
        requestID = nil
        phase = transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .ready : .review
        if phase == .ready { transcript = "" }
    }

    mutating func edit(_ text: String) {
        guard phase == .review else { return }
        transcript = text
    }

    mutating func add(to note: String) -> String? {
        guard canAdd else { return nil }
        let separator = note.isEmpty || note.hasSuffix("\n") ? "" : "\n"
        let addition = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        return note + separator + addition
    }

    mutating func cancel() { self = Self() }
}
