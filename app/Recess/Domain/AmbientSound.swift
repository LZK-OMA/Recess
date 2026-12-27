import Foundation

/// Only these bundled recordings can be offered. Neither a note nor a
/// model response can supply a filename or select a track.
enum AmbientSound: String, CaseIterable {
    case rain = "RecessRain"
    case forest = "RecessForest"
    case sea = "RecessSea"

    var title: String {
        switch self {
        case .rain: "雨声"
        case .forest: "林间鸟鸣"
        case .sea: "海浪声"
        }
    }

    func resourceURL(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: rawValue, withExtension: "m4a")
            ?? bundle.url(forResource: rawValue, withExtension: "m4a", subdirectory: "Ambience")
    }

    static func available(for session: RestSession, at now: Date,
                          outputs: [AudioRoutePolicy.Output],
                          resource: (Self) -> URL?) -> [Self: URL] {
        guard session.allowsAmbientSound, !session.extended,
              session.remaining(at: now) > 0, AudioRoutePolicy.canRequest(outputs) else { return [:] }
        var files: [Self: URL] = [:]
        for sound in allCases {
            if let url = resource(sound), url.isFileURL { files[sound] = url }
        }
        return files
    }
}
