import SwiftUI

struct ResultView: View {
    let model: RestViewModel
    let session: RestSession
    @Environment(\.dynamicTypeSize) private var typeSize

    // An explicitly empty summary means there is no study task. A missing
    // summary with a note still has the user's own words to show.
    private var noTask: Bool { session.note.isEmpty || session.card?.isEmpty == true }

    var body: some View {
        RestPage {
            Label("休息结束了", systemImage: "checkmark.circle")
                .font(.headline)
                .foregroundStyle(RecessStyle.green)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, typeSize.isAccessibilitySize ? 0 : 20)
            if noTask {
                Text("现在想接着学吗？")
                    .font(RecessStyle.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 12)
            }
            if !session.note.isEmpty {
                NoteCard(model: model, text: session.note)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("这次休息感觉怎么样？").font(.headline).accessibilityAddTraits(.isHeader)
                Text("选填，跳过也可以").font(.subheadline).foregroundStyle(RecessStyle.muted)
                let layout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    ForEach(Energy.allCases, id: \.self) { value in
                        Choice(title: value.title, selected: session.feedback == value) {
                            model.rate(value)
                        }
                        .accessibilityIdentifier("result.feedback.\(value.rawValue)")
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
