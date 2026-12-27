import SwiftUI

struct HomeView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @State private var settingsOpen = false
    @State private var projectKeyIssue: TongjiKey.Failure?
    @Environment(\.scenePhase) private var phase
    @State private var choosingDuration = false
    @State private var adjusting = false
    @State private var moreFeelings = false
    @State private var writing = false
    @State private var canDictate = false
    @State private var voiceOpen = false
    @State private var controlsHeight: CGFloat = 0
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var minuteWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .subheadline) private var feelingWidth: CGFloat = 60
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 126

    private var expandedPlan: Bool {
        !model.draft.feelings.isEmpty || model.plan != .quiet || model.matchesHistory
            || model.draft.need != nil || model.draft.wantsWalk || model.draft.wantsGuide
            || model.draft.unverifiedDescription
    }

    var body: some View {
        GeometryReader { proxy in
            // Let a longer recommendation borrow space from the illustration,
            // never from the tap targets. Short screens can still scroll.
            let artwork = min(proxy.size.width / 1.5, max(160, proxy.size.height - controlsHeight))
            let width = proxy.size.width - 2 * RecessStyle.inset
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        header(height: artwork).id("top")
                        VStack(alignment: .leading, spacing: 0) {
                            duration(width: width)
                            planSection
                            startActions
                            Divider().padding(.top, 6).padding(.bottom, 14)
                            feelings(width: width)
                            noteSection(scroll: scroll).padding(.top, 14)
                        }
                        .padding(.horizontal, RecessStyle.inset)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                            controlsHeight = $0
                        }
                    }
                }
                .accessibilityIdentifier("home.scroll")
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: writing) { _, open in
                    if open { reveal("message", in: scroll) }
                }
                .onChange(of: editing) { _, focused in
                    if focused { scroll.scrollTo("editor", anchor: .center) }
                }
                // Focus, the keyboard inset and the first nonempty note can
                // each change the layout separately. Ignore manual scrolling.
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.visibleRect.height
                } action: { old, new in
                    if editing && new < old { scroll.scrollTo("editor", anchor: .center) }
                }
                .onChange(of: controlsHeight) {
                    if editing { scroll.scrollTo("editor", anchor: .center) }
                }
                .onChange(of: moreFeelings) { _, open in
                    if open { reveal("feelings", in: scroll) }
                }
                .onChange(of: model.previewNotice) { _, notice in
                    if notice != nil { reveal("top", in: scroll) }
                }
            }
        }
        .background(RecessStyle.paper.ignoresSafeArea())
        .clipped()
        .task(id: phase == .active && !settingsOpen && model.consent == nil) {
            guard TongjiKey.usesProjectFile, !TongjiKey.isolated,
                  phase == .active, !settingsOpen, model.consent == nil else { return }
            let issue = await ProjectKeyStatus.problem()
            if !Task.isCancelled { projectKeyIssue = issue }
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsView(model: model, reminders: reminders)
        }
        .sheet(isPresented: $voiceOpen, onDismiss: { canDictate = VoiceInputSession.isAvailable }) {
            VoiceInputSheet(note: $model.draft.note)
        }
        .sheet(isPresented: $choosingDuration) {
            DurationInput(current: model.draft.minutes, apply: model.chooseMinutes)
                .presentationDetents([.height(220), .large])
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { editing = false }
                    .accessibilityIdentifier("home.done")
            }
        }
    }

    private func reveal(_ id: String, in scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            scroll.scrollTo(id, anchor: .top)
        }
    }

    private func header(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recess")
                    .font(.custom("Georgia-Italic", size: 32, relativeTo: .title))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                Spacer()
                Button { settingsOpen = true } label: {
                    Image(systemName: "gearshape")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(RecessStyle.paper.opacity(0.8), in: Circle())
                }
                .accessibilityLabel("设置")
                .accessibilityIdentifier("home.settings")
            }
            .padding(.trailing, 8)
            Text("学累了？\n歇一会儿吧")
                .font(.recessSerif(31, relativeTo: .largeTitle))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home.greeting")
                .padding(.top, height * 0.11)
                .padding(.bottom, 12)
            Spacer(minLength: 0)
        }
        .padding(.leading, 20)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .background {
            GeometryReader { proxy in
                WindowScene(name: "WindowHome", aspect: proxy.size.width / height)
                    .overlay {
                        LinearGradient(colors: [RecessStyle.paper.opacity(0.65), .clear],
                                       startPoint: .leading, endPoint: .center)
                    }
            }
        }
    }

    private func columns(_ maximum: Int, width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> [GridItem] {
        let capacity = Int((width + spacing) / (minimum + spacing))
        let count = max(1, min(maximum, capacity))
        return Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
    }

    private func duration(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: columns(4, width: width, minimum: minuteWidth, spacing: 6), spacing: 6) {
                ForEach(RestDraft.shortcuts, id: \.self) { minutes in
                    minuteButton(minutes) {
                        editing = false
                        model.chooseMinutes(minutes)
                    }
                    .accessibilityIdentifier("home.minutes.\(minutes)")
                }
                minuteButton(model.draft.customMinutes) {
                    editing = false
                    choosingDuration = true
                }
                .accessibilityHint("输入休息时长，最短 1 分钟，最长 30 分钟")
                .accessibilityIdentifier("home.moreMinutes")
            }
            if let notice = model.previewNotice {
                Text(notice).font(.subheadline).foregroundStyle(RecessStyle.muted)
            }
        }
        .padding(.bottom, 6)
    }

    private func minuteButton(_ minutes: Int?, action: @escaping () -> Void) -> some View {
        let selected = minutes != nil && model.draft.minutes == minutes
        return Button(action: action) {
            HStack(spacing: 3) {
                if let minutes {
                    Text(verbatim: String(minutes)).font(.title2.bold().monospacedDigit())
                    Text("分钟").font(.subheadline.weight(.semibold))
                    if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                } else {
                    Text("自定义").font(.headline)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.66)
            .padding(.horizontal, 3)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(selected ? Color.white : RecessStyle.ink)
            .background(selected ? RecessStyle.green : RecessStyle.sage, in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(minutes.map { "\($0) 分钟" } ?? "自定义")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            conditionSummary
            if adjusting { conditions }
            if (expandedPlan || adjusting) && model.draft.minutes != nil {
                Text(model.displayPlanReason)
                    .font(.subheadline).foregroundStyle(RecessStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.reason")
                if model.routine.isCombination {
                    Text(model.routine.steps.map { "\($0.seconds / 60) 分钟\($0.plan.shortName)" }
                        .joined(separator: " → "))
                        .font(.footnote.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("home.steps")
                }
                planControls
            }
        }
        .padding(.horizontal, expandedPlan || adjusting ? 12 : 4)
        .padding(.vertical, expandedPlan || adjusting ? 6 : 2)
        .background(expandedPlan || adjusting ? RecessStyle.sage.opacity(0.64) : .clear,
                    in: .rect(cornerRadius: 16))
        .padding(.bottom, 8)
    }

    private var startTitle: String {
        guard let minutes = model.draft.minutes else { return "请先选择时长" }
        return "\(model.displayStartTitle) · \(minutes) 分钟"
    }

    private var startActions: some View {
        VStack(spacing: 3) {
            ActionButton(title: startTitle, symbol: "play") { model.start() }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.start")
            ActionButton(title: "只计时", symbol: "stopwatch", primary: false) { model.start(timerOnly: true) }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.timer")
        }
    }

    private var conditionSummary: some View {
        let layout = model.routine.isCombination
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 6) {
                Image(systemName: model.plan.symbol).font(.title3).accessibilityHidden(true)
                let title = Text(model.displayPlanTitle).font(.headline).accessibilityIdentifier("home.plan")
                let status = model.plan == .walk ? "离座" : model.plan == .guide ? "耳机" : "静音"
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        title
                        Text("· \(status)")
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        Text(status)
                    }
                }
                .font(.callout.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHint(model.plan == .walk ? "离座，静音" : "不离座")
            if !model.routine.isCombination { Divider().frame(height: 20) }
            Button {
                editing = false
                adjusting.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text(adjusting ? "收起偏好" : "调整偏好")
                    Image(systemName: adjusting ? "chevron.up" : "chevron.right").font(.caption.bold())
                }
                .frame(minHeight: 44)
            }
            .font(.callout.weight(.semibold))
            .accessibilityIdentifier("home.conditions")
        }
    }

    private var planControls: some View {
        AdaptiveRow(spacing: 12, rowSpacing: 2) {
            if model.canSwap {
                Button(action: model.swap) {
                Label("换个方案", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44)
                }
                .accessibilityIdentifier("home.swap")
            }
            if model.routine.hasView {
                Button("不方便远眺", action: model.excludeDistantView)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home.excludeView")
            }
            if model.routine.hasStretch || model.plan == .walk {
                Button("不想动", action: model.excludeStretch)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home.excludeStretch")
            }
        }
        .font(.subheadline.weight(.medium))
    }

    private var conditions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Menu {
                Button("不指定") { model.draft.scene = nil }
                ForEach(RestScene.allCases, id: \.self) { scene in
                    Button(scene.title) { model.draft.scene = scene }
                }
            } label: {
                condition("场景", model.draft.scene?.title ?? "不指定", "mappin.and.ellipse")
            }
            .accessibilityIdentifier("home.scene")
            Menu {
                Button("不离座") { model.setMovement(leave: false, walk: false) }
                Button("可以离座") { model.setMovement(leave: true, walk: false) }
                Button("可以离座，想走走") { model.setMovement(leave: true, walk: true) }
                    .disabled(!model.draft.supportsWalk)
            } label: {
                condition("离座", model.draft.wantsWalk ? "可以离座，想走走" : model.draft.canLeave ? "可以离座" : "不离座", "chair")
            }
            .accessibilityIdentifier("home.movement")
            Menu {
                Button("静音") { model.setGuide(false) }
                Button("语音引导（需耳机）") { model.setGuide(true) }
                    .disabled(!RestPlan.guide.supports(minutes: model.draft.minutes ?? 0))
            } label: {
                condition("声音", model.draft.wantsGuide ? "语音引导（需耳机）" : "静音", "headphones")
            }
            .accessibilityIdentifier("home.sound")
            if model.draft.quietRequested || model.draft.unverifiedDescription {
                Text(model.draft.quietRequested ? "你选了「只想安静」，这次不离座，也不播放声音。" : "暂未确认你的需求，可以先安静休息或只计时。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted).padding(.bottom, 8)
            }
            if !RestPlan.guide.supports(minutes: model.draft.minutes ?? 0) {
                Text(model.draft.supportsWalk
                     ? "想听语音引导，可以选 3 或 5 分钟。"
                     : "走动至少需要 3 分钟。想听语音引导，可以选 3 或 5 分钟。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted).padding(.bottom, 8)
                    .accessibilityIdentifier("home.activityLimits")
            }
        }
    }

    private func condition(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(value)
            Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
        .frame(minHeight: 44).font(.subheadline.weight(.medium))
        .contentShape(Rectangle())
    }

    private func feelings(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveRow {
                Text("现在感觉怎么样？").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.draft.feelings.isEmpty {
                    Text("可跳过").font(.subheadline).foregroundStyle(RecessStyle.muted)
                } else {
                    Button("清空", action: model.clearFeelings)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("home.clearFeelings")
                }
            }
            .frame(minHeight: 35)
            LazyVGrid(columns: columns(5, width: width, minimum: feelingWidth, spacing: 4), spacing: 8) {
                ForEach(RestFeeling.common, id: \.self) { feeling in
                    feelingButton(feeling)
                }
                Button { moreFeelings.toggle() } label: {
                    feelingIcon(moreFeelings ? "收起" : "更多",
                                symbol: moreFeelings ? "chevron.up.circle" : "ellipsis.circle")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.moreFeelings")
            }
            let extra = RestFeeling.allCases.filter { !RestFeeling.common.contains($0) &&
                (moreFeelings || model.draft.feelings.contains($0)) }
            if !extra.isEmpty {
                LazyVGrid(columns: columns(2, width: width, minimum: feelingWidth * 2, spacing: 8)) {
                    ForEach(extra, id: \.self) { feeling in
                        Choice(title: feeling.title, selected: model.draft.feelings.contains(feeling)) {
                            model.toggleFeeling(feeling)
                        }
                        .accessibilityIdentifier("home.feeling.\(feeling.rawValue)")
                    }
                }
            }
        }
        .id("feelings")
    }

    private func feelingIcon(_ title: String, symbol: String, selected: Bool = false) -> some View {
        VStack(spacing: 7) {
            Image(systemName: selected ? "checkmark.circle.fill" : symbol)
                .font(.title2)
                .frame(minHeight: 26)
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 65)
        .foregroundStyle(selected ? Color.white : RecessStyle.green)
        .background(selected ? RecessStyle.green : Color.clear, in: .rect(cornerRadius: 14))
        .contentShape(Rectangle())
    }

    private func feelingButton(_ feeling: RestFeeling) -> some View {
        let selected = model.draft.feelings.contains(feeling)
        return Button {
            model.toggleFeeling(feeling)
        } label: {
            feelingIcon(feeling.title, symbol: feeling.symbol, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(feeling.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("home.feeling.\(feeling.rawValue)")
    }

    private var assistantTitle: String {
        guard model.draft.supportsAssistance else { return "描述情况" }
        if model.previewMode != .off { return "本机规则模拟" }
        return "让 AI 帮我选"
    }

    private var assistantDetail: String {
        guard model.draft.supportsAssistance else { return "请先选择休息时长" }
        if model.previewMode != .off { return "模拟安排，不联网" }
        if projectKeyIssue != nil { return "请检查 api.md" }
        return "按情况安排休息"
    }

    private func openEditor(personal: Bool) {
        model.setPersonalNote(personal)
        writing = true
    }

    private var assistantEntry: some View {
        AdaptiveRow(spacing: 10, rowSpacing: 8) {
            entryButton(personal: false, title: assistantTitle, detail: assistantDetail)
            entryButton(personal: true, title: "给自己留句话", detail: "只存在本机，不影响安排")
        }
    }

    private func entryButton(personal: Bool, title: String, detail: String) -> some View {
        Button { openEditor(personal: personal) } label: {
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: personal ? "bookmark.fill" : model.draft.supportsAssistance ? "sparkles" : "text.bubble")
                        .foregroundStyle(personal ? RecessStyle.bookmark : RecessStyle.green)
                        .accessibilityHidden(true)
                    Text(title).font(.headline)
                }
                Text(detail).font(.footnote).foregroundStyle(RecessStyle.muted)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(personal ? RecessStyle.bookmark.opacity(0.12) : RecessStyle.sage,
                        in: .rect(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(detail)")
        .accessibilityIdentifier(personal ? "home.personal" : "home.toggleNote")
    }

    private func noteSection(scroll: ScrollViewProxy) -> some View {
        let panel = writing || model.draft.hasNote
        let tint = model.isPersonalNote ? RecessStyle.bookmark.opacity(0.12) : RecessStyle.sage
        return VStack(alignment: .leading, spacing: 10) {
            if writing {
                HStack {
                    Text(model.isPersonalNote ? "本机便签" : "说说你的情况").font(.headline)
                    Spacer()
                    Button("收起") { editing = false; writing = false }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.collapseNote")
                }
                editor
                Button(model.isPersonalNote ? "用这段话安排休息" : "仅作为便签") {
                    editing = false
                    model.setPersonalNote(!model.isPersonalNote)
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .accessibilityIdentifier("home.switchPurpose")
                if !model.isPersonalNote {
                    if !model.draft.supportsAssistance {
                        Text("请先选择 1～30 分钟的休息时长。")
                            .font(.footnote).foregroundStyle(RecessStyle.muted)
                    } else if model.draft.hasNote {
                        assistance
                    }
                }
                if model.draft.hasNote {
                    ActionButton(title: "仅在本机保留", symbol: "lock", primary: model.isPersonalNote) {
                        editing = false
                        writing = false
                        reveal("top", in: scroll)
                    }
                    .accessibilityIdentifier("home.local")
                }
            } else if model.draft.hasNote {
                Button { writing = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: model.isPersonalNote ? "bookmark.fill" : "text.bubble")
                            .foregroundStyle(model.isPersonalNote ? RecessStyle.bookmark : RecessStyle.green)
                        Text(verbatim: model.draft.note).lineLimit(2).privacySensitive()
                        Spacer()
                        Image(systemName: "pencil")
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("home.toggleNote")
            } else {
                assistantEntry
            }
            if model.draft.hasNote {
                Button {
                    editing = false
                    model.suggest(simulate: false)
                } label: {
                    Label("查看休息方案和学习记录", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.suggest")
            }
        }
        .padding(.horizontal, panel ? 14 : 0).padding(.vertical, panel ? 12 : 0)
        .background(panel ? tint : .clear, in: .rect(cornerRadius: 16))
        .id("message")
    }

    @ViewBuilder
    private var assistance: some View {
        if model.previewMode != .off {
            ActionButton(title: "本机规则模拟 · 未联网", symbol: "testtube.2", primary: false) {
                editing = false
                model.suggest()
            }
            .accessibilityIdentifier("home.preview")
        }
        if model.previewMode == .off {
            ActionButton(title: "确认发送内容", symbol: "sparkles") {
                editing = false
                model.requestDeepSeek()
            }
            .accessibilityIdentifier("home.deepseek")
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $model.draft.note)
                .focused($editing)
                .scrollContentBackground(.hidden)
                .padding(9)
                .frame(height: min(editorHeight, 220))
                .background(.white, in: .rect(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15).stroke(RecessStyle.green.opacity(editing ? 1 : 0.2))
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if model.draft.note.isEmpty {
                        Text(model.isPersonalNote ? "例如，回来核对表格第二列" : "例如，眼睛酸，想走走，可电脑没人看。")
                            .foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal, 14).padding(.vertical, 17)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("本次留言")
                .accessibilityIdentifier("home.note")
                .privacySensitive()
                .id("editor")
            if canDictate {
                Button {
                    editing = false
                    voiceOpen = true
                } label: {
                    Label("语音输入 · 本机转写", systemImage: "mic")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("home.voice")
            }
            HStack {
                Text(editorHint)
                    .font(.footnote).foregroundStyle(RecessStyle.muted)
                if model.draft.hasNote {
                    Spacer()
                    Button("清空") { model.editNote("") }
                        .font(.subheadline).frame(minHeight: 44)
                        .accessibilityIdentifier("home.clearNote")
                }
            }
        }
        .task { canDictate = VoiceInputSession.isAvailable }
    }

    private var editorHint: String {
        if model.isPersonalNote { return "这条便签只存在本机，不影响休息安排。" }
        if model.previewMode != .off { return "可以写下回来想做的事。本机模拟不会发送留言。" }
        return "可以一起写下回来想做的事。每次发送前都会请你确认。"
    }
}

private struct DurationInput: View {
    let current: Int?
    let apply: (Int) -> Void
    @State private var input = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var minutes: Int? { RestDraft.parseCustomMinutes(input) }

    private func confirm() {
        guard let minutes else { return }
        apply(minutes)
        dismiss()
    }

    var body: some View {
        let invalid = !input.isEmpty && minutes == nil
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    TextField("1～30", text: $input)
                        .font(.title.bold().monospacedDigit())
                        .foregroundStyle(RecessStyle.ink)
                        .keyboardType(.numberPad)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(confirm)
                        .accessibilityLabel("休息时长")
                        .accessibilityHint("请输入 1 到 30 之间的整数，单位为分钟")
                        .accessibilityIdentifier("duration.input")
                    Text("分钟")
                        .font(.headline)
                        .foregroundStyle(RecessStyle.muted)
                        .fixedSize()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 62)
                .background(.white, in: .rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(invalid ? Color.red : RecessStyle.green, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
                if invalid {
                    Text("请输入 1 到 30 之间的整数。")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("duration.error")
                } else if let current {
                    Text("当前时长为 \(current) 分钟")
                        .foregroundStyle(RecessStyle.muted)
                }
            }
            .font(.subheadline)
            .padding(RecessStyle.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RecessStyle.paper.ignoresSafeArea())
            .navigationTitle("休息几分钟？")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { focused = true }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("duration.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定", action: confirm)
                        .disabled(minutes == nil)
                        .accessibilityIdentifier("duration.apply")
                }
            }
        }
        .tint(RecessStyle.green)
    }
}
