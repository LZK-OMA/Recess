import Foundation

/// Each cue occupies part of the original countdown. A resumed guide never
/// queues missed phrases or changes the end of the break.
enum GuideScript {
    private static let cues = [
        "把双手放在舒服的位置，先不看屏幕。",
        "放松手指，让手掌自然地摊开。",
        "双脚轻轻踩在地上，找个舒服的坐姿。",
        "放松肩膀，不用使劲。",
        "留意自己的呼吸，按平时的节奏就好。",
        "让下巴放松，肩膀自然垂下。",
        "听听周围的声音。",
        "再感受一下双手，让手指自然放松。",
        "现在，把注意力慢慢转回眼前。",
        "轻轻动一动手指，准备结束这次休息。"
    ]

    struct Cue: Equatable {
        let index: Int
        let text: String
    }

    static func cue(for session: RestSession, at time: Date) -> Cue? {
        let left = session.remaining(at: time)
        guard session.currentPlan == .guide, session.isValid, left > 8 else { return nil }
        let slot = max(0, session.minutes * 60 - left) / 30
        let index = session.minutes == 3 && slot == 5 ? cues.count - 1 : slot
        guard cues.indices.contains(index) else { return nil }
        return Cue(index: index, text: cues[index])
    }
}
