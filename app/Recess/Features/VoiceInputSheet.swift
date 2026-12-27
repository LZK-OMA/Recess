import AVFoundation
import Combine
import SwiftUI

struct VoiceInputSheet: View {
    @Binding var note: String
    @StateObject private var session = VoiceInputSession()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("只在本机把普通话转成文字，不保存录音。")
                        .font(.headline)
                    Text("点「开始录音」才会申请权限，单次最多 1 分钟。核对后可加入留言。使用 AI 前还会单独请你确认。")
                        .font(.subheadline)
                        .foregroundStyle(RecessStyle.muted)
                    if let notice = session.notice {
                        Text(notice).accessibilityIdentifier("voice.notice")
                    }
                    controls
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(RecessStyle.paper)
            .navigationTitle("语音输入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        session.cancel()
                        dismiss()
                    }
                    .accessibilityIdentifier("voice.cancel")
                }
                if session.draft.phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("加入留言") {
                            guard let updated = session.draft.add(to: note) else { return }
                            note = updated
                            dismiss()
                        }
                        .disabled(!session.draft.canAdd)
                        .accessibilityIdentifier("voice.add")
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("完成") { editing = false }
                    }
                }
            }
        }
        .foregroundStyle(RecessStyle.ink)
        .tint(RecessStyle.green)
        .overlay { if phase != .active { RecessStyle.paper.ignoresSafeArea() } }
        .onChange(of: phase) { _, next in
            // Permission alerts temporarily make the scene inactive.
            if next == .background || (next == .inactive && session.draft.phase != .requesting) {
                session.interrupt()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereLostNotification),
                   NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
            .receive(on: DispatchQueue.main)) { _ in session.interrupt() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)) { event in
            guard session.draft.phase == .recording else { return }
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.categoryChange.rawValue,
               AVAudioSession.sharedInstance().category == .record { return }
            session.interrupt()
        }
        .onDisappear { session.cancel() }
    }

    @ViewBuilder
    private var controls: some View {
        switch session.draft.phase {
        case .ready:
            if session.notice == nil || VoiceInputSession.isAvailable {
                ActionButton(title: "开始录音", symbol: "mic", action: session.begin)
                    .accessibilityIdentifier("voice.start")
            }
            Button("返回打字或粘贴") { dismiss() }.frame(minHeight: 44)
                .accessibilityIdentifier("voice.manual")
        case .requesting:
            ProgressView("正在确认权限…")
        case .recording, .finishing:
            if session.draft.phase == .recording {
                ActionButton(title: "停止录音", symbol: "stop.circle", action: session.stop)
                    .accessibilityIdentifier("voice.stop")
            } else {
                ProgressView("录音已停止，正在完成转写…")
            }
            Text(verbatim: session.draft.transcript)
                .privacySensitive()
                .accessibilityIdentifier("voice.partial")
        case .review:
            Text("核对转写，可直接修改").font(.headline)
            TextEditor(text: Binding(get: { session.draft.transcript },
                                     set: { session.draft.edit($0) }))
                .focused($editing)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 170)
                .padding(8)
                .background(.white, in: .rect(cornerRadius: 14))
                .accessibilityLabel("转写文字")
                .accessibilityIdentifier("voice.review")
                .privacySensitive()
            Text("文字会加在现有留言后面。点「取消」会丢弃本次转写。")
                .font(.footnote).foregroundStyle(RecessStyle.muted)
        }
    }
}
