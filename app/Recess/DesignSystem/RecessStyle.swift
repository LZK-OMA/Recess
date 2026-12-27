import SwiftUI

enum RecessStyle {
    static let paper = Color(red: 0.992, green: 0.983, blue: 0.966)
    static let ink = Color(red: 0.05, green: 0.20, blue: 0.12)
    static let green = Color(red: 0.12, green: 0.37, blue: 0.23)
    static let sage = Color(red: 0.91, green: 0.94, blue: 0.86)
    static let bookmark = Color(red: 0.91, green: 0.56, blue: 0.09)
    static let muted = Color(red: 0.32, green: 0.39, blue: 0.34)
    static let inset: CGFloat = 16
    static let title = Font.recessSerif(32)
}

extension Font {
    static func recessSerif(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        // Songti may be an optional system font. Keep the title legible offline.
        if UIFont(name: "STSongti-SC-Bold", size: size) != nil {
            return .custom("STSongti-SC-Bold", size: size, relativeTo: style)
        }
        return .system(style, design: .serif, weight: .bold)
    }
}

/// One text-free illustration shared by all screen sizes. The gradient only
/// softens the painted edges. Controls and labels are native SwiftUI views.
struct WindowScene: View {
    let name: String
    let aspect: CGFloat

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                Image(name)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.10),
                    .init(color: .black, location: 0.89),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct ActionButton: View {
    let title: String
    var symbol: String?
    var primary = true
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(primary ? .title3.bold() : .headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, primary ? 10 : 4)
            .frame(maxWidth: .infinity, minHeight: primary ? 50 : 44)
            .foregroundStyle(primary ? Color.white : RecessStyle.green)
            .background(primary ? RecessStyle.green : Color.clear, in: .rect(cornerRadius: 15))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .opacity(isEnabled ? 1 : 0.47)
    }
}

struct Choice: View {
    let title: String
    let selected: Bool
    var large = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                Text(title).font(large ? .title3.bold() : .subheadline.weight(.medium))
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: large ? 58 : 44)
            .foregroundStyle(selected ? Color.white : RecessStyle.ink)
            .background(selected ? RecessStyle.green : RecessStyle.sage.opacity(0.75),
                        in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Stack controls only when their labels need more than the available width.
struct AdaptiveRow<Content: View>: View {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 4
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content }
            VStack(alignment: alignment, spacing: rowSpacing) { content }
        }
    }
}

/// Scroll when the content exceeds the viewport.
struct RestPage<Content: View, Actions: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                    Spacer(minLength: 0)
                    VStack(spacing: 8) { actions }
                }
                .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 28), alignment: .topLeading)
                .padding(.horizontal, RecessStyle.inset)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        // Clip the viewport, not the scrolling content. The outer reader stays
        // inside the safe area even when ScrollView extends under the status bar.
        .clipped()
    }
}
