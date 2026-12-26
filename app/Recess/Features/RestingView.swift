import Foundation
import SwiftUI

struct RestingView: View {
    let model: RestViewModel
    let session: RestSession
    let remindersNotice: String?
    @State private var deleteNote = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var compact: Bool { typeSize.isAccessibilitySize || height == .compact }

    var body: some View {
        RestPage {
            VStack(spacing: 20) {
                Text(session.extended ? "再歇 1 分钟" : session.currentPlan.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(RecessStyle.green)
                    .accessibilityAddTraits(.isHeader)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    countdown(seconds: session.remaining(at: Date()))
                }
                Text(session.currentPlan.guidance)
                    .font(.title3)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                if let notice = remindersNotice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(RecessStyle.muted)
                        .accessibilityIdentifier("resting.reminder")
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, compact ? 4 : 28)

            if session.currentPlan == .guide {
                GuideControls(session: session)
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
        .confirmationDialog(session.card?.isEmpty == false ? "删除原话和返回卡？" : "删除本次留言？",
                            isPresented: $deleteNote, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func countdown(seconds: Int) -> some View {
        let digits = Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
            .font(.system(size: 102, weight: .light, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .accessibilityLabel("剩余 \(seconds / 60) 分 \(seconds % 60) 秒")
            .accessibilityIdentifier("resting.countdown")
        if compact {
            digits
        } else {
            // The ring only reflects the clock. Each extension is its own 60-second segment.
            let total = session.extended ? 60 : session.minutes * 60
            let remaining = min(1, CGFloat(seconds) / CGFloat(total))
            ZStack {
                Circle().stroke(RecessStyle.sage, lineWidth: 8)
                    .accessibilityHidden(true)
                if !reduceMotion {
                    Circle()
                        .trim(from: 0, to: remaining)
                        .stroke(RecessStyle.green, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .accessibilityHidden(true)
                }
                digits.padding(.horizontal, 28)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: session.currentPlan == .guide ? 270 : 326)
            .padding(4)
        }
    }
}
