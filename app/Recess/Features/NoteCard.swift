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
    @State private var originalToggled = false
    @State private var editing: NoteEditTarget?
    @State private var deleting = false

    // nil 表示只保留了原话，空卡表示原话里没有学习任务。
    private var noStudyTask: Bool { !preview && model.returnCard?.isEmpty == true }
    private var hasSummary: Bool { model.returnCard?.isEmpty == false }
    // Show the source while reviewing, then give the confirmed task priority on return.
    private var showingOriginal: Bool { preview ? !originalToggled : originalToggled }
    private var onlyOriginal: Bool { !preview && model.returnCard == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let card = model.returnCard, hasSummary {
                summary(card)
            } else if onlyOriginal || showingOriginal {
                message(text)
                Button("手动整理返回卡") { editing = .card }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("card.edit")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(noStudyTask ? 0 : 18)
        .background(noStudyTask ? Color.clear : RecessStyle.sage.opacity(0.78),
                    in: .rect(cornerRadius: 20))
        .onChange(of: editing) { _, target in
            if target != nil { onCoverChange(true) }
        }
        .onChange(of: deleting) { _, presented in onCoverChange(presented) }
        .sheet(item: $editing, onDismiss: { onCoverChange(false) }) { target in
            NoteEditor(target: target, model: model, original: text)
        }
        .confirmationDialog(hasSummary ? "删除原话和返回卡？" : "删除本次留言？",
                            isPresented: $deleting, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            if hasSummary {
                Label(model.returnCard?.nextAction == nil ? "刚才的进度" : "回来第一步",
                      systemImage: "bookmark.fill")
                    .accessibilityAddTraits(.isHeader)
            } else if onlyOriginal {
                Label("你的留言", systemImage: "bookmark.fill")
            } else {
                originalToggle
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            HStack(spacing: 4) {
                Button { editing = hasSummary ? .card : .original } label: {
                    Image(systemName: "pencil").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(hasSummary ? "编辑返回卡" : "编辑留言")
                .accessibilityIdentifier(hasSummary ? "card.edit" : "note.edit")
                Button { deleting = true } label: {
                    Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("删除留言")
                .accessibilityIdentifier("note.delete")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(RecessStyle.green)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var originalToggle: some View {
        Button { originalToggled.toggle() } label: {
            Label(showingOriginal ? "收起原话" : "查看原话",
                  systemImage: showingOriginal ? "chevron.up" : "chevron.down")
                .frame(minHeight: 44)
        }
        .font(.subheadline.weight(.medium))
        .accessibilityValue(showingOriginal ? "已展开" : "已收起")
        .accessibilityIdentifier("note.original")
    }

    private func message(_ value: String, secondary: Bool = false) -> some View {
        Text(verbatim: value)
            .font(secondary ? .body : (preview ? .headline : .title2.weight(.semibold)))
            .foregroundStyle(secondary ? RecessStyle.muted : RecessStyle.ink)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(4)
            .privacySensitive()
    }

    @ViewBuilder
    private func summary(_ card: ReturnCard) -> some View {
        if let next = card.nextAction { message(next) }
        if let progress = card.progress {
            if card.nextAction != nil {
                Text("刚才的进度")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RecessStyle.green)
                    .accessibilityAddTraits(.isHeader)
            }
            message(progress, secondary: card.nextAction != nil)
        }
        Divider()
        originalToggle
        if showingOriginal {
            message(text, secondary: true)
            Button("编辑原话") { editing = .original }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .accessibilityIdentifier("note.edit")
        }
    }
}

private struct NoteEditor: View {
    private enum Field: String, Hashable { case original, nextAction, progress }

    let target: NoteEditTarget
    let model: RestViewModel
    let original: String
    @State private var value: String
    @State private var nextAction: String
    @State private var progress: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Field?
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 66

    init(target: NoteEditTarget, model: RestViewModel, original: String) {
        self.target = target
        self.model = model
        self.original = original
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
