import SwiftUI

struct HomeView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @State private var settingsOpen = false
    @FocusState private var editing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RestPage {
            HStack {
                Text("Recess").font(.system(.title, design: .serif, weight: .semibold)).italic()
                Spacer()
                Button { settingsOpen = true } label: {
                    Image(systemName: "gearshape").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("设置")
            }

            Text("想歇几分钟？").font(RecessStyle.title).accessibilityAddTraits(.isHeader)
            if let notice = model.previewNotice {
                Text(notice).font(.subheadline).foregroundStyle(RecessStyle.muted)
            }
            let durationLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            durationLayout {
                ForEach(RestDraft.durations, id: \.self) { minutes in
                    Choice(title: "\(minutes) 分钟", selected: model.draft.minutes == minutes, large: true) {
                        model.draft.minutes = minutes
                    }
                    .accessibilityIdentifier("home.minutes.\(minutes)")
                }
            }
            conditions

            VStack(alignment: .leading, spacing: 10) {
                Text("现在感觉怎么样？").font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)) {
                    ForEach(RestNeed.allCases, id: \.self) { need in
                        Choice(title: need.title, selected: model.draft.need == need) {
                            model.draft.need = model.draft.need == need ? nil : need
                        }
                    }
                }
            }

            noteField
            #if targetEnvironment(simulator)
            if model.previewMode == .off && model.draft.hasNote {
                ActionButton(title: "用 DeepSeek 整理", symbol: "sparkles", primary: false) {
                    editing = false
                    model.requestDeepSeek()
                }
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.deepseek")
            }
            #endif
            if model.previewMode != .off {
                Label("开发预览 · \(model.previewMode.rawValue)，未联网", systemImage: "testtube.2")
                    .font(.footnote).foregroundStyle(RecessStyle.muted)
            }
        } actions: {
            ActionButton(title: "帮我选个方式", action: model.suggest)
                .disabled(model.draft.minutes == nil)
                .accessibilityIdentifier("home.suggest")
            ActionButton(title: "只计时", symbol: "stopwatch", primary: false) {
                model.start(timerOnly: true)
            }
            .disabled(model.draft.minutes == nil)
            .accessibilityIdentifier("home.timer")
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsView(model: model, reminders: reminders)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { editing = false }
            }
        }
    }

    private var conditions: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Menu {
                Button("不指定") { model.draft.scene = nil }
                ForEach(RestScene.allCases, id: \.self) { scene in
                    Button(scene.title) { model.draft.scene = scene }
                }
            } label: {
                Label(model.draft.scene?.title ?? "选场景", systemImage: "mappin.and.ellipse")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("home.scene")
            Menu {
                Button("不离座") { setMovement(leave: false, walk: false) }
                Button("可以离座") { setMovement(leave: true, walk: false) }
                Button("可以离座，想走走") { setMovement(leave: true, walk: true) }
            } label: {
                Label(model.draft.wantsWalk ? "想走走" : model.draft.canLeave ? "可离座" : "不离座",
                      systemImage: model.draft.canLeave ? "figure.walk" : "chair")
                    .frame(minHeight: 44)
            }
            Menu {
                Button("静音") { setGuide(false) }
                Button("听引导（需耳机）") { setGuide(true) }
                    .disabled(!guideAvailable)
                if !guideAvailable {
                    Text("选 3 或 5 分钟且未填写留言时可用")
                }
            } label: {
                let audible = model.draft.wantsGuide && guideAvailable
                Label(audible ? "听引导" : "静音", systemImage: audible ? "headphones" : "speaker.slash")
                    .frame(minHeight: 44)
            }
            .onChange(of: guideAvailable) { _, available in
                if !available { model.draft.wantsGuide = false }
            }
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var guideAvailable: Bool {
        !model.draft.hasNote && RestPlan.guide.supports(minutes: model.draft.minutes ?? 0)
    }

    private func setMovement(leave: Bool, walk: Bool) {
        model.draft.canLeave = leave
        model.draft.wantsWalk = walk
        model.draft.movementChosen = true
    }

    private func setGuide(_ enabled: Bool) {
        model.draft.wantsGuide = enabled
        model.draft.soundChosen = true
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("给回来时的自己留句话").font(.headline)
                Spacer()
                if model.draft.hasNote {
                    Button("清空") { model.draft.note = "" }.font(.subheadline)
                }
            }
            TextEditor(text: $model.draft.note)
                .focused($editing)
                .padding(9)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 94, idealHeight: 100, maxHeight: 144)
                .background(.white, in: .rect(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15).stroke(RecessStyle.green.opacity(editing ? 1 : 0.2))
                }
                .overlay(alignment: .topLeading) {
                    if model.draft.note.isEmpty {
                        Text("选填，例如「回来核对表格第二列」")
                            .foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal, 14).padding(.vertical, 17)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("本次留言")
                .accessibilityIdentifier("home.note")
            Label(notePrivacy, systemImage: "lock")
                .font(.footnote).foregroundStyle(RecessStyle.muted)
        }
    }

    private var notePrivacy: String {
        #if targetEnvironment(simulator)
        if model.previewMode == .off {
            return "默认在本机处理。使用 DeepSeek 时，每次发送前都需确认。"
        }
        #endif
        return "仅保存在本机，结束本次后清除"
    }
}
