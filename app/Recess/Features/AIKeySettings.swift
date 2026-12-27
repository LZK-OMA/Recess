import SwiftUI
import UniformTypeIdentifiers

/// Used in Settings and on the disclosure sheet. Importing never sends a request.
struct AIKeyImportButton: View {
    let title: String
    var onBusyChange: ((Bool) -> Void)? = nil
    let onSuccess: () -> Void
    @State private var picking = false
    @State private var importing = false
    @State private var showError = false
    @State private var errorMessage = ""

    var body: some View {
        Button {
            picking = true
        } label: {
            Label(importing ? "正在导入…" : title, systemImage: "doc.badge.plus")
                .frame(minHeight: 44)
        }
        .disabled(importing || TongjiKey.isolated)
        .accessibilityIdentifier("ai.importKey")
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "md") ?? .text]) { result in
            Task { @MainActor in
                switch result {
                case .success(let url):
                    await importKey(from: url)
                case .failure(let error):
                    guard !(error is CancellationError), (error as? CocoaError)?.code != .userCancelled else { return }
                    fail(.unreadable)
                }
            }
        }
        .alert("未能导入密钥", isPresented: $showError) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private func importKey(from url: URL) async {
        importing = true
        onBusyChange?(true)
        defer {
            importing = false
            onBusyChange?(false)
        }
        do {
            try await Task.detached(priority: .userInitiated) {
                try TongjiKey.importDocument(url)
            }.value
            onSuccess()
        } catch {
            fail(error as? TongjiKey.Failure ?? .unreadable)
        }
    }

    private func fail(_ reason: TongjiKey.Failure) {
        errorMessage = reason == .missing ? "找不到所选文件，请重新选择。" : reason.message
        showError = true
    }
}

/// The only state SwiftUI receives is a fixed status, never the token or path.
struct ProjectKeyStatus: View {
    var showReady = true
    @Binding var ready: Bool
    @Environment(\.scenePhase) private var phase
    @State private var issue: TongjiKey.Failure?
    @State private var check = 0

    static func problem() async -> TongjiKey.Failure? {
        await Task.detached(priority: .userInitiated) { () -> TongjiKey.Failure? in
            do { return try TongjiKey.hasKey() ? nil : .missing }
            catch { return error as? TongjiKey.Failure ?? .unreadable }
        }.value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let issue {
                Text(issue.message)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("consent.needsKey")
            } else if showReady && ready {
                Label("api.md 格式正确", systemImage: "checkmark.circle")
                    .foregroundStyle(RecessStyle.green)
                    .accessibilityIdentifier("ai.keyStatus")
            }
            if showReady || issue != nil {
                Button("重新检查") { check += 1 }
                    .accessibilityIdentifier("ai.refreshKey")
                    .frame(minHeight: 44)
            }
        }
        .font(.subheadline)
        .onChange(of: phase) { _, next in
            if next == .active { check += 1 }
        }
        .task(id: check) {
            ready = false
            let failure = await Self.problem()
            guard !Task.isCancelled else { return }
            issue = failure
            ready = failure == nil
        }
    }
}

struct AIKeySettings: View {
    @State private var stored: Bool?
    @State private var replaced = false
    @Binding var busy: Bool
    @State private var confirmRemoval = false
    @State private var showError = false

    var body: some View {
        Section {
            if let saved = stored {
                LabeledContent("同济 API Key", value: saved ? (replaced ? "已更换" : "已导入") : "未导入")
                    .accessibilityIdentifier("ai.keyStatus")
                AIKeyImportButton(title: saved ? "更换密钥" : "导入 api.md",
                                  onBusyChange: { busy = $0 }) {
                    replaced = saved
                    stored = true
                }
                if saved {
                    Button("删除密钥", role: .destructive) { confirmRemoval = true }
                        .accessibilityIdentifier("ai.deleteKey")
                        .confirmationDialog("删除本机钥匙串中的密钥？", isPresented: $confirmRemoval,
                                            titleVisibility: .visible) {
                            Button("删除密钥", role: .destructive) {
                                Task { await refresh(remove: true) }
                            }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("原文件会保留。下次使用 AI 需要重新导入，其他休息功能不受影响。")
                        }
                }
            } else if busy {
                ProgressView("正在读取密钥状态…")
            } else {
                Button("重新读取密钥状态") { Task { await refresh() } }
            }
        } header: {
            Text("AI 服务")
        } footer: {
            Text("请选择只含一行同济 API Key 的 api.md。密钥保存在本机钥匙串中。修改或删除原文件不会更新已导入的密钥。")
        }
        .disabled(busy)
        .task { await refresh() }
        .alert("暂时无法访问钥匙串", isPresented: $showError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请解锁设备后重试。")
        }
    }

    private func refresh(remove: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            stored = try await Task.detached(priority: .userInitiated) {
                if remove {
                    try TongjiKey.remove()
                    return false
                }
                return try TongjiKey.hasKey()
            }.value
        } catch {
            showError = true
        }
    }
}
