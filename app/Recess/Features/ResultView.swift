import SwiftUI

struct ResultView: View {
    let model: RestViewModel
    let session: RestSession

    // An explicitly empty summary means there is no study task. A missing
    // summary with a note still has the user's own words to show.
    private var noTask: Bool { session.note.isEmpty || session.card?.isEmpty == true }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    illustration
                    if noTask {
                        Text("准备好继续学习了吗？")
                            .font(.recessSerif(28))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 14)
                    }
                    if !session.note.isEmpty {
                        NoteCard(model: model, text: session.note)
                            .padding(.horizontal, 10)
                    }
                    feedback
                        .padding(.top, session.note.isEmpty ? 32 : 20)
                        .padding(.horizontal, 15)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .clipped()

            // Keep the clearing notice and all three choices together, even
            // when expanding a long note makes the rest of the page scroll.
            actions
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 4)
        }
    }

    private var illustration: some View {
        WindowScene(name: "WindowReturn", aspect: session.note.isEmpty ? 1.55 : 1.75)
            .overlay {
                GeometryReader { proxy in
                    Text(session.latestEndedEarly == false ? "休息时间到了" : "休息已结束")
                        .font(.recessSerif(28, relativeTo: .title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("result.title")
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .frame(width: proxy.size.width * 0.43, alignment: .leading)
                        .padding(.leading, 20)
                        .frame(height: proxy.size.height * 0.58)
                        .background {
                            RadialGradient(colors: [RecessStyle.paper.opacity(0.68), .clear],
                                           center: .center, startRadius: 5, endRadius: proxy.size.width * 0.27)
                        }
                }
            }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 16) {
            AdaptiveRow(rowSpacing: 6) {
                Text("休息后感觉怎么样？")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("选填").font(.subheadline).foregroundStyle(RecessStyle.muted)
                    .accessibilityLabel("选填，跳过也可以")
            }
            .padding(.horizontal, 3)

            AdaptiveRow(rowSpacing: 6) {
                ForEach(Energy.allCases, id: \.self) { value in
                    feedbackButton(value)
                }
            }
        }
    }

    private func feedbackButton(_ value: Energy) -> some View {
        let selected = session.feedback == value
        return Button { model.rate(value) } label: {
            VStack(spacing: 9) {
                EnergyFace(energy: value)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                Text(value.title).font(.headline)
            }
            .foregroundStyle(RecessStyle.green)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(selected ? RecessStyle.sage : .clear, in: .rect(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .stroke(RecessStyle.green.opacity(selected ? 1 : 0.5), lineWidth: selected ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(RecessStyle.green)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? "再点一次取消" : "记录这次休息的感受")
        .accessibilityIdentifier("result.feedback.\(value.rawValue)")
    }

    private var actions: some View {
        VStack(spacing: 4) {
            if !session.note.isEmpty {
                Text(session.card?.isEmpty == false
                     ? "选择「继续学习」或「今天就到这里」后，本次留言和学习记录将被清除。"
                     : "选择「继续学习」或「今天就到这里」后，本次留言将被清除。")
                    .font(.footnote)
                    .foregroundStyle(RecessStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("result.leaveNotice")
            }
            ActionButton(title: "继续学习", action: model.leave)
                .accessibilityIdentifier("result.resume")
            let extend = ActionButton(title: "再休息 1 分钟", symbol: "timer", primary: false, action: model.extend)
                .accessibilityIdentifier("result.extend")
            let done = ActionButton(title: "今天就到这里", primary: false, action: model.leave)
                .accessibilityIdentifier("result.done")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    extend
                    Rectangle().fill(RecessStyle.green.opacity(0.35)).frame(width: 1, height: 22)
                        .accessibilityHidden(true)
                    done
                }
                VStack(spacing: 6) {
                    extend
                    done
                }
            }
        }
    }
}

/// One outline for all three responses. Eye and mouth shapes also differentiate
/// the options when no tint or selection mark is visible.
private struct EnergyFace: Shape {
    let energy: Energy

    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var face = Path()
        face.addEllipse(in: rect.insetBy(dx: 1, dy: 1))
        for x: CGFloat in [0.32, 0.68] {
            switch energy {
            case .same:
                face.addEllipse(in: CGRect(origin: point(x - 0.025, 0.38), size: CGSize(width: 1.6, height: 1.6)))
            case .better, .worse:
                face.move(to: point(x - 0.08, 0.44))
                face.addQuadCurve(to: point(x + 0.08, 0.44),
                                  control: point(x, energy == .better ? 0.31 : 0.55))
            }
        }
        face.move(to: point(0.37, 0.68))
        let curve: CGFloat = energy == .same ? 0.68 : energy == .better ? 0.82 : 0.56
        face.addQuadCurve(to: point(0.63, 0.68), control: point(0.5, curve))
        return face
    }
}
