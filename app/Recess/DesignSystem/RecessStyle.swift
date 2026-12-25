import SwiftUI

enum RecessStyle {
    static let paper = Color(red: 0.976, green: 0.974, blue: 0.950)
    static let ink = Color(red: 0.10, green: 0.21, blue: 0.16)
    static let green = Color(red: 0.16, green: 0.37, blue: 0.26)
    static let sage = Color(red: 0.88, green: 0.92, blue: 0.84)
    static let muted = Color(red: 0.32, green: 0.39, blue: 0.34)
    static let inset: CGFloat = 20
    static let title = Font.system(.largeTitle, design: .serif, weight: .bold)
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
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: primary ? 54 : 44)
            .foregroundStyle(primary ? Color.white : RecessStyle.green)
            .background(primary ? RecessStyle.green : Color.clear, in: .rect(cornerRadius: 17))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

/// Scroll for large text or a short screen. Keep the next action near the thumb.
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
