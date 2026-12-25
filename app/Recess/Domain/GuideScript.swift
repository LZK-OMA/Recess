import Foundation

/// Each cue occupies part of the original countdown. A resumed guide never
/// queues missed phrases or changes the end of the break.
enum GuideScript {
    private static let cues = [
        "把双手放在舒服的位置，暂时移开视线。",
        "松一松手指，让手掌自然地摊开。",
        "感受双脚和地面的接触，找一个舒服的坐姿。",
        "轻轻放松肩膀，不需要用力。",
        "留意一次自然的呼吸，按照自己的节奏就好。",
        "让下巴放松，肩膀自然垂下。",
        "安静听一听身边的声音。",
        "再留意一下双手，保持舒服就好。",
        "慢慢把注意力带回眼前。",
        "轻轻动一动手指，按自己的节奏结束休息。"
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
