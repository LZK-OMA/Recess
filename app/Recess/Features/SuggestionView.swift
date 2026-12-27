import SwiftUI

struct SuggestionView: View {
    let model: RestViewModel
    @State private var correction = ""
    @State private var adjusting = false
    @State private var noteCovered = false
    @FocusState private var editingCorrection: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    #if DEBUG
    @Environment(\.scenePhase) private var phase
    @State private var titleInView = false
    #endif

    private var stacked: Bool { typeSize >= .xxLarge }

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

    @ViewBuilder
    private var header: some View {
        if stacked {
            navigation
            WindowScene(name: "WindowPlan", aspect: 2.05)
        } else {
            ZStack(alignment: .topLeading) {
                WindowScene(name: "WindowPlan", aspect: 2.05)
                navigation
            }
        }
    }

    private var navigation: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            if model.preparing || model.conditions.unverifiedDescription {
                Button(action: model.changeConditions) {
                    Label("修改需求", systemImage: "chevron.left")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("confirm.change")
                .padding(.leading, 18)
            } else {
                Button {
                    editingCorrection = false
                    adjusting.toggle()
                } label: {
                    Label(adjusting ? "收起调整" : "修改需求",
                          systemImage: adjusting ? "chevron.up" : "chevron.left")
                        .frame(minHeight: 44)
                }
                .accessibilityValue(adjusting ? "已展开" : "已收起")
                .accessibilityHint("可更正休息条件或返回首页")
                .accessibilityIdentifier("confirm.adjust")
                .padding(.leading, 18)
            }
            if model.isPreview && !model.usingDeepSeek {
                Text("本机规则模拟 · 未调用 AI")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RecessStyle.paper.opacity(0.95), in: .rect(cornerRadius: 10))
                    .frame(maxWidth: .infinity, alignment: stacked ? .leading : .trailing)
                    .padding(.horizontal, 12)
            }
        }
        .font(.headline)
        .foregroundStyle(RecessStyle.ink)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView(model.usingDeepSeek ? "正在等待 DeepSeek 整理…" : "正在本机模拟整理…")
                .accessibilityIdentifier("confirm.waiting")
            Button(action: model.keepOriginal) {
                Text("跳过整理，保留原话").frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("confirm.skip")
        }
        .padding(.vertical, 14)
    }

    private var actions: some View {
        VStack(spacing: 2) {
            let direct = model.preparing
            ActionButton(title: direct ? "直接休息（原位静音）" : model.displayStartTitle) {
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

    private var recommendationTitle: String {
        guard model.routine.isCombination, let minutes = model.conditions.minutes else {
            return model.displayPlanTitle
        }
        return minutes == 5 ? "给自己五分钟，松一松" : "歇 \(minutes) 分钟，松一松"
    }

    private var recommendation: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(recommendationTitle)
                .font(.recessSerif(34, relativeTo: .largeTitle))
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
            if model.draft.hasNote && !model.isPreview && !model.isPersonalNote {
                Text("本地方案，保留原话")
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
        let sound = audio ? "耳机有声" : "静音"
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                             : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            condition("\(minutes) 分钟", icon: "stopwatch")
            if !stacked { separator }
            condition(movement, icon: leaving ? "figure.walk" : "chair")
            if !stacked { separator }
            condition(sound, icon: audio ? "headphones" : "speaker.slash")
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
        .frame(maxWidth: .infinity, alignment: stacked ? .leading : .center)
    }

    private var separator: some View {
        Rectangle().fill(RecessStyle.green.opacity(0.28)).frame(width: 1, height: 22)
    }

    private var changePlan: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                             : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if model.canSwap {
                Button(action: model.swap) {
                    Label("换一个", systemImage: "arrow.left.arrow.right")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("confirm.swap")
            }
            if model.routine.hasView {
                if !stacked { Spacer(minLength: 0) }
                Button(action: model.excludeDistantView) {
                    Text("这里看不到远处").frame(minHeight: 44).contentShape(Rectangle())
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
                adjustment("改用本地静休", id: "local", action: model.keepOriginal)
            }
            adjustment("回首页调整条件", id: "change", action: model.changeConditions)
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

    private var correctionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.usingDeepSeek ? "DeepSeek 整理 · 补充或更正休息条件" : "补充或更正休息条件")
                .font(.headline)
            TextField("例如，只剩 7 分钟，不能离座", text: $correction)
                .textFieldStyle(.roundedBorder)
                .focused($editingCorrection)
                .privacySensitive()
                .submitLabel(.done)
                .onSubmit(submitCorrection)
                .accessibilityIdentifier("confirm.correction")
            Button(model.usingDeepSeek ? "核对后发送" : "更新建议", action: submitCorrection)
                .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .frame(minHeight: 44)
                .accessibilityIdentifier("confirm.update")
        }
    }

    private func submitCorrection() {
        editingCorrection = false
        guard !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.correct(correction)
        if model.consent == nil {
            correction = ""
            adjusting = false
        }
    }
}

private struct SchedulePreview: View {
    let steps: [RestStep]
    @Environment(\.dynamicTypeSize) private var typeSize

    private func instruction(_ plan: RestPlan) -> String {
        switch plan {
        case .ease: "轻轻活动肩膀和手腕"
        case .view: "看看窗外或远处"
        case .walk: "在附近走一圈再回座"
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
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                             : AnyLayout(HStackLayout(spacing: 16))
        return HStack(spacing: 18) {
            Image(systemName: step.plan == .ease ? "figure.arms.open" : step.plan.symbol)
                .font(.system(size: 26))
                .frame(width: 34)
                .foregroundStyle(RecessStyle.green)
            layout {
                Text(time).font(.headline)
                    .fixedSize(horizontal: !stacked, vertical: true)
                    .frame(minWidth: stacked ? nil : 70, alignment: .leading)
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
