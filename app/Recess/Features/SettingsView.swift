import SwiftUI

struct SettingsView: View {
    @Bindable var model: RestViewModel
    let reminders: BreakReminders
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var projectKeyReady = false
    @State private var changingKey = false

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
                    Text("根据你之前的休息体验，在相似情况下优先推荐适合你的休息方式。反馈仅保存在本机，关闭后将清空历史记录。")
                }

                if TongjiKey.usesProjectFile && !TongjiKey.isolated {
                    Section {
                        ProjectKeyStatus(ready: $projectKeyReady)
                    } header: {
                        Text("同济 AI 平台")
                    } footer: {
                        Text("模拟器每次发送前都会读取项目根目录的 api.md。保存后即可生效，无需重新编译。")
                    }
                } else if !TongjiKey.isolated {
                    AIKeySettings(busy: $changingKey)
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
                    Text("模拟生成建议、调整方案和处理异常，不调用 AI。重启后恢复「关闭模拟」。")
                }
                #endif

                Section("本机使用") {
                    Text("「给自己留句话」只在本机保存便签，不影响休息安排。你可以在确认方案时或休息结束后手动记录学习进度。")
                    Text("点「让 AI 帮我选」后可以描述你的情况。只有点「仅发送这一次」才会发送。你的反馈和手动填写的学习记录不会发送。")
                    Text("选择「继续学习」或「今天就到这里」会清除本次留言和学习记录。如果没有选择，它们会在休息结束 24 小时后失效。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .disabled(changingKey)
                        .accessibilityIdentifier("settings.done")
                }
            }
            .confirmationDialog("清空已保存的反馈？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空历史", role: .destructive, action: model.clearHistory)
                Button("取消", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(changingKey)
    }
}
