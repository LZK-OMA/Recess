import AVFoundation
import Combine
import SwiftUI

/// Manual playback only. The player never receives the student's note.
struct GuideControls: View {
    let session: RestSession
    @Environment(\.scenePhase) private var phase
    @State private var narrator: AVSpeechSynthesizer?
    @State private var lastCue: Int?
    @State private var message: String?
    @State private var paused = false

    private var playing: Bool { narrator != nil }
    private var audio: AVAudioSession { .sharedInstance() }
    private var headphonesConnected: Bool {
        let outputs = audio.currentRoute.outputs
        let allowed: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        return !outputs.isEmpty && outputs.allSatisfy { allowed.contains($0.portType) }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button {
                    if playing { stop(pausing: true) } else { play() }
                } label: {
                    Label(playing ? "暂停引导" : paused ? "继续引导" : "播放引导",
                          systemImage: playing ? "pause.fill" : "play.fill")
                }
                .frame(minHeight: 44)
                if playing || paused {
                    Button("停止引导") { stop(pausing: false) }.frame(minHeight: 44)
                }
            }
            .buttonStyle(.bordered)
            Text(message ?? (playing ? "每隔半分钟会听到一句提示" : "仅通过耳机播放，计时照常进行"))
                .font(.footnote).foregroundStyle(RecessStyle.muted)
        }
        .frame(maxWidth: .infinity)
        .task(id: playing) {
            while playing && !Task.isCancelled {
                speakCurrentCue()
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { event in
            guard playing else { return }
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue || !headphonesConnected {
                stop(pausing: true, message: "耳机连接已变化，重新连接后可以继续。")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)) { _ in
            if playing { stop(pausing: true, message: "播放被打断，可以手动继续。") }
        }
        .onChange(of: phase) { _, phase in
            if phase != .active && playing { stop(pausing: true) }
        }
        .onDisappear { stop(pausing: false) }
    }

    private func play() {
        guard phase == .active, !playing else { return }
        guard headphonesConnected else {
            message = "请先连接耳机。当前仍为静音。"
            return
        }
        do {
            try audio.setCategory(.playback, mode: .spokenAudio)
            try audio.setPrefersInterruptionOnRouteDisconnect(true)
            try audio.setActive(true)
            let speaker = AVSpeechSynthesizer()
            speaker.usesApplicationAudioSession = true
            narrator = speaker
            paused = false
            message = nil
        } catch {
            message = "暂时无法启用声音，计时会继续。"
        }
    }

    private func speakCurrentCue() {
        guard let narrator else { return }
        guard phase == .active, headphonesConnected else {
            stop(pausing: true)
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
        lastCue = cue.index
        narrator.speak(utterance)
    }

    private func stop(pausing: Bool, message: String? = nil) {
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
