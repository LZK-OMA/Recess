import SwiftUI

/// Show the exact request snapshot associated with this one-time decision.
struct DeepSeekConsentView: View {
    let consent: DeepSeekConsent
    let model: RestViewModel
    @State private var keyReady = false
    @State private var checkingKey = true
    @State private var keyUnavailable = false
    @State private var importing = false
    @Environment(\.scenePhase) private var phase

    private var draft: RestDraft { consent.request.draft }
    private var durationTitle: String { consent.request.correction == nil ? "时长" : "原定时长" }
    private var durationValue: String { draft.minutes.map { "\($0) 分钟" } ?? "未指定" }

    private var title: String {
        if consent.requiresReselection { return "请重新选择时长" }
        #if DEBUG && RECESS_FIXTURE
        return "发送给本机模拟服务？"
        #else
        return "发送给同济 AI 平台？"
        #endif
    }

    private var movement: String {
        guard draft.movementChosen || draft.canLeave else { return "未指定" }
        guard draft.canLeave else { return "不离座" }
        return draft.wantsWalk ? "想走走" : "可离座"
    }

    private var sound: String {
        guard draft.soundChosen || draft.wantsGuide else { return "未指定" }
        return draft.wantsGuide ? "语音引导（需耳机）" : "静音"
    }

    var body: some View {
        NavigationStack {
            RestPage {
                if consent.requiresReselection {
                    Text("请选择 1～30 分钟，按整分钟计。这次调整不会发送。重选时会保留已确认的限制和学习记录。")
                } else {
                    #if DEBUG && RECESS_FIXTURE
                    Text("本机模拟服务 · 127.0.0.1:18787 · 仅用虚构样本")
                        .accessibilityIdentifier("consent.fixture")
                    #else
                    Text("使用同济大学人工智能服务平台的 DeepSeek 模型（agi.tongji.edu.cn）。发送前请删去姓名、学号等个人信息。")
                        .fixedSize(horizontal: false, vertical: true)
                    if TongjiKey.usesProjectFile {
                        ProjectKeyStatus(showReady: false, ready: $keyReady)
                    } else if !keyReady {
                        if checkingKey {
                            ProgressView("正在检查密钥…")
                        } else if keyUnavailable {
                            Text("暂时无法读取钥匙串，请解锁设备后重试。")
                        } else {
                            Text("首次使用请导入只含一行同济 API Key 的 api.md。密钥会保存在本机钥匙串中，导入后仍需确认发送。")
                                .font(.subheadline)
                                .accessibilityIdentifier("consent.needsKey")
                            AIKeyImportButton(title: "导入 api.md", onBusyChange: { importing = $0 }) {
                                keyReady = true
                            }
                        }
                    }
                    #endif
                }

                VStack(alignment: .leading, spacing: 12) {
                    message("原始留言", draft.note)
                    if let correction = consent.request.correction {
                        message("本次调整", correction)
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
                            Text("你提到了 \(mentioned) 分钟，本次按你选择的 \(minutes) 分钟安排。").font(.subheadline)
                        } else if model.draft.usesDefaultDuration && model.draft.minutes != minutes {
                            Text("已根据留言选好 \(minutes) 分钟，请确认。").font(.subheadline)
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
                    Text("你选的「\(names.joined(separator: "、"))」只在本机使用，不会作为选项发送。")
                        .font(.subheadline).accessibilityIdentifier("consent.localFeelings")
                }
                Text("不会发送你的反馈和手动填写的学习记录。删除本机留言不会撤回已发送的内容。接收平台会按其政策处理这些数据。")
                    .font(.subheadline)
                    .foregroundStyle(RecessStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } actions: {
                if consent.requiresReselection {
                    ActionButton(title: "重新选择时长", primary: false) { model.stayLocal(consent.id) }
                        .accessibilityIdentifier("consent.reselect")
                } else {
                    ActionButton(title: "仅发送这一次", symbol: "paperplane") {
                        model.sendOnce(consent.id)
                    }
                    #if !RECESS_FIXTURE
                    .disabled(!keyReady || importing)
                    #endif
                    .accessibilityIdentifier("consent.send")
                    ActionButton(title: "不发送，使用本机方案", primary: false) {
                        model.stayLocal(consent.id)
                    }
                    .disabled(importing)
                    .accessibilityIdentifier("consent.local")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: model.dismissConsent)
                        .disabled(importing)
                        .accessibilityIdentifier("consent.cancel")
                }
            }
        }
        .foregroundStyle(RecessStyle.ink)
        .tint(RecessStyle.green)
        .interactiveDismissDisabled(importing)
        #if !RECESS_FIXTURE
        .task {
            guard !consent.requiresReselection, !TongjiKey.usesProjectFile else { return }
            do {
                keyReady = try await Task.detached { try TongjiKey.hasKey() }.value
            } catch {
                keyUnavailable = true
            }
            checkingKey = false
        }
        #endif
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
