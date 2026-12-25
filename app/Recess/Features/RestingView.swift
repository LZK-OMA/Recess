import Foundation
import SwiftUI

struct RestingView: View {
    let model: RestViewModel
    let session: RestSession
    let remindersNotice: String?
    @State private var deleteNote = false

    var body: some View {
        RestPage {
            VStack(spacing: 26) {
                Text(session.extended ? "再歇 1 分钟" : session.currentPlan.title)
                    .font(.headline)
                    .foregroundStyle(RecessStyle.green)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let seconds = session.remaining(at: Date())
                    Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        .font(.system(size: 102, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.48)
                        .accessibilityLabel("剩余 \(seconds / 60) 分 \(seconds % 60) 秒")
                        .accessibilityIdentifier("resting.countdown")
                }
                Text(session.currentPlan.guidance)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 100)

            if session.currentPlan == .guide {
                GuideControls(session: session)
            }
            if let notice = remindersNotice {
                Text(notice).font(.footnote).foregroundStyle(RecessStyle.muted)
            }
        } actions: {
            ActionButton(title: "提前结束", action: model.finishEarly)
                .accessibilityIdentifier("resting.finish")
            if !session.note.isEmpty {
                Button("删除本次留言") { deleteNote = true }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("resting.delete")
            }
        }
        .confirmationDialog("删除本次留言？", isPresented: $deleteNote, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }
}
