import SwiftUI

/// Show the exact request snapshot associated with this one-time decision.
struct DeepSeekConsentView: View {
    let consent: DeepSeekConsent
    let model: RestViewModel
    @Environment(\.scenePhase) private var phase

    private var draft: RestDraft { consent.request.draft }
    private var durationTitle: String { consent.request.correction == nil ? "时长" : "改口前时长" }
    private var durationValue: String { draft.minutes.map { "\($0) 分钟" } ?? "未指定" }

    private var movement: String {
        guard draft.movementChosen || draft.canLeave else { return "未指定" }
        guard draft.canLeave else { return "不离座" }
        return draft.wantsWalk ? "想走走" : "可离座"
    }

    private var sound: String {
        guard draft.soundChosen || draft.wantsGuide else { return "未指定" }
        return draft.wantsGuide ? "听引导" : "静音"
    }

    var body: some View {
        NavigationStack {
            RestPage {
                if consent.requiresReselection {
                    Text("休息时长需要是 1～30 分钟的整数。本次改口不会发送，重新选择时会保留更严格的条件和手改卡。")
                } else {
                    #if DEBUG && RECESS_FIXTURE
                    Text("本机模拟服务 · 127.0.0.1:18787 · 仅用虚构样本")
                        .accessibilityIdentifier("consent.fixture")
                    #else
                    Text("Mac 代理默认通过同济大学人工智能服务平台调用 DeepSeek，也可手动配置为直连官方。请先在 Mac 终端核对接收平台，移除姓名、学号等隐私信息。")
                        .fixedSize(horizontal: false, vertical: true)
                    #endif
                }

                VStack(alignment: .leading, spacing: 12) {
                    message("原话", draft.note)
                    if let correction = consent.request.correction {
                        message("本次改口", correction)
                    }
                    Divider()
                    LabeledContent(durationTitle, value: durationValue)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(durationTitle)，\(durationValue)")
                        .accessibilityIdentifier("consent.duration")
                    if !consent.requiresReselection, let mentioned = consent.mentionedMinutes, let minutes = draft.minutes {
                        if consent.request.correction != nil {
                            Text("这次改为 \(mentioned) 分钟，确认后重新安排。").font(.subheadline)
                                .accessibilityIdentifier("consent.correctedDuration")
                        } else if mentioned != minutes {
                            Text("原话提到 \(mentioned) 分钟，保留手选的 \(minutes) 分钟。").font(.subheadline)
                        } else if model.draft.usesDefaultDuration && model.draft.minutes != minutes {
                            Text("已按原话预填 \(minutes) 分钟，请核对。").font(.subheadline)
                        }
                    }
                    LabeledContent("场景", value: draft.scene?.title ?? "未指定")
                    LabeledContent("状态", value: draft.contextNeed?.title ?? "未指定")
                    LabeledContent("离座", value: movement)
                    LabeledContent("声音", value: sound)
                }
                .padding(16)
                .background(RecessStyle.sage.opacity(0.65), in: .rect(cornerRadius: 18))

                if draft.localOnlyFeelings {
                    let names = RestFeeling.allCases.filter { draft.feelings.contains($0) }.map(\.title)
                    Text("「\(names.joined(separator: "、"))」仅在本机使用，不发送感受选项。")
                        .font(.subheadline).accessibilityIdentifier("consent.localFeelings")
                }
                Text("不会发送本机反馈或手动整理的返回卡。清除本机留言不会删除已经发送的数据，服务方的保留方式取决于其政策。")
                    .font(.subheadline)
                    .foregroundStyle(RecessStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } actions: {
                if consent.requiresReselection {
                    ActionButton(title: "保留限制，重新选时长", primary: false) { model.stayLocal(consent.id) }
                        .accessibilityIdentifier("consent.reselect")
                } else {
                    ActionButton(title: "仅本次发送", symbol: "paperplane") {
                        model.sendOnce(consent.id)
                    }
                    .accessibilityIdentifier("consent.send")
                    ActionButton(title: "仅在本机使用", primary: false) {
                        model.stayLocal(consent.id)
                    }
                    .accessibilityIdentifier("consent.local")
                }
            }
            .navigationTitle(consent.requiresReselection ? "确认本机更改" : "用 DeepSeek 整理？")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: model.dismissConsent)
                        .accessibilityIdentifier("consent.cancel")
                }
            }
        }
        .foregroundStyle(RecessStyle.ink)
        .tint(RecessStyle.green)
        .overlay { if phase != .active { RecessStyle.paper.ignoresSafeArea() } }
    }

    private func message(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
        }
    }
}
