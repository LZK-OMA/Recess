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
    @State private var expanded = true
    @State private var showingOriginal = false
    @State private var editing: NoteEditTarget?
    @State private var deleting = false

    // nil 表示只保留了原话，空卡表示原话里没有学习任务。
    private var noStudyTask: Bool { !preview && model.returnCard?.isEmpty == true }
    private var hasSummary: Bool { model.returnCard?.isEmpty == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                if preview {
                    Button { expanded.toggle() } label: {
                        Label("回来时提醒我", systemImage: expanded ? "chevron.up" : "chevron.down")
                            .frame(minHeight: 44)
                    }
                    .accessibilityValue(expanded ? "已展开" : "已收起")
                } else if noStudyTask {
                    originalToggle
                } else if hasSummary {
                    Label(model.returnCard?.nextAction == nil ? "休息前的进度" : "回来先做",
                          systemImage: "bookmark.fill")
                } else {
                    Label("你的留言", systemImage: "bookmark.fill")
                }
                Spacer()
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
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(RecessStyle.green)
            .fixedSize(horizontal: false, vertical: true)
            if expanded {
                if let card = model.returnCard, hasSummary {
                    summary(card)
                } else if !noStudyTask || showingOriginal {
                    message(text)
                    Button("手动整理返回卡") { editing = .card }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("card.edit")
                }
            }
        }
        .padding(18)
        .background(RecessStyle.sage.opacity(0.78), in: .rect(cornerRadius: 20))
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

    private var originalToggle: some View {
        Button { showingOriginal.toggle() } label: {
            Label(showingOriginal ? "收起原话" : "查看原话",
                  systemImage: showingOriginal ? "chevron.up" : "chevron.down")
                .frame(minHeight: 44)
        }
        .font(.subheadline.weight(.medium))
        .accessibilityIdentifier("note.original")
    }

    private func message(_ value: String, secondary: Bool = false) -> some View {
        Text(verbatim: value)
            .font(secondary ? .subheadline : (preview ? .body : .title2.weight(.semibold)))
            .foregroundStyle(secondary ? RecessStyle.muted : RecessStyle.ink)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(4)
            .privacySensitive()
    }

    @ViewBuilder
    private func summary(_ card: ReturnCard) -> some View {
        if let next = card.nextAction { message(next) }
        if let progress = card.progress { message(progress, secondary: card.nextAction != nil) }
        if !preview { originalToggle }
        if preview || showingOriginal {
            Divider()
            Text("原话").font(.subheadline.weight(.semibold))
            message(text, secondary: true)
            Button("编辑原话") { editing = .original }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .accessibilityIdentifier("note.edit")
        }
    }
}

private struct NoteEditor: View {
    let target: NoteEditTarget
    let model: RestViewModel
    let original: String
    @State private var value: String
    @State private var nextAction: String
    @State private var progress: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Bool

    init(target: NoteEditTarget, model: RestViewModel, original: String) {
        self.target = target
        self.model = model
        self.original = original
        _value = State(initialValue: original)
        _nextAction = State(initialValue: model.returnCard?.nextAction ?? "")
        _progress = State(initialValue: model.returnCard?.progress ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                if target == .card {
                    Form {
                        Section("回来第一步（选填）") {
                            TextField("接下来想做什么？", text: $nextAction, axis: .vertical)
                                .accessibilityLabel("回来第一步")
                                .accessibilityIdentifier("card.nextAction")
                        }
                        Section {
                            TextField("刚才做到哪里了？", text: $progress, axis: .vertical)
                                .accessibilityLabel("已知进度")
                                .accessibilityIdentifier("card.progress")
                        } header: {
                            Text("已知进度（选填）")
                        } footer: {
                            Text("两项都清空后保存，就会恢复显示原话。")
                        }
                        Section("原话") { Text(verbatim: original) }
                    }
                } else {
                    if model.returnCard?.isEmpty == false {
                        Text("修改原话会清除已整理的进度和下一步。")
                            .font(.subheadline).foregroundStyle(RecessStyle.muted)
                            .padding(.horizontal)
                    }
                    TextEditor(text: $value)
                        .focused($focused)
                        .accessibilityLabel("留言内容")
                        .padding()
                        .onAppear { focused = true }
                }
            }
            .privacySensitive()
            .navigationTitle(target == .card ? "编辑返回卡" : "编辑留言")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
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
