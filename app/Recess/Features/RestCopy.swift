extension RestScene {
    var title: String {
        switch self {
        case .library: "图书馆"
        case .study: "自习室"
        case .classroom: "课间"
        case .dorm: "宿舍"
        }
    }
}

extension RestNeed {
    var title: String {
        switch self {
        case .tired: "有点累"
        case .stiff: "坐久了"
        case .mood: "想换个状态"
        case .quiet: "只想安静"
        }
    }
}

extension RestFeeling {
    var title: String {
        switch self {
        case .eyes: "眼睛酸"
        case .sleepy: "有点困"
        case .upset: "有点烦"
        case .stuck: "学不进去了"
        case .tired: RestNeed.tired.title
        case .stiff: RestNeed.stiff.title
        case .mood: RestNeed.mood.title
        case .quiet: RestNeed.quiet.title
        }
    }

    var symbol: String {
        switch self {
        case .tired: "brain"
        case .eyes: "eye"
        case .stiff: "chair"
        case .sleepy: "moon.zzz"
        case .upset: "cloud.drizzle"
        case .stuck: "book.closed"
        case .mood: "wind"
        case .quiet: "leaf"
        }
    }
}

extension RestViewModel {
    var displayPlanTitle: String {
        guard routine.isCombination else { return plan.title }
        if plan == .walk { return "走一会儿，再坐下休息" }
        if routine.hasStretch { return routine.hasView ? "活动肩膀，放松眼睛" : "坐久了，休息一下" }
        return "远眺一会儿，再安静休息"
    }

    var displayStartTitle: String {
        plan == .timer ? "只计时" : "开始休息"
    }

    var displayPlanReason: String {
        if matchesHistory, let scene = conditions.scene {
            if scene == .classroom { return "课间休息时，你试过这个方法，感觉好一些了。" }
            return "之前在\(scene.title)这样休息后，你觉得状态好一些了。"
        }
        if routine.isCombination {
            if plan == .walk {
                return "先在附近走走，再回到座位上休息。"
            }
            let staying = conditions.watchingComputer && !conditions.canLeave
            if routine.hasStretch && routine.hasView {
                if staying { return "电脑没人照看，可以坐着活动肩膀，再看看远处。" }
                return "先坐着活动一下肩膀，再看看远处。"
            }
            if routine.hasStretch {
                return staying
                    ? "电脑没人照看，可以坐着活动肩膀，再休息一会儿。"
                    : "坐久了，先活动一下肩膀和手腕，再休息一会儿。"
            }
            return staying
                ? "电脑没人照看，可以坐着看看远处，再安静休息一会儿。"
                : "先看看远处，再安静休息一会儿。"
        }
        if conditions.unverifiedDescription { return "已保留你的留言" }
        if plan == .quiet {
            if conditions.quietRequested { return "这次就坐在原地，安静休息一会儿。" }
            if conditions.need == .tired { return "先放下手头的事，让大脑休息一下。" }
            if conditions.feelings.contains(.upset) { return "安静坐一会儿，慢慢呼吸。" }
            if conditions.feelings.contains(.stuck) { return "暂时放下这道难题，休息后再继续。" }
            if !conditions.feelings.isEmpty { return "先放下手头的事，休息一会儿。" }
        }
        if plan == .view && conditions.feelings.contains(.eyes) { return "先把视线从屏幕上移开，看看远处。" }
        if plan == .view && conditions.feelings.contains(.sleepy) { return "看看窗外，让眼睛休息一下。" }
        if plan == .view && conditions.need == .mood { return "看看远处的风景，换换心情。" }
        return plan.reason
    }
}

extension RestPlan {
    var shortName: String {
        switch self {
        case .ease: "舒展"
        case .view: "远眺"
        case .walk: "走动"
        case .quiet: "休息"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .quiet: "leaf"
        case .view: "mountain.2"
        case .ease: "figure.flexibility"
        case .walk: "figure.walk"
        case .guide: "headphones"
        case .timer: "stopwatch"
        }
    }

    var title: String {
        switch self {
        case .quiet: "安静休息"
        case .view: "远眺放松"
        case .ease: "简单拉伸"
        case .walk: "起身走走"
        case .guide: "语音引导"
        case .timer: "只计时"
        }
    }

    var reason: String {
        switch self {
        case .quiet: "留在座位上，安静休息一会儿。"
        case .view: "暂时放下书本，看看远处。"
        case .ease: "不用起身，轻轻活动一下肩膀和手腕。"
        case .walk: "可以起身走走，在附近活动一下。"
        case .guide: "开始计时后，戴好耳机，点「播放引导」。使用蓝牙耳机时请先确认设备。切到后台后，引导暂停，计时继续。"
        case .timer: "这段时间由你安排。"
        }
    }

    var guidance: String {
        switch self {
        case .quiet: "放下手机，找个舒服的姿势。"
        case .view: "抬起头，看看远处。"
        case .ease: "轻轻活动肩膀和手腕，不舒服就停下。"
        case .walk: "在附近走走，记得留点时间回来。"
        case .guide: "跟着提示放松手和肩膀，保持自然呼吸。"
        case .timer: "这段时间由你安排。"
        }
    }
}

extension RestSession {
    func instruction(for phase: RestPhase) -> String? {
        if phase.plan == .timer { return nil }
        if extended { return "找个舒服的姿势，再休息一会儿。" }
        if phase.count > 1 {
            switch phase.plan {
            case .ease: return "轻轻活动肩膀和手腕，\n量力而行。"
            case .view: return "把视线从屏幕上移开，\n看看远处。"
            case .walk:
                let afterWalk = routine.steps.dropFirst(phase.index + 1).reduce(0) { $0 + $1.seconds }
                return "在附近走一圈，\n倒计时还剩 \(afterWalk / 60) 分钟时回到座位。"
            case .quiet: return "找个舒服的姿势，\n安静休息。"
            default: break
            }
        }
        if phase.plan == .view {
            if feelings.contains(.sleepy) { return "看看窗外，让眼睛休息一下。" }
            if feelings.contains(.mood) { return "看看远处的风景，换换心情。" }
        }
        if phase.plan == .quiet {
            if feelings.contains(.quiet) { return "找个舒服的姿势，安静坐一会儿。" }
            if feelings.contains(.upset) { return "慢慢呼吸，\n暂时放下手头的事。" }
            if feelings.contains(.tired) { return "放下手机，\n让大脑休息一下。" }
            if feelings.contains(.stuck) { return "先把书合上，回来再继续。" }
        }
        return phase.plan.guidance
    }
}

extension Energy {
    var title: String {
        switch self {
        case .better: "好一些了"
        case .same: "没什么变化"
        case .worse: "更累了"
        }
    }
}
