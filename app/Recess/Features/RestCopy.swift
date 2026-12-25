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
        case .stiff: "坐得有点僵"
        case .mood: "想换换心情"
        case .quiet: "只想安静"
        }
    }
}

extension RestPlan {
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
