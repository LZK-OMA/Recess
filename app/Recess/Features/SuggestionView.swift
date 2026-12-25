import SwiftUI

struct SuggestionView: View {
    let model: RestViewModel

    private var reason: String {
        if model.matchesHistory, let scene = model.draft.scene {
            return "上次在\(scene.title)\(model.plan.title)后，你选了「恢复了些」。"
        }
        return model.plan.reason
    }

    var body: some View {
        RestPage {
            Button(action: model.changeConditions) {
                Label("修改条件", systemImage: "chevron.left").frame(minHeight: 44)
            }
            .accessibilityIdentifier("confirm.change")
            if let minutes = model.draft.minutes {
                Text("\(minutes) 分钟 · \(model.plan == .walk ? "离座" : "不离座") · \(model.plan == .guide ? "耳机有声" : "静音")")
                    .font(.headline)
                    .foregroundStyle(RecessStyle.green)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RecessStyle.sage, in: .rect(cornerRadius: 14))
            }

            VStack(alignment: .leading, spacing: 14) {
                Text(model.plan.title)
                    .font(RecessStyle.title).accessibilityAddTraits(.isHeader)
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

            if model.draft.hasNote {
                Text("本地方案，保留原话")
                    .font(.subheadline).foregroundStyle(RecessStyle.muted)
                NoteCard(model: model, text: model.draft.note, preview: true)
            }
        } actions: {
            ActionButton(title: "开始休息") { model.start() }
                .accessibilityIdentifier("confirm.start")
            ActionButton(title: "只计时", symbol: "stopwatch", primary: false) {
                model.start(timerOnly: true)
            }
            .accessibilityIdentifier("confirm.timer")
        }
    }
}
