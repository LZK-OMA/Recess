import SwiftUI

struct SuggestionView: View {
    let model: RestViewModel
    @State private var correction = ""
    @State private var noteCovered = false
    @FocusState private var editingCorrection: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    #if DEBUG
    @Environment(\.scenePhase) private var phase
    @State private var titleInView = false
    #endif

    private var reason: String {
        if !model.isPreview && model.draft.hasNote { return RestPlan.quiet.reason }
        if !model.matchesHistory && model.isPreview && model.plan == .quiet && !model.conditions.canLeave {
            return "这次留在座位上就能完成，也不会发出声音。"
        }
        return model.planReason
    }

    var body: some View {
        ScrollViewReader { scroll in
            page
                .onChange(of: model.lastSentCorrectionID) {
                    // A fast reply can skip the entire waiting frame. Cancelling
                    // consent, on the other hand, must leave the input intact.
                    correction = ""
                    scroll.scrollTo("confirm.change", anchor: .top)
                }
                .onChange(of: model.preparing) { _, preparing in
                    if !preparing && !model.isPreview {
                        scroll.scrollTo("confirm.change", anchor: .top)
                    }
                }
        }
    }

    private var page: some View {
        RestPage {
            Button(action: model.changeConditions) {
                Label("修改条件", systemImage: "chevron.left").frame(minHeight: 44)
            }
            .accessibilityIdentifier("confirm.change")
            .id("confirm.change")
            if !model.preparing, let minutes = model.conditions.minutes {
                Text("\(minutes) 分钟 · \(model.plan == .walk ? "离座" : "不离座") · \(model.plan == .guide ? "耳机有声" : "静音")")
                    .font(.headline)
                    .foregroundStyle(RecessStyle.green)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RecessStyle.sage, in: .rect(cornerRadius: 14))
            }

            if model.preparing {
                ProgressView(model.usingDeepSeek ? "正在等待 DeepSeek 整理…" : "正在本机模拟整理…")
                    .accessibilityIdentifier("confirm.waiting")
                Button("跳过整理，保留原话", action: model.keepOriginal)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("confirm.skip")
            } else {
                recommendation
            }
            if let notice = model.previewNotice {
                Text(notice).font(.subheadline).foregroundStyle(RecessStyle.muted)
            }
            if model.draft.hasNote {
                if model.isPreview && !model.preparing {
                    correctionControls
                } else if !model.preparing {
                    Text("本地方案，保留原话")
                        .font(.subheadline).foregroundStyle(RecessStyle.muted)
                }
                NoteCard(model: model, text: model.draft.note, preview: true,
                         onCoverChange: { noteCovered = $0 })
            }
        } actions: {
            let direct = model.preparing
            ActionButton(title: direct ? "直接休息（原位静音）" : "开始休息") {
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

    private var recommendation: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.isPreview {
                Text(model.usingDeepSeek ? "DeepSeek 整理 · 请核对" : "本机规则模拟 · 未调用 AI")
                    .font(.subheadline).foregroundStyle(RecessStyle.muted)
            }
            ForEach(model.differences, id: \.self) { text in
                Label(text, systemImage: "info.circle").font(.subheadline)
            }
            Text(model.plan.title)
                .font(RecessStyle.title).accessibilityAddTraits(.isHeader)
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
            if !model.matchesHistory, let quote = model.reasonQuote {
                Text("你提到「\(quote)」").foregroundStyle(RecessStyle.muted)
            }
            Text(reason).font(.title3).lineSpacing(5)
            if model.canSwap {
                Button(action: model.swap) {
                    Label("换一个", systemImage: "arrow.triangle.2.circlepath")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("confirm.swap")
            }
            if model.plan == .view {
                Button("这里看不到远处", action: model.excludeDistantView)
                    .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 8)
    }

    private var correctionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("补充或更正休息条件").font(.headline)
            TextField("例如，只剩一分钟，也不能出去了", text: $correction)
                .textFieldStyle(.roundedBorder)
                .focused($editingCorrection)
                .submitLabel(.done)
                .onSubmit(submitCorrection)
                .accessibilityIdentifier("confirm.correction")
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(model.usingDeepSeek ? "核对后发送" : "更新建议", action: submitCorrection)
                    .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("confirm.update")
                if typeSize < .xxLarge { Spacer() }
                Button("改用本地静休", action: model.keepOriginal)
                    .frame(minHeight: 44)
            }
            .frame(minHeight: 44)
        }
    }

    private func submitCorrection() {
        editingCorrection = false
        model.correct(correction)
        if model.consent == nil { correction = "" }
    }
}
