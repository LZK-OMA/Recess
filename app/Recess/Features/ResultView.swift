import SwiftUI

struct ResultView: View {
    let model: RestViewModel
    let session: RestSession
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RestPage {
            Text("休息结束了").font(RecessStyle.title).accessibilityAddTraits(.isHeader)
                .padding(.top, 26)
            if session.note.isEmpty || session.card?.isEmpty == true {
                Text("现在想接着学吗？").font(.title2.weight(.medium)).padding(.vertical, 16)
            }
            if !session.note.isEmpty {
                NoteCard(model: model, text: session.note)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("这次休息感觉怎么样？").font(.headline)
                Text("选填，跳过也可以").font(.subheadline).foregroundStyle(RecessStyle.muted)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    ForEach(Energy.allCases, id: \.self) { value in
                        Choice(title: value.title, selected: session.feedback == value) {
                            model.rate(value)
                        }
                    }
                }
            }
            .padding(.top, 8)
        } actions: {
            ActionButton(title: "接着学", action: model.leave)
                .accessibilityIdentifier("result.resume")
            ActionButton(title: "再歇 1 分钟", symbol: "plus.circle", primary: false, action: model.extend)
                .accessibilityIdentifier("result.extend")
            ActionButton(title: "今天先到这", primary: false, action: model.leave)
                .accessibilityIdentifier("result.done")
        }
    }
}
