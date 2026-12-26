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
        case .tired: "brain.head.profile"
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
    var planReason: String {
        if matchesHistory, let scene = conditions.scene {
            return "你在\(scene.title)\(plan.title)后，曾选过「恢复了些」。"
        }
        if draft.hasNote && !isPreview { return "本地方案，保留原话" }
        if plan == .quiet {
            if conditions.quietRequested { return "这次就留在原位，安静坐一会儿。" }
            if conditions.need == .tired { return "暂时放下手头的事，让脑子歇一会儿。" }
            if !conditions.feelings.isEmpty { return "给自己留一点不用处理任务的时间。" }
        }
        if plan == .view && conditions.feelings.contains(.eyes) { return "先把视线从屏幕上移开，看看远处。" }
        return plan.reason
    }
}

extension RestPlan {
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

extension Energy {
    var title: String {
        switch self {
        case .better: "恢复了些"
        case .same: "差不多"
        case .worse: "更累"
        }
    }
}
