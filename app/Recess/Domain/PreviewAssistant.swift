import Foundation

/// 本机演示用的中文规则。只引用原文，不联网，也不为问题生成答案。
struct PreviewAssistant: RestAssistant {
    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        try Task.checkCancellation()
        return interpret(request)
    }

    func interpret(_ request: AssistanceRequest) -> AssistanceReply {
        let original = ParsedNote(request.draft.note)
        let correction = request.correction.map(ParsedNote.init)
        let changes = correction?.signals ?? original.signals

        // 排序需要完整条件，但改口的回复只携带这次明确提及的字段。
        var selection = request.draft
        selection.note = ""
        selection.minutes = correction?.signals.minutes ?? selection.minutes ?? original.signals.minutes
        selection.need = correction?.signals.need ?? selection.need ?? original.signals.need
        if let movement = changes.movement ?? original.signals.movement,
           movement == .stay || !selection.movementChosen || correction?.signals.movement != nil {
            selection.canLeave = movement == .walk
            selection.wantsWalk = movement == .walk
        }
        if let guide = changes.guide ?? original.signals.guide,
           !guide || !selection.soundChosen || correction?.signals.guide != nil {
            selection.wantsGuide = guide
        }

        return AssistanceReply(
            plans: selection.offers,
            card: original.card,
            need: changes.need,
            movement: changes.movement,
            wantsGuide: changes.guide,
            minutes: changes.minutes
        )
    }
}

private struct ParsedNote {
    let signals: BreakSignals
    let card: ReturnCard?

    static func clauses(in text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "，,。；;！!\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    init(_ text: String) {
        let leads = ["休息结束后", "休息完", "回来之后", "回来后", "回来", "接下来", "下一步"]
        var conditions: [String] = []
        var progress: String?
        var nextAction: String?
        var uncertain = false

        for clause in Self.clauses(in: text) {
            if let lead = leads.first(where: { clause.hasPrefix($0) }) {
                let action = String(clause.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                if action.isEmpty || nextAction != nil { uncertain = true }
                nextAction = action
            } else if clause.mentions("？", "?", "吗", "能不能", "可不可以", "回来") {
                uncertain = true
            } else if Self.isProgress(clause) {
                if progress != nil { uncertain = true }
                progress = clause
            } else {
                conditions.append(clause)
                if !BreakSignals(clause).isRecognized { uncertain = true }
            }
        }
        // 任务句里的时长或动词不能改变休息安排。
        signals = BreakSignals(conditions.joined(separator: "，"))
        card = uncertain ? nil : ReturnCard(progress: progress, nextAction: nextAction)
    }

    private static func isProgress(_ text: String) -> Bool {
        text.mentions("未完成", "没写", "没读", "没检查", "没看", "写好", "写到",
                      "看到第", "读到", "做到", "做完", "写完", "看完", "读完", "改完", "完成了",
                      "返回了", "查过", "检查过", "核对过", "整理完")
            || text.matches(#"(还没有?|尚未|未)(看|写|改|读|检查|做|完成|运行|核对|提交|查)"#)
            || text.matches(#"(有|共|剩|返回)\s*[0-9一二三四五六七八九十]+\s*(条|行|页|题|个|章)"#)
    }
}

extension PreviewAssistant {
    /// Known clauses constrain the role of each excerpt. For unfamiliar wording
    /// a model may classify whole clauses, never substrings that lose "还没", a
    /// page number or the end of a sentence. Ambiguous cases keep the original.
    static func verifies(_ card: ReturnCard, in note: String, known: ReturnCard?) -> Bool {
        if let known, card == known { return true }
        guard !card.isEmpty, card.progress != card.nextAction else { return false }
        var progress = card.progress
        var next = card.nextAction
        for clause in ParsedNote.clauses(in: note) {
            if let recognized = ParsedNote(clause).card {
                if let fact = recognized.progress {
                    guard progress == fact else { return false }
                    progress = nil
                }
                if let action = recognized.nextAction {
                    guard next == action || next == clause else { return false }
                    next = nil
                }
                continue
            }
            if clause == progress || clause == next {
                guard !clause.mentions("？", "?", "吗", "能不能", "可不可以") else { return false }
                if clause == progress {
                    guard !clause.mentions("回来", "打算", "准备", "接下来", "下一步") else { return false }
                    progress = nil
                } else {
                    next = nil
                }
            }
        }
        return progress == nil && next == nil
    }

    static func verifiedReason(_ quote: String?, for request: AssistanceRequest, card: ReturnCard) -> String? {
        guard let quote, !quote.isEmpty, quote.count <= 80, quote != card.progress,
              !quote.mentions("？", "?", "吗"),
              card.nextAction.map({ !quote.contains($0) }) ?? true,
              ParsedNote.clauses(in: request.correction ?? request.draft.note).contains(quote)
        else { return nil }
        return quote
    }
}

private struct BreakSignals {
    var movement: MovementIntent?
    var guide: Bool?
    var need: RestNeed?
    var minutes: Int?
    var isRecognized = false

    init(_ text: String) {
        let permission = text.mentions("能出去", "可以出去", "能离座", "可以离座", "可以走动", "可以散步")
        let walking = text.mentions("走走", "走两步", "走动", "散步", "走一圈", "想走", "转转")
        if text.matches(#"(不|别|没法|没打算|无法|禁止)(再|是|太)?(能|可以|方便|太想|想|愿意|要)?再?(走|离座|离开|出去|散步|动)"#)
            || text.mentions("原地", "没人看", "无人看", "无人照看", "没人照看", "在座位上", "看着电脑") {
            movement = .stay
        } else if permission && walking {
            movement = .walk
        }

        if text.matches(#"(不|别|没|没打算|无法|禁止)(再|是|太)?(能|可以|方便|太想|想|愿意|要)?再?(听|出声|播|放|开声|开音)"#)
            || text.mentions("静音", "不要声音", "声音关", "只想安静")
            || (text.contains("室友") && text.contains("睡")) {
            guide = false
        } else if text.mentions("想听", "我要听", "请播放", "帮我放", "愿意听")
                    && text.mentions("引导", "冥想", "放松音频") {
            guide = true
        }

        if text.mentions("安静", "静休", "静一静", "不想动") {
            need = .quiet
        } else if text.mentions("僵", "舒展", "肩酸", "伸展") {
            need = .stiff
        } else if text.contains("累") && !text.mentions("不累", "没累", "不太累") {
            need = .tired
        } else if text.mentions("换换心情", "换个心情", "散心") {
            need = .mood
        }

        minutes = Self.duration(in: text)
        isRecognized = movement != nil || guide != nil || need != nil || minutes != nil
            || permission || walking || text.mentions("耳机", "想休息", "想歇")
    }

    private static func duration(in text: String) -> Int? {
        let parts = text.components(separatedBy: "分钟")
        guard parts.count == 2 else { return nil }
        let before = parts[0].trimmingCharacters(in: .whitespaces)
        guard let number = before.range(of: #"[0-9一二两三四五六七八九十]+$"#, options: .regularExpression) else {
            return nil
        }
        let prefix = String(before[..<number.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard !["第", "不是", "不要", "点", "."].contains(where: { prefix.hasSuffix($0) }) else { return nil }
        let token = String(before[number])
        let numerals = ["一": 1, "两": 2, "二": 2, "三": 3, "四": 4, "五": 5,
                        "六": 6, "七": 7, "八": 8, "九": 9, "十": 10]
        return Int(token) ?? numerals[token]
    }
}

private extension String {
    func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: .regularExpression) != nil
    }

    func mentions(_ phrases: String...) -> Bool {
        phrases.contains { contains($0) }
    }
}
