import SwiftUI

struct HomeView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @State private var settingsOpen = false
    @State private var choosingDuration = false
    @State private var adjusting = false
    @State private var moreFeelings = false
    @State private var writing = false
    @FocusState private var editing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var roomy: Bool { typeSize >= .xxLarge }
    private var expandedPlan: Bool {
        !model.draft.feelings.isEmpty || model.plan != .quiet || model.matchesHistory
            || model.draft.need != nil || model.draft.wantsWalk || model.draft.wantsGuide
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header.id("top")
                    duration
                    startSection
                    Divider()
                    feelings
                    noteSection(scroll: scroll)
                }
                .padding(.horizontal, RecessStyle.inset)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: writing) { _, open in
                if open { reveal("message", in: scroll) }
            }
            .onChange(of: moreFeelings) { _, open in
                if open { reveal("feelings", in: scroll) }
            }
            .onChange(of: model.previewNotice) { _, notice in
                if notice != nil { reveal("top", in: scroll) }
            }
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsView(model: model, reminders: reminders)
        }
        .sheet(isPresented: $choosingDuration) {
            DurationPicker(initial: model.draft.minutes ?? model.pendingLocalMinutes ?? 1,
                           apply: model.chooseMinutes)
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(360), .large])
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { editing = false }
            }
        }
    }

    private func reveal(_ id: String, in scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            scroll.scrollTo(id, anchor: .top)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "leaf.fill").foregroundStyle(RecessStyle.green).accessibilityHidden(true)
            Text("Recess").font(.system(.title2, design: .serif, weight: .semibold)).italic()
            Spacer()
            Button { settingsOpen = true } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("设置")
            .accessibilityIdentifier("home.settings")
        }
    }

    private var duration: some View {
        VStack(spacing: 10) {
            Text("歇一会儿吧").font(.title3.weight(.medium)).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(typeSize == .accessibility5 ? "home.greeting.ax5" : "home.greeting")
            Text(verbatim: model.draft.minutes.map { String(format: "%02d:00", $0) } ?? "--:--")
                .font(.system(size: 86, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityIdentifier("home.time")
            let columns = typeSize.isAccessibilitySize ? 1 : roomy ? 2 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(RestDraft.shortcuts, id: \.self) { minutes in
                    Choice(title: "\(minutes) 分钟", selected: model.draft.minutes == minutes) {
                        editing = false
                        model.chooseMinutes(minutes)
                    }
                    .accessibilityIdentifier("home.minutes.\(minutes)")
                }
                Choice(title: "更多", selected: model.draft.minutes != nil && !model.draft.supportsAssistance) {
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
        .frame(maxWidth: .infinity)
    }

    private var startSection: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                let layout = roomy ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                   : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    layout {
                        HStack(spacing: 6) {
                            Image(systemName: model.plan.symbol)
                                .foregroundStyle(RecessStyle.green).accessibilityHidden(true)
                            Text(model.plan.title).font(.headline).accessibilityIdentifier("home.plan")
                        }
                        Text(model.plan == .walk ? "离座 · 静音" : model.plan == .guide ? "不离座 · 耳机" : "不离座 · 静音")
                            .font(.subheadline).foregroundStyle(RecessStyle.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        editing = false
                        adjusting.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(adjusting ? "收起条件" : "调整条件")
                            Image(systemName: adjusting ? "chevron.up" : "chevron.down").font(.caption2.bold())
                        }.frame(minHeight: 44)
                    }
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: !roomy, vertical: true)
                    .accessibilityIdentifier("home.conditions")
                }
                if adjusting { conditions }
                if (expandedPlan || adjusting) && model.draft.minutes != nil {
                    Text(model.planReason)
                        .font(.subheadline).foregroundStyle(RecessStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("home.reason")
                    if model.canSwap {
                        layout {
                            Button(action: model.swap) {
                                Label("换一个", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("home.swap")
                            if model.plan == .view {
                                Button("这里看不到远处", action: model.excludeDistantView)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                                    .accessibilityIdentifier("home.excludeView")
                            }
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
            }
            .padding(.horizontal, expandedPlan || adjusting ? 14 : 2)
            .padding(.vertical, expandedPlan || adjusting ? 6 : 0)
            .background(expandedPlan || adjusting ? Color.white.opacity(0.78) : .clear,
                        in: .rect(cornerRadius: 20))

            if let minutes = model.pendingLocalMinutes {
                ActionButton(title: "本机休息 \(minutes) 分钟", symbol: "play.fill", action: model.startPendingLocal)
                    .accessibilityIdentifier("home.startLocal")
            } else {
                ActionButton(title: model.plan.startTitle, symbol: "play.fill") { model.start() }
                    .disabled(model.draft.minutes == nil)
                    .accessibilityIdentifier("home.start")
            }
            ActionButton(title: "只计时", symbol: "stopwatch", primary: false) { model.start(timerOnly: true) }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.timer")
        }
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
            if model.draft.quietRequested || model.draft.hasNote {
                Text(model.draft.quietRequested ? "选择了「只想安静」，本次保持原位静音。" : "原话未经核对时，只提供原位静休和只计时。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted).padding(.bottom, 8)
            } else if !RestPlan.guide.supports(minutes: model.draft.minutes ?? 0) {
                Text("走动和耳机引导仅适用于 3、5 分钟。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted).padding(.bottom, 8)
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
                Text("现在感觉怎么样？").font(.headline).accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer() }
                if model.draft.feelings.isEmpty {
                    Text("可多选，也可跳过").font(.footnote).foregroundStyle(RecessStyle.muted)
                } else {
                    Button("清空", action: model.clearFeelings)
                        .font(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("home.clearFeelings")
                }
            }
            .frame(minHeight: 44)
            let columns = typeSize.isAccessibilitySize ? 1 : roomy ? 2 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                ForEach(RestFeeling.common, id: \.self) { feeling in
                    feelingButton(feeling)
                }
            }
            let extra = RestFeeling.allCases.filter { !RestFeeling.common.contains($0) &&
                (moreFeelings || model.draft.feelings.contains($0)) }
            if !extra.isEmpty {
                let count = roomy ? 1 : 2
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(Array(stride(from: 0, to: extra.count, by: count)), id: \.self) { index in
                        GridRow {
                            ForEach(extra[index...].prefix(count), id: \.self) { feeling in
                                Choice(title: feeling.title, selected: model.draft.feelings.contains(feeling)) {
                                    model.toggleFeeling(feeling)
                                }
                                .accessibilityIdentifier("home.feeling.\(feeling.rawValue)")
                            }
                        }
                    }
                }
            }
            Button { moreFeelings.toggle() } label: {
                Label(moreFeelings ? "收起感受" : "更多感受", systemImage: moreFeelings ? "chevron.up" : "chevron.down")
                    .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("home.moreFeelings")
        }
        .id("feelings")
    }

    private func feelingButton(_ feeling: RestFeeling) -> some View {
        let selected = model.draft.feelings.contains(feeling)
        return Button {
            model.toggleFeeling(feeling)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: selected ? "checkmark.circle.fill" : feeling.symbol).font(.title3)
                Text(feeling.title).font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .foregroundStyle(selected ? Color.white : RecessStyle.green)
            .background(selected ? RecessStyle.green : Color.white.opacity(0.82), in: .rect(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(feeling.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("home.feeling.\(feeling.rawValue)")
    }

    private func noteSection(scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                editing = false
                writing.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: writing ? "minus.circle" : model.draft.hasNote ? "square.and.pencil" : "plus.circle")
                        .font(.title3)
                    if writing {
                        Text("收起留言")
                    } else if model.draft.hasNote {
                        Text("已留在本机").font(.footnote.bold())
                        Text(verbatim: model.draft.note).lineLimit(1).privacySensitive()
                    } else {
                        Text("说说你的情况，或给回来时的自己留句话")
                    }
                }
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("home.toggleNote")

            if writing {
                editor
                if !model.draft.supportsAssistance {
                    Text("AI 整理支持 1、3、5 分钟。也可以选择本机休息。")
                        .font(.footnote).foregroundStyle(RecessStyle.muted)
                }
                if model.draft.hasNote {
                    ActionButton(title: "仅在本机保留", symbol: "lock", primary: false) {
                        editing = false
                        writing = false
                        reveal("top", in: scroll)
                    }
                    .accessibilityIdentifier("home.local")
                    if model.draft.supportsAssistance {
                        assistance
                    }
                }
            }
            if model.draft.hasNote {
                Button {
                    editing = false
                    model.suggest(simulate: false)
                } label: {
                    Label("查看方案与编辑返回卡", systemImage: "square.and.pencil")
                        .frame(minHeight: 44)
                }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.suggest")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RecessStyle.sage.opacity(0.6), in: .rect(cornerRadius: 18))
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
            ActionButton(title: "用 AI 整理", symbol: "sparkles", primary: false) {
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
                }
                .overlay(alignment: .topLeading) {
                    if model.draft.note.isEmpty {
                        Text("例如，回来核对表格第二列")
                            .foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal, 14).padding(.vertical, 17)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("本次留言")
                .accessibilityIdentifier("home.note")
                .privacySensitive()
            HStack {
                Text("默认只留在本机。用 AI 整理前会逐次征求同意。")
                    .font(.footnote).foregroundStyle(RecessStyle.muted)
                if model.draft.hasNote {
                    Spacer()
                    Button("清空") { model.editNote("") }
                        .font(.subheadline).frame(minHeight: 44)
                        .accessibilityIdentifier("home.clearNote")
                }
            }
        }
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
