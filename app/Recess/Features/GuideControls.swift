import AVFoundation
import Combine
import SwiftUI

/// Manual playback only. The player never receives the student's note.
struct GuideControls: View {
    let session: RestSession
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var narrator: AVSpeechSynthesizer?
    @State private var lastCue: Int?
    @State private var message: String?
    @State private var paused = false
    @State private var policy = AudioRoutePolicy()
    @State private var showingConfirmation = false

    private var playing: Bool { narrator != nil }
    private var audio: AVAudioSession { .sharedInstance() }
    private var outputs: [AudioRoutePolicy.Output] {
        audio.currentRoute.outputs.map { port in
            let kind: AudioRoutePolicy.Output.Kind
            switch port.portType {
            case .headphones: kind = .wired
            case .bluetoothA2DP: kind = .bluetoothA2DP
            case .bluetoothHFP: kind = .bluetoothHFP
            case .bluetoothLE: kind = .bluetoothLE
            default: kind = .other
            }
            return .init(kind: kind, uid: port.uid, name: port.portName)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            let controls = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            controls {
                Button {
                    if playing { stop(pausing: true) } else { play() }
                } label: {
                    Label(playing ? "暂停引导" : paused ? "继续引导" : "播放引导",
                          systemImage: playing ? "pause.fill" : "play.fill")
                        .frame(minHeight: 36)
                }
                .accessibilityIdentifier("guide.toggle")
                if playing || paused {
                    Button("停止引导") { stop(pausing: false) }
                        .frame(minHeight: 44).accessibilityIdentifier("guide.stop")
                }
            }
            .buttonStyle(.bordered)
            Text(message ?? (playing ? "每隔半分钟会听到一句提示" : "当前静音。戴上耳机后可手动播放，蓝牙耳机需确认设备。"))
                .font(.footnote).foregroundStyle(RecessStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .alert("这是你戴着的蓝牙耳机吗？", isPresented: $showingConfirmation,
               presenting: policy.pending) { request in
            Button("保持静音", role: .cancel) {
                guard policy.pending == request else { return }
                stop(pausing: paused, message: "引导保持静音，计时继续。")
            }
            Button("是耳机，播放引导") {
                guard policy.pending == request else { return }
                guard policy.confirm(request, outputs: outputs) else {
                    outputChanged()
                    return
                }
                startPlayback()
            }
        } message: { request in
            Text(verbatim: "当前输出设备是「\(request.name)」。如果是音箱或不确定，请保持静音。")
        }
        .task(id: playing) {
            while playing && !Task.isCancelled {
                speakCurrentCue()
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)) { event in
            guard playing || policy.pending != nil else { return }
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            // setCategory 本身可能发送通知。仅在输出确实没变时保留播放。
            if playing, reason == AVAudioSession.RouteChangeReason.categoryChange.rawValue,
               audio.category == .playback, audio.mode == .spokenAudio, policy.validate(outputs) { return }
            outputChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereLostNotification),
                   NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
            .receive(on: DispatchQueue.main)) { _ in
            guard playing || policy.pending != nil else { return }
            stop(pausing: playing || paused, message: "声音已中断。请检查耳机后手动播放。")
        }
        .onChange(of: phase) { _, phase in
            if phase != .active && (playing || policy.pending != nil) {
                stop(pausing: playing || paused)
            }
        }
        .onDisappear { stop(pausing: false) }
    }

    private func play() {
        guard phase == .active, !playing, !showingConfirmation else { return }
        policy.request(outputs)
        if policy.pending != nil {
            showingConfirmation = true
        } else if policy.validate(outputs) {
            startPlayback()
        } else {
            message = "请先连接耳机，并确保只选中一个输出设备。当前仍为静音。"
        }
    }

    private func startPlayback() {
        guard phase == .active else {
            stop(pausing: paused)
            return
        }
        guard GuideScript.cue(for: session, at: Date()) != nil else {
            stop(pausing: false, message: "引导已结束。")
            return
        }
        guard policy.validate(outputs) else {
            outputChanged()
            return
        }
        do {
            try audio.setCategory(.playback, mode: .spokenAudio)
            try audio.setPrefersInterruptionOnRouteDisconnect(true)
            try audio.setActive(true)
            // 激活音频会话可能改变输出，必须在创建朗读器之前重新核对。
            guard policy.validate(outputs) else {
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                outputChanged()
                return
            }
            let speaker = AVSpeechSynthesizer()
            speaker.usesApplicationAudioSession = true
            narrator = speaker
            paused = false
            message = nil
        } catch {
            stop(pausing: paused, message: "暂时无法启用声音，计时会继续。")
        }
    }

    private func speakCurrentCue() {
        guard let narrator else { return }
        guard phase == .active else {
            stop(pausing: true)
            return
        }
        guard policy.validate(outputs) else {
            outputChanged()
            return
        }
        guard let cue = GuideScript.cue(for: session, at: Date()) else {
            stop(pausing: false, message: "引导已结束。")
            return
        }
        guard lastCue != cue.index, !narrator.isSpeaking else { return }
        guard let voice = AVSpeechSynthesisVoice(language: "zh-CN") else {
            stop(pausing: false, message: "设备上没有可用的中文语音。")
            return
        }
        let utterance = AVSpeechUtterance(string: cue.text)
        utterance.voice = voice
        utterance.rate = 0.43
        guard policy.validate(outputs) else {
            outputChanged()
            return
        }
        lastCue = cue.index
        narrator.speak(utterance)
    }

    private func outputChanged() {
        stop(pausing: playing || paused, message: "输出设备已变化。请检查耳机后手动播放。")
    }

    private func stop(pausing: Bool, message: String? = nil) {
        policy.invalidate()
        showingConfirmation = false
        if let narrator {
            narrator.stopSpeaking(at: .immediate)
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
        narrator = nil
        paused = pausing
        lastCue = nil
        self.message = message
    }
}
