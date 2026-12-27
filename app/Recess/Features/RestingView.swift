import Foundation
import SwiftUI

struct RestingView: View {
    let model: RestViewModel
    let session: RestSession
    let remindersNotice: String?
    @State private var deleteNote = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var height

    private var compact: Bool { typeSize.isAccessibilitySize || height == .compact }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    options
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        // Read wall time after resuming, including when several
                        // steps elapsed in the background. Never replay a step.
                        let now = Date()
                        let phase = session.phase(at: now)
                        VStack(spacing: 0) {
                            illustration(for: phase, size: geometry.size)
                            stageHeader(phase)
                            if phase.plan == .walk && phase.count > 1 {
                                // The large clock includes the time reserved after returning.
                                Text("整轮剩余时间")
                                    .font(.subheadline)
                                    .foregroundStyle(RecessStyle.muted)
                                    .padding(.top, 8)
                            }
                            countdown(seconds: session.remaining(at: now))
                            if let message = session.instruction(for: phase) {
                                Text(message)
                                    .font(.title3.weight(.medium))
                                    .lineSpacing(5)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 20)
                                    .accessibilityIdentifier("resting.instruction")
                            }
                            if phase.canSkip {
                                Button("跳过这段") {
                                    model.skipStep(phase.index)
                                }
                                .frame(minHeight: 44)
                                .padding(.top, 6)
                                .accessibilityIdentifier("resting.skip")
                            }
                        }
                    }
                    if !session.extended && (session.currentPlan == .guide || session.allowsAmbientSound) {
                        GuideControls(session: session)
                    }
                    if let notice = remindersNotice,
                       notice != "已设置到点提醒", notice != "到点提醒已关闭" {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                    }
                    Spacer(minLength: 22)
                    Button(action: model.finishEarly) {
                        Text("提前结束")
                            .font(.title3.bold())
                            .padding(.vertical, 12)
                            .frame(minHeight: 56)
                            .frame(maxWidth: .infinity)
                            .background(RecessStyle.sage, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: compact ? .infinity : 254)
                    .padding(.horizontal, 16)
                    .padding(.bottom, compact || geometry.size.height < 690 ? 16 : 44)
                    .accessibilityIdentifier("resting.finish")
                }
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                .multilineTextAlignment(.center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .clipped()
        .confirmationDialog(session.card?.isEmpty == false ? "删除原话和返回卡？" : "删除本次留言？",
                            isPresented: $deleteNote, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }

    private var options: some View {
        HStack {
            Spacer()
            if remindersNotice != nil || !session.note.isEmpty {
                Menu {
                    if let notice = remindersNotice {
                        Label(notice, systemImage: "bell")
                            .accessibilityIdentifier("resting.reminder")
                    }
                    if !session.note.isEmpty {
                        Button(role: .destructive) {
                            deleteNote = true
                        } label: {
                            Label("删除本次留言", systemImage: "trash")
                        }
                        .accessibilityIdentifier("resting.delete")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("resting.menu")
                .accessibilityLabel("休息选项")
            }
        }
        .padding(.trailing, 12)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func illustration(for phase: RestPhase, size: CGSize) -> some View {
        if !compact {
            let short = size.height < 690 || phase.plan == .guide
            let art: String = switch phase.plan {
            case .ease: "WindowReturn"
            case .view, .walk: "WindowHome"
            case .guide: "WindowPlan"
            case .quiet, .timer: "WindowRest"
            }
            WindowScene(name: art, aspect: art == "WindowRest" && !short ? 1.38 : 1.55)
                .frame(maxWidth: short ? min(size.width, size.height * 0.5) : size.width)
                .padding(.vertical, short ? 6 : 15)
        }
    }

    private func stageHeader(_ phase: RestPhase) -> some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 7) {
                Image(systemName: phase.plan.symbol).accessibilityHidden(true)
                Text(session.extended ? "再歇 1 分钟" : phase.plan.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("resting.title")
            }
            .font(.title3.bold())
            if phase.count > 1 {
                if !compact { Divider().frame(height: 16) }
                Text("第 \(phase.index + 1) 段，共 \(phase.count) 段")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RecessStyle.muted)
                    .accessibilityIdentifier("resting.stage")
            }
        }
        .padding(.horizontal, 18)
    }

    private func countdown(seconds: Int) -> some View {
        Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
            .font(.system(size: 124, weight: .light))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.42)
            .padding(.horizontal, 30)
            .padding(.vertical, compact ? 5 : 10)
            .accessibilityLabel("剩余 \(seconds / 60) 分 \(seconds % 60) 秒")
            .accessibilityIdentifier("resting.countdown")
    }
}
