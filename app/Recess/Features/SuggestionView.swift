import SwiftUI

struct SuggestionView: View {
    let model: RestViewModel
    @State private var correction = ""
    @State private var adjusting = false
    @State private var noteCovered = false
    @FocusState private var editingCorrection: Bool
    #if DEBUG
    @Environment(\.scenePhase) private var phase
    @State private var titleInView = false
    #endif

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header.id("confirm.top")
                        if adjusting && !model.preparing && !model.conditions.unverifiedDescription {
                            adjustments.padding(.horizontal, 16)
                        }
                        if model.preparing {
                            waiting.padding(.horizontal, 22)
                        } else {
                            recommendation.padding(.horizontal, 22)
                        }
                        if let notice = model.previewNotice {
                            Text(notice).font(.subheadline).foregroundStyle(RecessStyle.muted)
                                .padding(.horizontal, 22).padding(.bottom, 8)
                        }
                        if model.draft.hasNote {
                            NoteCard(model: model, text: model.draft.note, preview: true,
                                     onCoverChange: { noteCovered = $0 })
                                .padding(.horizontal, 10)
                        }
                        Spacer(minLength: 12)
                        actions.padding(.horizontal, 10)
                    }
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.lastSentCorrectionID) {
                    // A fast reply can skip the waiting frame. Cancelling the
                    // disclosure, in contrast, must keep the user's text.
                    correction = ""
                    adjusting = false
                    scroll.scrollTo("confirm.top", anchor: .top)
                }
                .onChange(of: model.preparing) { _, preparing in
                    if preparing { adjusting = false }
                    scroll.scrollTo("confirm.top", anchor: .top)
                }
                .onChange(of: model.draft.note) {
                    correction = ""
                    adjusting = false
                }
            }
        }
        .clipped()
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            WindowScene(name: "WindowPlan", aspect: 2.05)
            navigation
        }
    }

    private var navigation: some View {
        AdaptiveRow(spacing: 6) {
            if model.preparing || model.conditions.unverifiedDescription {
                Button(action: model.changeConditions) {
                    Label("返回首页调整", systemImage: "chevron.left")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("confirm.change")
                .padding(.leading, 18)
            } else {
                Button {
                    editingCorrection = false
                    adjusting.toggle()
                } label: {
                    Label(adjusting ? "收起调整" : "调整方案",
                          systemImage: adjusting ? "chevron.up" : "chevron.left")
                        .frame(minHeight: 44)
                }
                .accessibilityValue(adjusting ? "已展开" : "已收起")
                .accessibilityHint("可以调整休息安排或返回首页")
                .accessibilityIdentifier("confirm.adjust")
                .padding(.leading, 18)
            }
            if model.isLocalRecommendation || (model.isPreview && !model.usingDeepSeek) {
                Text(model.isLocalRecommendation ? "本机方案" : "本机规则模拟 · 未调用 AI")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RecessStyle.paper.opacity(0.95), in: .rect(cornerRadius: 10))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 12)
            }
        }
        .font(.headline)
        .foregroundStyle(RecessStyle.ink)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView(model.usingDeepSeek ? "正在生成建议…" : "正在本机模拟生成建议…")
                .accessibilityIdentifier("confirm.waiting")
            if let routine = model.localWhileWaiting {
                Text("本机方案已就绪").font(.headline)
                Text(routine.steps.map { "\($0.plan.title) \($0.seconds / 60) 分钟" }
                    .joined(separator: " → "))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("confirm.localWhileWaiting")
            }
            Button(action: model.keepOriginal) {
                Text(model.usingDeepSeek ? "停止等待，使用本机方案" : "跳过等待，保留留言")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("confirm.skip")
        }
        .padding(.vertical, 14)
    }

    private var actions: some View {
        VStack(spacing: 2) {
            let direct = model.preparing
            ActionButton(title: direct ? "直接开始休息" : model.displayStartTitle) {
                // Honor the rendered button even if a reply has just arrived.
                if direct { model.keepOriginal() }
                model.start()
            }
            .accessibilityIdentifier("confirm.start")
            ActionButton(title: "只计时", symbol: "stopwatch", primary: false) {
                model.start(timerOnly: true)
            }
            .accessibilityIdentifier("confirm.timer")
        }
    }

    @ViewBuilder
    private var recommendationTitle: some View {
        if model.routine.isCombination, let minutes = model.conditions.minutes {
            let title = minutes == 5 ? "给自己五分钟，休息一下" : "给自己 \(minutes) 分钟，休息一下"
            ViewThatFits(in: .horizontal) {
                Text(verbatim: title)
                Text(verbatim: title.replacingOccurrences(of: "，", with: "，\n"))
                    .accessibilityLabel(Text(verbatim: title))
            }
            .font(.recessSerif(31, relativeTo: .title))
        } else {
            Text(model.displayPlanTitle)
                .font(.recessSerif(34, relativeTo: .largeTitle))
        }
    }

    private var recommendation: some View {
        VStack(alignment: .leading, spacing: 0) {
            recommendationTitle
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                #if DEBUG
                #if RECESS_FIXTURE
                // UI tests read the App's clock, independent of XCTest polling.
                .accessibilityIdentifier("fixture.\(model.lastReviewCode ?? "none")" +
                                         (model.lastVisibleMs == nil ? "" : ".visible"))
                .accessibilityValue(Text(verbatim: "\(model.lastTerminalMs ?? -1),\(model.lastVisibleMs ?? -1)"))
                #endif
                .onScrollVisibilityChange(threshold: 0.5) { titleInView = $0 }
                .onDisappear { titleInView = false }
                .onChange(of: titleInView && phase == .active && model.consentSheetClosed && !noteCovered,
                          initial: true) { _, visible in
                    if visible { model.localPlanBecameVisible() }
                }
                #endif

            Text(model.conditions.unverifiedDescription ? RestPlan.quiet.reason : model.displayPlanReason)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if !model.matchesHistory, let quote = model.reasonQuote {
                Text("你提到「\(quote)」")
                    .font(.subheadline).foregroundStyle(RecessStyle.muted)
                    .padding(.top, 6).privacySensitive()
            }
            ForEach(model.differences, id: \.self) { text in
                Label(text, systemImage: "info.circle").font(.subheadline).padding(.top, 6)
            }
            if model.draft.hasNote && !model.isPreview && !model.isPersonalNote && model.previewNotice == nil {
                Text("已保留你的留言")
                    .font(.subheadline).foregroundStyle(RecessStyle.muted)
                    .padding(.top, 6)
            }
            if let minutes = model.conditions.minutes {
                conditions(minutes).padding(.vertical, model.routine.isCombination ? 5 : 16)
            }
            if model.routine.isCombination {
                SchedulePreview(steps: model.routine.steps)
            }
            changePlan
                .padding(.bottom, 6)
        }
    }

    private func conditions(_ minutes: Int) -> some View {
        let leaving = model.plan == .walk
        let audio = model.plan == .guide
        let movement = leaving ? "离座" : "不离座"
        let sound = audio ? "需耳机" : "静音"
        let time = condition("\(minutes) 分钟", icon: "stopwatch")
        let location = condition(movement, icon: leaving ? "figure.walk" : "chair")
        let volume = condition(sound, icon: audio ? "headphones" : "speaker.slash")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                time.frame(maxWidth: .infinity)
                separator
                location.frame(maxWidth: .infinity)
                separator
                volume.frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
                time
                location
                volume
            }
        }
        .frame(minHeight: 40)
        .accessibilityRepresentation {
            Text(verbatim: "\(minutes) 分钟 · \(movement) · \(sound)")
        }
    }

    private func condition(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(RecessStyle.green)
            Text(text).font(.headline)
        }
    }

    private var separator: some View {
        Rectangle().fill(RecessStyle.green.opacity(0.28)).frame(width: 1, height: 22)
    }

    private var changePlan: some View {
        AdaptiveRow(rowSpacing: 2) {
            if model.canSwap {
                Button(action: model.swap) {
                    Label("换个方案", systemImage: "arrow.left.arrow.right")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("confirm.swap")
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.routine.hasView {
                Button(action: model.excludeDistantView) {
                    Text("不方便远眺").frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("confirm.excludeView")
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private var adjustments: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.isPreview {
                correctionControls
                Divider()
            }
            if model.routine.hasStretch || model.plan == .walk {
                adjustment("不想活动", id: "excludeStretch", action: model.excludeStretch)
            }
            if model.canAddFeeling(.stiff) {
                adjustment("也想活动一下", id: "addStretch") { model.addFeeling(.stiff) }
            }
            if model.canAddFeeling(.eyes) {
                adjustment("也想歇歇眼睛", id: "addView") { model.addFeeling(.eyes) }
            }
            if !model.conditions.quietRequested {
                adjustment("只想安静", id: "quiet", action: model.chooseQuiet)
            }
            if model.isPreview {
                adjustment("改为安静休息", id: "local", action: model.keepOriginal)
            }
            adjustment("返回首页调整", id: "change", action: model.changeConditions)
        }
        .font(.body.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(RecessStyle.sage, in: .rect(cornerRadius: 16))
        .padding(.bottom, 12)
    }

    private func adjustment(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            adjusting = false
            editingCorrection = false
        } label: {
            Text(title)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("confirm.\(id)")
    }

    private var trimmedCorrection: String {
        correction.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var correctionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("说说你想怎么调整")
                .font(.headline)
            TextField("例如，只剩 7 分钟，不能离座", text: $correction)
                .textFieldStyle(.roundedBorder)
                .focused($editingCorrection)
                .privacySensitive()
                .submitLabel(.done)
                .onSubmit(submitCorrection)
                .accessibilityIdentifier("confirm.correction")
            let tooLong = trimmedCorrection.utf8.count > AssistanceRequest.maxBytes
            if tooLong {
                Text(AssistanceRequest.correctionTooLong)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("confirm.correctionTooLong")
            }
            ActionButton(title: model.usingDeepSeek ? "确认发送内容" : "更新建议", action: submitCorrection)
                .disabled(trimmedCorrection.isEmpty || tooLong)
                .accessibilityIdentifier("confirm.update")
        }
    }

    private func submitCorrection() {
        editingCorrection = false
        guard trimmedCorrection.utf8.count <= AssistanceRequest.maxBytes else { return }
        guard model.correct(correction) else { return }
        if model.consent == nil {
            correction = ""
            adjusting = false
        }
    }
}

private struct SchedulePreview: View {
    let steps: [RestStep]

    private func instruction(_ plan: RestPlan) -> String {
        switch plan {
        case .ease: "轻轻活动肩膀和手腕"
        case .view: "看看窗外或远处"
        case .walk: "在附近走一圈，再回到座位上"
        case .quiet: "舒服地坐一会儿"
        default: plan.title
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(steps.indices, id: \.self) { index in
                row(index)
            }
        }
        .padding(.leading, 12)
    }

    private func row(_ index: Int) -> some View {
        let step = steps[index]
        let time = "\(step.seconds / 60) 分钟"
        let text = instruction(step.plan)
        return HStack(spacing: 18) {
            Image(systemName: step.plan == .ease ? "figure.arms.open" : step.plan.symbol)
                .font(.system(size: 26))
                .frame(width: 34)
                .foregroundStyle(RecessStyle.green)
            AdaptiveRow(spacing: 16, rowSpacing: 3) {
                Text(time).font(.headline)
                    .frame(minWidth: 70, alignment: .leading)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background {
            // Connect row centers, leaving the glyphs on clean paper even
            // when accessibility text wraps to more than one line.
            GeometryReader { proxy in
                let middle = proxy.size.height / 2
                Path { line in
                    if index > 0 {
                        line.move(to: CGPoint(x: 17, y: 0))
                        line.addLine(to: CGPoint(x: 17, y: max(0, middle - 16)))
                    }
                    if index + 1 < steps.count {
                        line.move(to: CGPoint(x: 17, y: middle + 16))
                        line.addLine(to: CGPoint(x: 17, y: proxy.size.height))
                    }
                }
                .stroke(RecessStyle.green.opacity(0.3), lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(time)，\(text)"))
        .accessibilityIdentifier("confirm.step.\(index)")
    }
}
