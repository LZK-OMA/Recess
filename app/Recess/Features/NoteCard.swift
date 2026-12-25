import Foundation
import SwiftUI

struct NoteCard: View {
    let model: RestViewModel
    let text: String
    var preview = false
    @State private var expanded = true
    @State private var editing = false
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                if preview {
                    Button { expanded.toggle() } label: {
                        Label("回来时提醒我", systemImage: expanded ? "chevron.up" : "chevron.down")
                            .frame(minHeight: 44)
                    }
                } else {
                    Label("你的留言", systemImage: "bookmark.fill")
                }
                Spacer()
                Button { editing = true } label: {
                    Image(systemName: "pencil").frame(width: 44, height: 44)
                }
                .accessibilityLabel("编辑留言")
                .accessibilityIdentifier("note.edit")
                Button { deleting = true } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }
                .accessibilityLabel("删除留言")
                .accessibilityIdentifier("note.delete")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(RecessStyle.green)
            if expanded {
                Text(verbatim: text)
                    .font(preview ? .body : .title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(4)
                    .privacySensitive()
            }
        }
        .padding(18)
        .background(RecessStyle.sage.opacity(0.78), in: .rect(cornerRadius: 20))
        .sheet(isPresented: $editing) {
            NoteEditor(value: text, onSave: model.editNote)
        }
        .confirmationDialog("删除本次留言？", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除留言", role: .destructive) { model.editNote("") }
            Button("取消", role: .cancel) {}
        }
    }
}

private struct NoteEditor: View {
    @State var value: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $value)
                .focused($focused)
                .accessibilityLabel("留言内容")
                .padding()
                .navigationTitle("编辑留言")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            onSave(value)
                            dismiss()
                        }
                        .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .onAppear { focused = true }
        }
        .overlay { if phase != .active { RecessStyle.paper.ignoresSafeArea() } }
    }
}
