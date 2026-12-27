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
    @State private var showingOriginal = false
    @State private var editing: NoteEditTarget?
    @State private var deleting = false

    // A missing summary keeps the original visible. An empty summary means
    // only rest preferences were found, so don't present a task card.
    private var noStudyTask: Bool { model.returnCard?.isEmpty == true }
    private var hasSummary: Bool { model.returnCard?.isEmpty == false }
    private var title: String {
        guard hasSummary else { return "你的留言" }
        return model.returnCard?.nextAction == nil ? "已有进度" : "下一步"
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
                        Button("编辑留言") { openEditor(.original) }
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
                Button("手动记录学习进度") { openEditor(.card) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("card.edit")
            }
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
        .confirmationDialog(hasSummary ? "删除本次留言和学习记录？" : "删除本次留言？",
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
        AdaptiveRow(spacing: 4) {
            Group {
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            noteActions
        }
        .foregroundStyle(RecessStyle.green)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var noteActions: some View {
        HStack(spacing: 0) {
            Button { openEditor(hasSummary ? .card : .original) } label: {
                actionIcon("pencil")
            }
            .accessibilityLabel(hasSummary ? "编辑学习记录" : "编辑留言")
            .accessibilityIdentifier(hasSummary ? "card.edit" : "note.edit")
            if !preview || !hasSummary { deleteButton }
        }
        .padding(.trailing, -10)
    }

    private func actionIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title3.weight(.medium))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private var deleteButton: some View {
        Button {
            if model.preparing { model.keepOriginal() }
            deleting = true
        } label: {
            actionIcon("trash")
        }
        .accessibilityLabel("删除留言")
        .accessibilityIdentifier("note.delete")
    }

    private var originalToggle: some View {
        Button { showingOriginal.toggle() } label: {
            HStack(spacing: 6) {
                Text(showingOriginal ? "收起留言" : "查看留言")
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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("已有进度")
                    Text("·").accessibilityHidden(true)
                    message(progress, secondary: true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("已有进度")
                    message(progress, secondary: true)
                }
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
    @State private var saveError: String?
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
                Text("清空两项并保存后，将只显示原始留言。")
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                if let saveError {
                    Text(saveError)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                        .accessibilityIdentifier("note.saveError")
                }
                if target == .card {
                    Form {
                        cardField(.nextAction, title: "休息后先做什么？", text: $nextAction)
                        cardField(.progress, title: "刚才做到哪了？", text: $progress)
                        Section("原始留言") { Text(verbatim: original) }
                    }
                    .scrollDismissesKeyboard(.interactively)
                } else {
                    if model.returnCard?.isEmpty == false {
                        Text("修改留言后，已整理的学习记录将被清除。")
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
            .navigationTitle(target == .card ? "编辑学习记录" : "编辑留言")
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
                        let saved = target == .card
                            ? model.editCard(ReturnCard(progress: progress, nextAction: nextAction))
                            : value == original || model.editNote(value)
                        guard saved else {
                            // Keep the editor's draft and show the error in this sheet.
                            saveError = model.errorMessage ?? "本次记录已失效，无法保存。"
                            model.errorMessage = nil
                            return
                        }
                        if target == .card { onCardSaved() }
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
