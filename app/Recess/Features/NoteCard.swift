import Foundation
import SwiftUI

private enum NoteEditTarget: Hashable, Identifiable {
    case original, card
    var id: Self { self }
}

struct NoteCard: View {
    let model: RestViewModel
    let text: String
    var preview = false
    var onCoverChange: (Bool) -> Void = { _ in }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingOriginal = false
    @State private var editing: NoteEditTarget?
    @State private var deleting = false

    // A missing summary keeps the original visible. An empty summary means
    // only rest preferences were found, so don't present a task card.
    private var noStudyTask: Bool { model.returnCard?.isEmpty == true }
    private var hasSummary: Bool { model.returnCard?.isEmpty == false }
    private var title: String {
        guard hasSummary else { return "你的留言" }
        return model.returnCard?.nextAction == nil ? "刚才的进度" : "回来第一步"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: preview ? 0 : 12) {
            header
            if let card = model.returnCard, hasSummary {
                summary(card)
                originalToggle
                if showingOriginal {
                    message(text, secondary: true)
                    HStack {
                        Button("编辑原话") { openEditor(.original) }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("note.edit")
                        if preview {
                            Spacer()
                            deleteButton
                        }
                    }
                }
            } else if !noStudyTask || showingOriginal {
                message(text, secondary: noStudyTask)
                Button("手动整理返回卡") { openEditor(.card) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("card.edit")
            }
            if typeSize.isAccessibilitySize { noteActions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, noStudyTask ? 0 : preview ? 3 : 12)
        .background(noStudyTask ? Color.clear : RecessStyle.sage, in: .rect(cornerRadius: 18))
        .onChange(of: text) { showingOriginal = false }
        .onChange(of: editing) { _, target in
            if target != nil { onCoverChange(true) }
        }
        .onChange(of: deleting) { _, presented in onCoverChange(presented) }
        .sheet(item: $editing, onDismiss: { onCoverChange(false) }) { target in
            NoteEditor(target: target, model: model, original: text) {
                // Keep a hand-edited card beside its source during review.
                if preview { showingOriginal = true }
            }
        }
        .confirmationDialog(hasSummary ? "删除原话和返回卡？" : "删除本次留言？",
                            isPresented: $deleting, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }

    // A late reply must not change the note or its controls underneath
    // the editor or the deletion prompt.
    private func openEditor(_ target: NoteEditTarget) {
        if model.preparing { model.keepOriginal() }
        editing = target
    }

    private var header: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            if noStudyTask {
                originalToggle
            } else {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: "bookmark.fill")
                        .foregroundStyle(RecessStyle.bookmark)
                        .font(preview ? .headline : .title2)
                }
                .font(preview ? .subheadline.bold() : .headline)
                .accessibilityAddTraits(.isHeader)
            }
            if typeSize < .xxLarge { Spacer(minLength: 0) }
            if !typeSize.isAccessibilitySize { noteActions }
        }
        .foregroundStyle(RecessStyle.green)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var noteActions: some View {
        let large = typeSize.isAccessibilitySize
        return HStack(spacing: large ? 20 : 0) {
            Button { openEditor(hasSummary ? .card : .original) } label: {
                actionLabel("编辑", symbol: "pencil")
            }
            .accessibilityLabel(hasSummary ? "编辑返回卡" : "编辑留言")
            .accessibilityIdentifier(hasSummary ? "card.edit" : "note.edit")
            if !preview || !hasSummary { deleteButton }
        }
        .padding(.trailing, large ? 0 : -10)
    }

    private func actionLabel(_ title: String, symbol: String) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                Text(title).font(.body.weight(.medium))
            } else {
                Image(systemName: symbol).font(.title3.weight(.medium))
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    private var deleteButton: some View {
        Button {
            if model.preparing { model.keepOriginal() }
            deleting = true
        } label: {
            actionLabel("删除", symbol: "trash")
        }
        .accessibilityLabel("删除留言")
        .accessibilityIdentifier("note.delete")
    }

    private var originalToggle: some View {
        Button { showingOriginal.toggle() } label: {
            HStack(spacing: 6) {
                Text(showingOriginal ? "收起原话" : "查看原话")
                Image(systemName: showingOriginal ? "chevron.up" : "chevron.right")
                    .font(.footnote.weight(.semibold))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .font(preview ? .subheadline.weight(.semibold) : .body.weight(.semibold))
        .accessibilityValue(showingOriginal ? "已展开" : "已收起")
        .accessibilityIdentifier("note.original")
    }

    private func message(_ value: String, secondary: Bool) -> some View {
        Text(verbatim: value)
            .font(secondary ? (preview ? .subheadline : .body) : .title3.weight(.semibold))
            .foregroundStyle(secondary ? RecessStyle.muted : RecessStyle.ink)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(4)
            .privacySensitive()
    }

    @ViewBuilder
    private func summary(_ card: ReturnCard) -> some View {
        if let primary = card.nextAction ?? card.progress {
            Text(verbatim: primary)
                .font(preview ? .title2.bold() : .recessSerif(32, relativeTo: .largeTitle))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
        }
        if card.nextAction != nil, let progress = card.progress {
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
            layout {
                Text("刚才的进度")
                    .fixedSize(horizontal: typeSize < .xxLarge, vertical: true)
                if typeSize < .xxLarge { Text("·").accessibilityHidden(true) }
                message(progress, secondary: true)
            }
            .font(preview ? .subheadline : .body)
            .foregroundStyle(RecessStyle.muted)
            .padding(.top, preview ? 4 : 0)
        }
    }
}

private struct NoteEditor: View {
    private enum Field: String, Hashable { case original, nextAction, progress }

    let target: NoteEditTarget
    let model: RestViewModel
    let original: String
    let onCardSaved: () -> Void
    @State private var value: String
    @State private var nextAction: String
    @State private var progress: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Field?
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 66

    init(target: NoteEditTarget, model: RestViewModel, original: String, onCardSaved: @escaping () -> Void) {
        self.target = target
        self.model = model
        self.original = original
        self.onCardSaved = onCardSaved
        _value = State(initialValue: original)
        _nextAction = State(initialValue: model.returnCard?.nextAction ?? "")
        _progress = State(initialValue: model.returnCard?.progress ?? "")
    }

    private func cardField(_ field: Field, title: String, text: Binding<String>) -> some View {
        let id = "card.\(field.rawValue)"
        let active = focused == field
        return Section {
            TextEditor(text: text)
                .focused($focused, equals: field)
                .font(.body)
                .frame(height: editorHeight)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text("选填")
                            .foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal, 5).padding(.vertical, 8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(RecessStyle.green, lineWidth: active ? 2 : 0)
                        .padding(-4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .accessibilityLabel(Text(title))
                .accessibilityHint("选填")
                .accessibilityIdentifier(id)
        } header: {
            Text(title)
                .foregroundStyle(active ? RecessStyle.green : RecessStyle.muted)
        } footer: {
            if field == .progress {
                Text("两项都清空后保存，就会恢复显示原话。")
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                if target == .card {
                    Form {
                        cardField(.nextAction, title: "回来第一步", text: $nextAction)
                        cardField(.progress, title: "刚才的进度", text: $progress)
                        Section("原话") { Text(verbatim: original) }
                    }
                    .scrollDismissesKeyboard(.interactively)
                } else {
                    if model.returnCard?.isEmpty == false {
                        Text("修改原话会清除已整理的进度和下一步。")
                            .font(.subheadline).foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal)
                    }
                    TextEditor(text: $value)
                        .focused($focused, equals: .original)
                        .accessibilityLabel("留言内容")
                        .accessibilityIdentifier("note.editor")
                        .padding()
                        .onAppear { focused = .original }
                }
            }
            .privacySensitive()
            .navigationTitle(target == .card ? "编辑返回卡" : "编辑留言")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focused = nil }
                        .accessibilityIdentifier(target == .card ? "card.done" : "note.done")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        // The navigation bar stays visible even if the keyboard
                        // scrolls the focused section's header off screen.
                        .accessibilityIdentifier(target == .card
                            ? "card.cancel.\(focused?.rawValue ?? "idle")" : "note.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if target == .card {
                            model.editCard(ReturnCard(progress: progress, nextAction: nextAction))
                            onCardSaved()
                        } else if value != original {
                            model.editNote(value)
                        }
                        dismiss()
                    }
                    .disabled(target == .original && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier(target == .card ? "card.save" : "note.save")
                }
            }
        }
        .overlay { if phase != .active { RecessStyle.paper.ignoresSafeArea() } }
    }
}
