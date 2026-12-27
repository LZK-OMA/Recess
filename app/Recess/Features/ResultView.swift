import SwiftUI

struct ResultView: View {
    let model: RestViewModel
    let session: RestSession
    @Environment(\.dynamicTypeSize) private var typeSize

    // An explicitly empty summary means there is no study task. A missing
    // summary with a note still has the user's own words to show.
    private var noTask: Bool { session.note.isEmpty || session.card?.isEmpty == true }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    illustration
                    if noTask {
                        Text("现在想接着学吗？")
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
                        .padding(.top, 32)
                        .padding(.horizontal, 15)
                    Spacer(minLength: 24)
                    actions
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                }
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .clipped()
    }

    private var illustration: some View {
        let title = Text("休息结束了")
            .font(.recessSerif(32, relativeTo: .largeTitle))
            .accessibilityAddTraits(.isHeader)
        return VStack(alignment: .leading, spacing: 8) {
            if typeSize >= .xxLarge {
                title.padding(.horizontal, 20)
                WindowScene(name: "WindowReturn", aspect: 1.55)
            } else {
                ZStack(alignment: .topLeading) {
                    WindowScene(name: "WindowReturn", aspect: 1.55)
                    GeometryReader { proxy in
                        title
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: proxy.size.width * 0.43, alignment: .leading)
                            .padding(.leading, 20)
                            .frame(height: proxy.size.height * 0.58)
                            .background {
                                RadialGradient(colors: [RecessStyle.paper.opacity(0.68), .clear],
                                               center: .center, startRadius: 5, endRadius: proxy.size.width * 0.27)
                            }
                    }
                    .aspectRatio(1.55, contentMode: .fit)
                }
            }
        }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text("这次休息感觉怎么样？")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                if typeSize < .xxLarge { Spacer(minLength: 0) }
                Text("选填").font(.subheadline).foregroundStyle(RecessStyle.muted)
                    .accessibilityLabel("选填，跳过也可以")
            }
            .padding(.horizontal, 3)

            layout {
                ForEach(Energy.allCases, id: \.self) { value in
                    feedbackButton(value)
                }
            }
        }
    }

    private func feedbackButton(_ value: Energy) -> some View {
        let selected = session.feedback == value
        let layout = typeSize >= .xxLarge
            ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 9))
        return Button { model.rate(value) } label: {
            layout {
                EnergyFace(energy: value)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                Text(value.title).font(.headline)
            }
            .foregroundStyle(RecessStyle.green)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: typeSize >= .xxLarge ? 60 : 96)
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
            ActionButton(title: "接着学", action: model.leave)
                .accessibilityIdentifier("result.resume")
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ActionButton(title: "再歇 1 分钟", symbol: "timer", primary: false, action: model.extend)
                    .accessibilityIdentifier("result.extend")
                if typeSize < .xxLarge {
                    Rectangle().fill(RecessStyle.green.opacity(0.35)).frame(width: 1, height: 22)
                        .accessibilityHidden(true)
                }
                ActionButton(title: "今天先到这", primary: false, action: model.leave)
                    .accessibilityIdentifier("result.done")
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
