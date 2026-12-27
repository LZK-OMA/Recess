import SwiftUI

struct HomeView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @State private var settingsOpen = false
    @State private var choosingDuration = false
    @State private var adjusting = false
    @State private var moreFeelings = false
    @State private var writing = false
    @State private var canDictate = false
    @State private var voiceOpen = false
    @State private var controlsHeight: CGFloat = 0
    @FocusState private var editing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var roomy: Bool { typeSize >= .xxLarge }
    private var pinActions: Bool { typeSize.isAccessibilitySize && !writing }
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
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        header(height: artwork).id("top")
                        VStack(alignment: .leading, spacing: 0) {
                            duration
                            planSection
                            if !pinActions { startActions }
                            Divider().padding(.top, 6).padding(.bottom, 14)
                            feelings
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
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if pinActions {
                        startActions
                            .padding(.horizontal, RecessStyle.inset)
                            .padding(.vertical, 8)
                            .background(RecessStyle.paper)
                            .overlay(alignment: .top) { Divider() }
                    }
                }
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
        .sheet(isPresented: $settingsOpen) {
            SettingsView(model: model, reminders: reminders)
        }
        .sheet(isPresented: $voiceOpen, onDismiss: { canDictate = VoiceInputSession.isAvailable }) {
            VoiceInputSheet(note: $model.draft.note)
        }
        .sheet(isPresented: $choosingDuration) {
            DurationPicker(initial: model.draft.minutes ?? 5,
                           apply: model.chooseMinutes)
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(360), .large])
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
                .accessibilityIdentifier(typeSize == .accessibility5 ? "home.greeting.ax5" : "home.greeting")
                .padding(.top, roomy ? 6 : height * 0.11)
                .padding(.bottom, 12)
            Spacer(minLength: 0)
        }
        .padding(.leading, 20)
        .frame(maxWidth: .infinity, minHeight: roomy ? 0 : height, alignment: .topLeading)
        .background {
            if !roomy {
                GeometryReader { proxy in
                    WindowScene(name: "WindowHome", aspect: proxy.size.width / height)
                        .overlay {
                            LinearGradient(colors: [RecessStyle.paper.opacity(0.65), .clear],
                                           startPoint: .leading, endPoint: .center)
                        }
                }
            }
        }
    }

    private var duration: some View {
        VStack(spacing: 8) {
            let columns = typeSize.isAccessibilitySize ? 1 : roomy ? 2 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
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
                .accessibilityHint("选择 1 到 30 分钟")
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
        let separator = typeSize.isAccessibilitySize ? "\n" : " · "
        return "\(model.displayStartTitle)\(separator)\(minutes) 分钟"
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
        let layout = roomy || model.routine.isCombination
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            let planLayout = roomy ? AnyLayout(VStackLayout(alignment: .leading))
                                   : AnyLayout(HStackLayout(spacing: 6))
            planLayout {
                Image(systemName: model.plan.symbol).font(.title3).accessibilityHidden(true)
                Text(model.displayPlanTitle).font(.headline).accessibilityIdentifier("home.plan")
                Text(model.plan == .walk ? "· 离座" : model.plan == .guide ? "· 耳机" : "· 静音")
                    .font(.callout.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHint(model.plan == .walk ? "离座，静音" : "不离座")
            if !roomy && !model.routine.isCombination { Divider().frame(height: 20) }
            Button {
                editing = false
                adjusting.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text(adjusting ? "收起条件" : "调整条件")
                    Image(systemName: adjusting ? "chevron.up" : "chevron.right").font(.caption.bold())
                }
                .frame(minHeight: 44)
            }
            .font(.callout.weight(.semibold))
            .accessibilityIdentifier("home.conditions")
        }
    }

    private var planControls: some View {
        let layout = roomy ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                           : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if model.canSwap {
                Button(action: model.swap) {
                    Label("换一个", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44)
                }
                .accessibilityIdentifier("home.swap")
            }
            if model.routine.hasView {
                Button("这里看不到远处", action: model.excludeDistantView)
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
                Button("不离座") { setMovement(leave: false, walk: false) }
                Button("可以离座") { setMovement(leave: true, walk: false) }
                Button("可以离座，想走走") { setMovement(leave: true, walk: true) }
                    .disabled(!model.draft.supportsWalk)
            } label: {
                condition("离座", model.draft.wantsWalk ? "可以离座，想走走" : model.draft.canLeave ? "可以离座" : "不离座", "chair")
            }
            .accessibilityIdentifier("home.movement")
            Menu {
                Button("静音") { setGuide(false) }
                Button("听引导（需耳机）") { setGuide(true) }
                    .disabled(!RestPlan.guide.supports(minutes: model.draft.minutes ?? 0))
            } label: {
                condition("声音", model.draft.wantsGuide ? "听引导（需耳机）" : "静音", "headphones")
            }
            .accessibilityIdentifier("home.sound")
            if model.draft.quietRequested || model.draft.unverifiedDescription {
                Text(model.draft.quietRequested ? "选择了「只想安静」，本次保持原位静音。" : "原话未经核对时，只提供原位静休和只计时。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted).padding(.bottom, 8)
            }
            if !RestPlan.guide.supports(minutes: model.draft.minutes ?? 0) {
                Text(model.draft.supportsWalk
                     ? "想听耳机引导，可以选 3 或 5 分钟。"
                     : "走动需要至少 3 分钟。耳机引导可选 3 或 5 分钟。")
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

    private func setMovement(leave: Bool, walk: Bool) {
        var draft = model.draft
        draft.canLeave = leave
        draft.wantsWalk = walk
        // An explicit request to walk need not undo a refusal to stretch.
        if walk { draft.declinedExercise = false }
        draft.movementChosen = true
        model.draft = draft
    }

    private func setGuide(_ enabled: Bool) {
        var draft = model.draft
        draft.wantsGuide = enabled
        draft.soundChosen = true
        model.draft = draft
    }

    private var feelings: some View {
        VStack(alignment: .leading, spacing: 8) {
            let heading = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout())
            heading {
                Text("现在感觉怎么样？").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer() }
                if model.draft.feelings.isEmpty {
                    Text("可跳过").font(.subheadline).foregroundStyle(RecessStyle.muted)
                } else {
                    Button("清空", action: model.clearFeelings)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("home.clearFeelings")
                }
            }
            .frame(minHeight: 35)
            let columns = typeSize.isAccessibilitySize ? 1 : roomy ? 2 : 5
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 8) {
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
                let count = roomy ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count)) {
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
        #if targetEnvironment(simulator)
        return "让 AI 帮我选"
        #else
        return "说说我的情况"
        #endif
    }

    private var assistantDetail: String {
        guard model.draft.supportsAssistance else { return "请先选择休息时长" }
        if model.previewMode != .off { return "模拟安排，不联网" }
        #if targetEnvironment(simulator)
        return "按情况安排休息"
        #else
        return "保留原话，手动整理"
        #endif
    }

    private func openEditor(personal: Bool) {
        model.setPersonalNote(personal)
        writing = true
    }

    private var assistantEntry: some View {
        let layout = roomy ? AnyLayout(VStackLayout(spacing: 8))
                           : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            entryButton(personal: false, title: assistantTitle, detail: assistantDetail)
            entryButton(personal: true, title: "给自己留句话", detail: "本机便签，不改方案")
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
                Button(model.isPersonalNote ? "也想用它调整休息" : "切换为纯便签") {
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
                    #if !targetEnvironment(simulator)
                    Text("当前设备不联网。切换为纯便签后，可按感受选休息方式。")
                        .font(.footnote).foregroundStyle(RecessStyle.muted)
                    #endif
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
                    Label("查看方案与编辑返回卡", systemImage: "square.and.pencil")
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
        #if targetEnvironment(simulator)
        if model.previewMode == .off {
            ActionButton(title: "核对后让 AI 帮我选", symbol: "sparkles") {
                editing = false
                model.requestDeepSeek()
            }
            .accessibilityIdentifier("home.deepseek")
        }
        #endif
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $model.draft.note)
                .focused($editing)
                .scrollContentBackground(.hidden)
                .padding(9)
                .frame(height: typeSize.isAccessibilitySize ? 220 : 126)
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
        if model.isPersonalNote { return "只在回来时给你看，不会用来安排休息。" }
        if model.previewMode != .off { return "可以写下回来想做的事。本机模拟不会发送留言。" }
        #if targetEnvironment(simulator)
        return "可以一起写下回来想做的事。每次发送前都会请你确认。"
        #else
        return "本机保留原话，可以手动填写返回卡。"
        #endif
    }
}

private struct DurationPicker: View {
    @State private var minutes: Int
    let apply: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    init(initial: Int, apply: @escaping (Int) -> Void) {
        _minutes = State(initialValue: initial)
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            Picker("休息时长", selection: $minutes) {
                ForEach(RestDraft.localMinutes, id: \.self) { value in
                    Text(verbatim: "\(value) 分钟").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .accessibilityIdentifier("duration.picker")
            .navigationTitle("休息几分钟？")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("duration.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        apply(minutes)
                        dismiss()
                    }
                    .accessibilityIdentifier("duration.apply")
                }
            }
        }
        .tint(RecessStyle.green)
    }
}
