import Foundation

/// One atomic snapshot. Completing a session replaces the note with just the
/// opted-in feedback, so an interrupted write can't record the same break twice.
struct RestArchive: Codable, Equatable {
    var session: RestSession?
    var history: FeedbackHistory?
}

extension RestArchive {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        // Recover either independent section. When nothing survives, preserve
        // the normal decoding error so the app can report an unreadable file.
        do {
            session = try box.decodeIfPresent(RestSession.self, forKey: .session)
        } catch {
            guard let ratings = try? box.decode(FeedbackHistory.self, forKey: .history) else { throw error }
            history = ratings
            return
        }
        do {
            history = try box.decodeIfPresent(FeedbackHistory.self, forKey: .history)
        } catch {
            guard session != nil else { throw error }
        }
    }
}

struct RestStore {
    let file: URL

    func read() throws -> RestArchive {
        guard FileManager.default.fileExists(atPath: file.path) else { return RestArchive() }
        return try JSONDecoder().decode(RestArchive.self, from: Data(contentsOf: file))
    }

    func write(_ archive: RestArchive) throws {
        let manager = FileManager.default
        if archive == RestArchive() {
            if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
            return
        }
        var directory = file.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(archive)
        #if os(iOS)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}
