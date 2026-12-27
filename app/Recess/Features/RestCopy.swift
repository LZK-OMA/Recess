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
        case .tired: "脑子累"
        case .stiff: "坐久了"
        case .mood: "想换换心情"
        case .quiet: "只想安静"
        }
    }
}

extension RestFeeling {
    var title: String {
        switch self {
        case .eyes: "眼睛酸"
        case .sleepy: "有点困"
        case .upset: "心情烦"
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
        if plan == .walk { return "走一圈，回来歇歇" }
        if routine.hasStretch { return routine.hasView ? "松肩，也歇歇眼睛" : "坐久了，松一松" }
        return "看看远处，再歇一会儿"
    }

    var displayStartTitle: String {
        routine.isCombination ? "开始休息" : plan.startTitle
    }

    var displayPlanReason: String {
        if matchesHistory, let scene = conditions.scene {
            if routine.isCombination {
                let steps = routine.steps.map(\.plan.shortName).joined(separator: "、")
                return "你在\(scene.title)试过这套「\(steps)」，给整轮选了「恢复了些」。"
            }
            return "你在\(scene.title)\(plan.title)后，曾选过「恢复了些」。"
        }
        if routine.isCombination {
            if plan == .walk {
                return "你想走走，也方便离座。在附近走一圈，回来坐着歇一会儿。"
            }
            let staying = conditions.watchingComputer && !conditions.canLeave
            if routine.hasStretch && routine.hasView {
                if staying { return "电脑需要照看，就在座位上活动一下肩膀，也让眼睛离开屏幕。" }
                return "先在座位上活动一下肩膀，再把视线从屏幕上移开。"
            }
            if routine.hasStretch {
                return staying
                    ? "电脑需要照看，就在座位上活动一下肩膀，再歇一会儿。"
                    : "坐久了，先活动一下肩膀和手腕，再舒服地歇一会儿。"
            }
            return staying
                ? "电脑需要照看，留在座位上看看远处，再安静歇一会儿。"
                : "先让视线离开屏幕，看看远处，再安静歇一会儿。"
        }
        if conditions.unverifiedDescription { return "本地方案，保留原话" }
        if plan == .quiet {
            if conditions.quietRequested { return "这次就留在原位，安静坐一会儿。" }
            if conditions.need == .tired { return "暂时放下手头的事，让脑子歇一会儿。" }
            if conditions.feelings.contains(.upset) { return "给自己一点安静的时间，留意自然的呼吸。" }
            if conditions.feelings.contains(.stuck) { return "先把眼前的问题放一放，可以给回来时的自己留句话。" }
            if !conditions.feelings.isEmpty { return "给自己留一点不用处理任务的时间。" }
        }
        if plan == .view && conditions.feelings.contains(.eyes) { return "先把视线从屏幕上移开，看看远处。" }
        if plan == .view && conditions.feelings.contains(.sleepy) { return "看看窗外，换个视线落点。" }
        if plan == .view && conditions.need == .mood { return "找个平时没留意过的地方看看。" }
        return plan.reason
    }
}

extension RestPlan {
    var shortName: String {
        switch self {
        case .ease: "舒展"
        case .view: "看远"
        case .walk: "走动"
        case .quiet: "静休"
        default: title
        }
    }

    var startTitle: String {
        switch self {
        case .quiet: "开始休息"
        case .view: "开始看远"
        case .ease: "开始舒展"
        case .walk: "开始走走"
        case .guide: "开始休息，稍后播放"
        case .timer: "只计时"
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
        case .quiet: "原位静休"
        case .view: "看向远处"
        case .ease: "原地舒展"
        case .walk: "附近走走"
        case .guide: "听引导放松"
        case .timer: "只计时"
        }
    }

    var reason: String {
        switch self {
        case .quiet: "不用离开座位，也不需要声音。"
        case .view: "不用起身，就能把视线从书本和屏幕上移开。"
        case .ease: "坐久了有点僵，可以留在原地轻轻活动。"
        case .walk: "你愿意走走，也方便离座。选一段熟悉的路吧。"
        case .guide: "戴好耳机后点播放。使用蓝牙时请先核对设备。切到后台会暂停引导，计时继续。"
        case .timer: "这段时间由你安排。"
        }
    }

    var guidance: String {
        switch self {
        case .quiet: "手机可以扣下了，舒服地坐一会儿。"
        case .view: "找一处看得见的远景，慢慢看一会儿。"
        case .ease: "在舒服的范围内轻轻活动肩膀和手，感到不适就停下来。"
        case .walk: "在熟悉的近处走一圈，记得留出回座的时间。"
        case .guide: "跟着提示放松手和肩膀，保持自然呼吸。"
        case .timer: "这段时间由你安排。"
        }
    }
}

extension RestSession {
    func instruction(for phase: RestPhase) -> String? {
        if phase.plan == .timer { return nil }
        if extended { return "找个舒服的姿势，再歇一会儿。" }
        if phase.count > 1 {
            switch phase.plan {
            case .ease: return "轻轻活动肩膀和手腕，\n按舒服的幅度来。"
            case .view: return "把视线从屏幕上移开，\n找一处远景看看。"
            case .walk:
                let afterWalk = routine.steps.dropFirst(phase.index + 1).reduce(0) { $0 + $1.seconds }
                return "在附近走一圈，\n整轮还剩 \(afterWalk / 60) 分钟时回座。"
            case .quiet: return "找个舒服的姿势，\n接下来什么都不用做。"
            default: break
            }
        }
        if phase.plan == .view {
            if feelings.contains(.sleepy) { return "看看窗外，换个视线落点。" }
            if feelings.contains(.mood) { return "找个平时没留意过的地方看看。" }
        }
        if phase.plan == .quiet {
            if feelings.contains(.quiet) { return "什么都不用做，舒服地坐一会儿。" }
            if feelings.contains(.upset) { return "按自己的节奏呼吸，\n不急着处理刚才的事。" }
            if feelings.contains(.tired) { return "先不用想答案，\n把手机扣下歇一会儿。" }
            if feelings.contains(.stuck) { return "先把书合上，回来再继续。" }
        }
        return phase.plan.guidance
    }
}

extension Energy {
    var title: String {
        switch self {
        case .better: "恢复了些"
        case .same: "差不多"
        case .worse: "更累"
        }
    }
}
