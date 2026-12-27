import Foundation

/// A malformed explicit limit must not fall through to the previous duration.
enum BreakDuration: Equatable {
    case unspecified, invalid, minutes(Int)

    var value: Int? {
        if case .minutes(let value) = self { return value }
        return nil
    }

    var needsReselection: Bool {
        switch self {
        case .unspecified: false
        case .invalid: true
        case .minutes(let value): !RestDraft.localMinutes.contains(value)
        }
    }
}

/// 本机演示用的中文规则。只引用原文，不联网，也不为问题生成答案。
struct PreviewAssistant: RestAssistant {
    /// Only an unambiguous break clause may change a fresh five-minute draft.
    static func requestedDuration(in text: String) -> BreakDuration {
        guard text.utf8.count <= AssistanceRequest.maxBytes, text.contains("分钟") else { return .unspecified }
        return ParsedNote(text).signals.duration
    }

    func analyze(_ request: AssistanceRequest) async throws -> AssistanceReply {
        try Task.checkCancellation()
        return interpret(request)
    }

    func interpret(_ request: AssistanceRequest) -> AssistanceReply {
        let original = ParsedNote(request.draft.note)
        let correction = request.correction.map(ParsedNote.init)
        var changes = correction?.signals ?? original.signals
        if correction == nil && request.draft.supersededStretchPermission {
            changes.routine.permitsStretch = false
        }

        // 排序需要完整条件，但改口的回复只携带这次明确提及的字段。
        var selection = request.draft
        selection.note = ""
        selection.applyVerified(changes.routine)
        selection.minutes = correction?.signals.minutes ?? selection.minutes ?? original.signals.minutes
        selection.need = correction?.signals.need ?? selection.need ?? original.signals.need
        if correction != nil, changes.need != .quiet, changes.movement == .walk || changes.guide == true {
            selection.releaseTextQuietRestriction()
        }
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
            minutes: changes.minutes,
            excludesStretch: selection.excludesStretch,
            routineSignals: changes.routine
        )
    }
}

private struct ParsedNote {
    let signals: BreakSignals
    let card: ReturnCard?

    static let separators = CharacterSet(charactersIn: "，,。；;！!\n")
    static let leads = ["休息结束后", "休息完", "回来之后", "回来后", "回来", "接下来", "下一步"]

    static func clauses(in text: String) -> [String] {
        text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func isQuestion(_ text: String) -> Bool {
        text.mentions("？", "?", "吗", "能不能", "可不可以")
    }

    static func excerpt(_ value: String, in source: String) -> String? {
        let trimmed = value.trimmingCharacters(in: separators.union(.whitespacesAndNewlines))
        return !trimmed.isEmpty && source.contains(value) ? trimmed : nil
    }

    init(_ text: String) {
        var conditions: [String] = []
        var progress: String?
        var nextAction: String?
        var uncertain = false

        for clause in Self.clauses(in: text) {
            if Self.isDeferral(clause) || clause.matches(#"^我?(想先|先|想)?(休息|歇)(一下|一会儿?|片刻)吧?$"#) {
                continue
            } else if Self.isQuestion(clause) {
                uncertain = true
            } else if let lead = Self.leads.first(where: { clause.hasPrefix($0) }) {
                let action = String(clause.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                if action.isEmpty || nextAction != nil { uncertain = true }
                nextAction = action
            } else if clause.contains("回来") {
                uncertain = true
            } else if Self.isPlannedTask(clause) {
                // Keep the full future marker. Quantities or symptoms in the
                // object of a planned check are not present observations.
                if nextAction != nil { uncertain = true }
                nextAction = clause
            } else if Self.isProgress(clause) {
                if progress != nil { uncertain = true }
                progress = clause
            } else {
                conditions.append(clause)
                if !BreakSignals(clause).isRecognized { uncertain = true }
            }
        }
        // 任务句里的时长或动词不能改变休息安排。
        var parsed = BreakSignals(conditions.joined(separator: "，"))
        if uncertain && parsed.guide == true { parsed.guide = nil }
        signals = parsed
        card = uncertain ? nil : ReturnCard(progress: progress, nextAction: nextAction)
    }

    private static func isDeferral(_ text: String) -> Bool {
        text.matches(#"^(回来之后|回来后?|休息完|等会儿?|待会儿?)?再(说|决定|考虑)吧?$"#)
    }

    private static let studyAction = #"(想|要)?(先|再|去|继续|接着)?(查|检查|检索|核对|复核|研究|搜索|搜|了解|记录|分析|复习|整理|阅读|重试|写完|写好|做完|看完|读完|改完|完成)"#
    // “计划” can be the subject of a finished task (“计划完成了”).
    // Treat it as an intention only when a study action and object follow.
    private static let futureLead = #"^我?(稍后|待会儿?|等会儿?|打算|准备(?!好|工作|阶段)|计划(今天|明天|稍后)?(?="#
        + studyAction + #"(?!了).))"#

    static func hasFutureLead(_ text: String) -> Bool {
        text.matches(futureLead)
    }

    private static func isPlannedTask(_ text: String) -> Bool {
        guard hasFutureLead(text) else { return false }
        // A future lead alone can also introduce a rest preference.
        return isProgress(text) || text.matches(futureLead + studyAction + ".+")
    }

    /// A single unanswered question can legitimately produce no task. Mixed
    /// or unclassified content still needs a verifiable card or a raw fallback.
    static func isQuestionOnly(_ note: String) -> Bool {
        let parts = clauses(in: note)
        guard parts.count == 1, let question = parts.first,
              question.matches(#"^[^?？]+[?？]$"#),
              !question.mentions("回来", "稍后", "打算", "准备", "下一步", "还没", "尚未"),
              !isProgress(question) else { return false }
        return question.mentions("几", "多少", "怎么", "什么", "哪", "为何", "为什么", "吗", "能不能", "是否")
    }

    private static func isProgress(_ text: String) -> Bool {
        text.mentions("未完成", "没写", "没读", "没检查", "没看", "写好", "写到",
                      "看到第", "读到", "做到", "做完", "写完", "看完", "读完", "改完", "完成了",
                      "返回了", "查过", "检查过", "核对过", "整理完")
            || text.matches(#"(还没有?|尚未|未)(看|写|改|读|检查|做|完成|运行|跑通|核对|提交|查)"#)
            || text.matches(#"(有|共|剩|返回)\s*[0-9一二三四五六七八九十]+\s*(条|行|页|题|个|章)"#)
    }
}

extension PreviewAssistant {
    /// Known clauses constrain the role of each excerpt. For unfamiliar wording
    /// a model may classify whole clauses, never substrings that lose "还没", a
    /// page number or the end of a sentence. Ambiguous cases keep the original.
    static func verifiedCard(_ raw: ReturnCard, in note: String, known: ReturnCard?) throws -> ReturnCard {
        if raw.isEmpty {
            guard !ParsedNote.clauses(in: note).isEmpty,
                  known?.isEmpty == true || (known == nil && ParsedNote.isQuestionOnly(note)) else {
                throw SuggestionRejection.emptyCard
            }
            return raw
        }
        // First require the entire submitted excerpt (even its punctuation)
        // to occur in the source. Only the delimiters used by the parser can
        // be removed. Never remove a question mark or normalize internal text.
        func excerpt(_ value: String?, mismatch: SuggestionRejection) throws -> String? {
            guard let value else { return nil }
            guard let trimmed = ParsedNote.excerpt(value, in: note) else { throw mismatch }
            return trimmed
        }
        let card = try ReturnCard(progress: excerpt(raw.progress, mismatch: .progressMismatch(.outsideSource)),
                                  nextAction: excerpt(raw.nextAction, mismatch: .actionMismatch(.outsideSource)))
        guard card.progress != card.nextAction else { throw SuggestionRejection.actionMismatch(.wrongRole) }
        if card == known { return card }
        let clauses = ParsedNote.clauses(in: note)
        if let fact = card.progress, !clauses.contains(fact) {
            if fact == known?.nextAction { throw SuggestionRejection.progressMismatch(.wrongRole) }
            let spansClauses = ParsedNote.clauses(in: fact).count > 1
            throw SuggestionRejection.progressMismatch(spansClauses ? .multipleClauses : .partialClause)
        }
        // Diagnose only after a comparison fails. A valid action can omit
        // "回来", but planned counts still require the whole future clause.
        func actionMismatch(for clause: String? = nil) -> SuggestionRejection {
            guard let supplied = card.nextAction else {
                if let clause, card.progress == clause { return .actionMismatch(.wrongRole) }
                return .actionMismatch(.missing)
            }
            if ParsedNote.clauses(in: supplied).count > 1 { return .actionMismatch(.multipleClauses) }
            if !clauses.contains(supplied), !ParsedNote.isQuestion(supplied) {
                return .actionMismatch(.partialClause)
            }
            return .actionMismatch(.wrongRole)
        }
        var progress = card.progress
        var next = card.nextAction
        for clause in clauses {
            if let recognized = ParsedNote(clause).card {
                if let fact = recognized.progress {
                    guard let supplied = card.progress else { throw SuggestionRejection.progressMismatch(.missing) }
                    guard progress == fact else {
                        let otherFact = ParsedNote(supplied).card?.progress != nil
                        throw SuggestionRejection.progressMismatch(otherFact ? .conflictingFacts : .wrongRole)
                    }
                    progress = nil
                }
                if let action = recognized.nextAction {
                    guard next == action || next == clause else { throw actionMismatch(for: clause) }
                    next = nil
                }
                continue
            }
            if ParsedNote.isQuestion(clause) { continue }
            if ParsedNote.hasFutureLead(clause) {
                guard next == clause else { throw actionMismatch(for: clause) }
                next = nil
            } else if clause == progress {
                guard !clause.mentions("回来", "打算", "准备", "接下来", "下一步")
                else { throw SuggestionRejection.progressMismatch(.wrongRole) }
                progress = nil
            } else if clause.matches(#"^我?(已经?|刚刚?|上次)?看到了?(教材|课本)?\s*第\s*[0-9零一二三四五六七八九十百千]+\s*页$"#) {
                // A stated reading position may fall outside the local parser's
                // "看到第" pattern. Never accept just the later reading task.
                throw SuggestionRejection.progressMismatch(card.progress == nil ? .missing : .wrongRole)
            } else if clause == next {
                guard !clause.mentions("还没", "尚未") else { throw SuggestionRejection.actionMismatch(.wrongRole) }
                next = nil
            }
        }
        guard progress == nil else { throw SuggestionRejection.progressMismatch(.wrongRole) }
        guard next == nil else { throw actionMismatch() }
        return card
    }

    static func verifiedReason(_ raw: String?, for request: AssistanceRequest, card: ReturnCard) -> String? {
        let source = request.correction ?? request.draft.note
        guard let raw, raw.unicodeScalars.count <= 80, let quote = ParsedNote.excerpt(raw, in: source),
              quote != card.progress, !ParsedNote.isQuestion(quote),
              card.nextAction.map({ !quote.contains($0) }) ?? true,
              ParsedNote.clauses(in: source).contains(quote)
        else { return nil }
        return quote
    }
}

/// A narrow set of *local* observations. These come only from non-task
/// clauses. Nil means no change, not a negative answer.
struct RoutineSignals: Equatable {
    var eyes: Bool?
    var stiff: Bool?
    var rejectsView = false
    var rejectsMovement = false
    var wantsStillness = false
    var permitsStretch = false
    var watchingComputer: Bool?

    static func isPersonal(_ clause: String) -> Bool {
        !clause.mentions("如果", "假如", "不确定", "不一定", "没说", "别人", "同学说", "室友说",
                         "朋友说", "老师说", "听说", "之前想", "之前可以", "以前想")
    }

    init(_ text: String = "") {
        guard !text.isEmpty else { return }
        for clause in ParsedNote.clauses(in: text) {
            if clause.matches(#"(不想|不打算|不|不能|不要|不方便|没法|无法|别)(再)?(去)?(看(向)?远|往远处看|眺望|远眺)"#)
                || clause.mentions("看不了远", "看不见远", "看不到远", "没有远景") {
                rejectsView = true
            }
            guard Self.isPersonal(clause) else { continue }
            if clause.matches(#"^(但|但是|不过|可|可是|因为)?(我的)?电脑(没人看|没人照看|无人看管|无人照看|(需要|要|得)(照看|有人看))着?$"#) {
                watchingComputer = true
            } else if clause.contains("电脑") {
                watchingComputer = false
            }
            if clause.matches(#"(眼睛?|双眼)(并)?(一点也|一点都|完全|现在|已经|也|都)?(不|没|没有)(太|那么|有点)?(发?酸|累|疲劳|干涩)|不(需要|想)(歇歇|休息)(眼睛|眼)"#)
                || clause.matches(#"(不是|没有|不觉得|没觉得)(眼睛?|双眼)(发?酸|累|疲劳|干涩)"#) {
                eyes = false
            } else if clause.matches(#"(眼睛?|双眼)(也|都|现在|好|很|有点|有些|有一点|有点儿|发|又)*(酸|累|疲劳|干涩)|歇歇眼睛|眼睛休息|休息一下眼睛"#) {
                eyes = true
            }
            if clause.matches(#"(没|没有|不是|并非)坐(很|太|多)?久|(不|没|没有|不是|并非)(觉得)?(肩膀|肩颈)?(再|太|那么|有点|有些)?(发?僵|肩酸)"#) {
                stiff = false
            } else if clause.matches(#"坐(得|的|了)?(好|很|太)?久|久坐|有点僵|有些僵|僵硬|发僵|肩酸|肩膀(也|都)?(很|有点)?僵"#) {
                stiff = true
            }
            if clause.matches(#"(想|愿意|可以|试试|不妨|想要|试一下|在座位上)(在座位上|原地)?(动一动|活动|舒展|伸展|松松肩)"#)
                && !clause.mentions("不", "没", "别", "无法") {
                permitsStretch = true
                stiff = true
            }
            if clause.mentions("只想安静", "只想静", "只想在座位上安静", "安静坐", "静休", "静一静")
                && !clause.mentions("不想安静", "不想静", "不要静休") {
                wantsStillness = true
            }
        }
    }
}

extension RestDraft {
    mutating func applyVerified(_ signals: RoutineSignals) {
        if let watching = signals.watchingComputer { watchingComputer = watching }
        if let eyes = signals.eyes { verifiedEyes = eyes }
        if let stiff = signals.stiff { verifiedStiffness = stiff }
        if signals.rejectsView { excludesView = true }
        if signals.rejectsMovement { excludesStretch = true }
        else if signals.permitsStretch && !declinedExercise { excludesStretch = false }
        if signals.wantsStillness { quietOnly = true }
    }
}

private struct BreakSignals {
    var movement: MovementIntent?
    var guide: Bool?
    var need: RestNeed?
    var duration = BreakDuration.unspecified
    var minutes: Int? { duration.value }
    var isRecognized = false
    var declinesActivity = false
    var routine: RoutineSignals

    init(_ text: String) {
        routine = RoutineSignals(text)
        let uncertain = text.matches(#"(没(有)?|不是|未)(说|表示|确认)|不确定|不一定|未必|如果|假如"#)
        let personal = ParsedNote.clauses(in: text).filter(RoutineSignals.isPersonal).joined(separator: "，")
        let permission = personal.mentions("能出去", "可以出去", "能离座", "可以离座", "可以走动", "可以散步")
        // “可以走动” and “可以散步” express permission alone. Only count
        // a separate indication of intent, e.g. “可以走动，想去散步”.
        let walking = personal.matches(#"走走|走两步|(?<!可以)(走动|散步)|走一圈|想走|转转"#)
        // Refusing activity also rules out stretching. Being unable to
        // leave the seat alone does not imply that preference.
        let refusal = #"(不|别|没法|没有|没打算|不打算|无法|禁止)(再|是|太)?很?(能|可以|方便|太想|想|愿意?|要)?再?"#
        let activity = #"(原地)?(活动|运动|舒展|伸展|拉伸|动(?=了|啊|吧|弹|一下|一动|身体|肩|手|腿|，|$))"#
        declinesActivity = text.matches(refusal + activity) || text.mentions("不想动", "不想走动")
        routine.rejectsMovement = declinesActivity
        if declinesActivity || routine.watchingComputer == true || text.matches(refusal + "(去)?(走|离座|离开|出去|散步|动|转转)")
            || text.mentions("原地", "没人看", "无人看", "无人照看", "没人照看", "在座位上", "看着电脑") {
            movement = .stay
        } else if !uncertain && permission && walking {
            movement = .walk
        }

        if text.matches(#"(不|别|没|没有|没打算|不打算|无法|禁止)(再|是|太)?很?(能|可以|方便|太想|想|愿意|要)?再?(听|出声|播|放|开声|开音)"#)
            || text.mentions("静音", "不要声音", "声音关", "只想安静", "静休", "静一静")
            || (text.contains("室友") && text.contains("睡")) {
            guide = false
        } else if !uncertain && !text.mentions("算了", "不方便", "安静") && Self.requestsGuide(text) {
            guide = true
        }

        if declinesActivity || text.mentions("安静", "静休", "静一静") {
            need = .quiet
        } else if routine.stiff == true || (routine.stiff == nil && personal.mentions("舒展", "伸展")) {
            need = .stiff
        } else if text.contains("累") && !text.mentions("不累", "没累", "不太累") {
            need = .tired
        } else if text.mentions("换换心情", "换个心情", "散心") {
            need = .mood
        }

        duration = Self.duration(in: text)
        isRecognized = movement != nil || guide != nil || need != nil || minutes != nil
            || permission || walking || routine.eyes != nil || routine.stiff != nil || routine.rejectsView
            || text.mentions("耳机", "想休息", "想歇", "盯着屏幕", "坐了两个小时")
    }

    // Require a present, personal request in one clause. Mere equipment,
    // reported speech and a future study activity cannot authorize sound.
    private static func requestsGuide(_ text: String) -> Bool {
        let clauses = ParsedNote.clauses(in: text)
        // An unfamiliar equipment clause could describe a missing or broken headset.
        guard clauses.filter({ $0.contains("耳机") }).allSatisfy({
            $0.matches(#"^我?(现在)?(已(经)?)?(戴着|戴好|戴上|有|带着|带|连上|连接好)了?(蓝牙|有线)?耳机(了)?$"#)
        }) else { return false }
        return clauses.contains {
            $0.matches(#"^我?(现在)?也?(想听|要听|请播放|帮我放|愿意听)(一段|一下)?(放松引导|引导|冥想|放松音频)[吧啊]?$"#)
        }
    }

    private static func duration(in text: String) -> BreakDuration {
        let parts = text.components(separatedBy: "分钟")
        guard parts.count == 2 else { return .unspecified }
        let before = parts[0].trimmingCharacters(in: .whitespaces)
        let pattern = #"(?:[-−负]\s*)?(?:半|[0-9零一二两三四五六七八九十]+(?:[.点][0-9零一二三四五六七八九]+)?)$"#
        guard let number = before.range(of: pattern, options: .regularExpression) else {
            return .unspecified
        }
        let prefix = String(before[..<number.lowerBound]).trimmingCharacters(in: .whitespaces)
        let clause = prefix.components(separatedBy: "，").last ?? ""
        let lead = #"^我?(现在|这次|时间|时长)?(就|想要?|要|先|只|还|再|请|帮我)?(能|可以|先|再)?"#
        let action = #"(歇|休息|放松|剩下?|有|改成|改为|调整到|调整为|定为|设为|给我|留|还有|想要|要|只有|还剩下?)$"#
        guard clause.isEmpty || clause.matches(lead + action),
              !parts[1].matches(#"^\s*(课|视频|音频|的课|的引导|后再|前)"#) else { return .unspecified }
        if parts[1].matches(#"^\s*(半|(又|加)?\s*[0-9零一二两三四五六七八九十]+\s*秒)"#) { return .invalid }
        let token = String(before[number])
        let numerals = ["零": 0, "一": 1, "两": 2, "二": 2, "三": 3, "四": 4, "五": 5,
                        "六": 6, "七": 7, "八": 8, "九": 9, "十": 10]
        if token.hasPrefix("-") { return .invalid }
        if let value = Int(token) ?? numerals[token] { return .minutes(value) }
        let digits = token.components(separatedBy: "十")
        guard digits.count == 2, let tens = digits[0].isEmpty ? 1 : numerals[digits[0]],
              let units = digits[1].isEmpty ? 0 : numerals[digits[1]] else { return .invalid }
        return .minutes(tens * 10 + units)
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
