import SwiftUI

struct SettingsView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("到点提醒", isOn: Binding(
                        get: { reminders.enabled },
                        set: { value in Task { await reminders.setEnabled(value) } }
                    ))
                    .disabled(reminders.requesting)
                } footer: {
                    Text(reminders.notice ?? "开启后，锁屏时仅提醒「休息时间到了」。不播放声音，不展示留言。")
                }

                Section {
                    Toggle("根据以往反馈推荐", isOn: Binding(
                        get: { model.personalized },
                        set: model.setPersonalization
                    ))
                    .accessibilityIdentifier("settings.personalization")
                    if model.personalized {
                        Text("单项 \(model.historyCount) 条，组合 \(model.combinationHistoryCount) 条")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.historyBreakdown")
                        Button("清空历史（\(model.totalHistoryCount) 条）", role: .destructive) {
                            confirmClear = true
                        }
                        .disabled(model.totalHistoryCount == 0)
                        .accessibilityIdentifier("settings.clearHistory")
                    }
                } footer: {
                    Text("按场景、感受和计划时长匹配，单项和组合各在本机保留最近三条反馈。组合支持多选感受，会标记跳过、提前结束和延长。只有完整结束并选了「恢复了些」的组合，才会整套推荐。关闭即清空。")
                }

                #if DEBUG
                Section {
                    Picker("留言整理", selection: $model.previewMode) {
                        ForEach(PreviewMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .accessibilityIdentifier("settings.preview")
                } header: {
                    Text("开发预览")
                } footer: {
                    Text("用本机规则模拟整理、改口和异常处理，不调用 AI。重启后恢复「仅保留原话」。")
                }
                #endif

                Section("本机使用") {
                    Text("「给自己留句话」只作本机便签，不改变休息方式。可以在确认页或结束页手动整理。")
                    #if targetEnvironment(simulator)
                    Text("点「让 AI 帮我选」后可输入情况。只有核对并确认本次发送后，才会通过 Mac 本地代理提交。历史反馈和手改卡片不发送。")
                    #endif
                    Text("选择「接着学」或「今天先到这」会清除本机的本次留言。未做选择时，最后一段休息结束 24 小时后失效。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
            .confirmationDialog("清空已保存的反馈？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空历史", role: .destructive, action: model.clearHistory)
                Button("取消", role: .cancel) {}
            }
        }
    }
}
