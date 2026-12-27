import AVFoundation
import Combine
import SwiftUI

/// A single foreground audio session for either spoken cues or a local loop.
/// Only the user's Play action (or its Bluetooth confirmation) can start it.
struct GuideControls: View {
    private enum Playback {
        case guide(AVSpeechSynthesizer)
        case ambient(AVAudioPlayer)
    }

    let session: RestSession
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var playback: Playback?
    @State private var files: [AmbientSound: URL] = [:]
    @State private var selection: AmbientSound?
    @State private var pausedAt: TimeInterval?
    @State private var activated = false
    @State private var lastCue: Int?
    @State private var message: String?
    @State private var policy = AudioRoutePolicy()
    @State private var showingConfirmation = false

    private var isGuide: Bool { session.currentPlan == .guide }
    private var playing: Bool { playback != nil }
    private var paused: Bool { pausedAt != nil }
    private var name: String { selection?.title ?? "引导" }
    private var mode: AVAudioSession.Mode { isGuide ? .spokenAudio : .default }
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
        // Keep listening for headphone changes even when there is no menu.
        VStack(spacing: 0) {
            if isGuide || !files.isEmpty {
                controls
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { refreshSounds() }
        .alert("这是你戴着的蓝牙耳机吗？", isPresented: $showingConfirmation,
               presenting: policy.pending) { request in
            Button("保持静音", role: .cancel) {
                guard policy.pending == request else { return }
                stop(pausing: paused, message: "已保持静音，计时继续。")
            }
            Button("是耳机，播放\(name)") {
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
                checkPlayback()
                guard playing else { return }
                let left = session.endAt.timeIntervalSinceNow
                guard left > 0 else {
                    stop(pausing: false)
                    return
                }
                do { try await Task.sleep(for: .seconds(min(left, 1))) }
                catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)) { event in
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            // setCategory 本身可能发送通知。仅在输出确实没变时保留播放。
            if playing, reason == AVAudioSession.RouteChangeReason.categoryChange.rawValue,
               audio.category == .playback, audio.mode == mode, policy.validate(outputs) { return }
            if playing || policy.pending != nil { outputChanged() }
            refreshSounds()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereLostNotification),
                   NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
            .receive(on: DispatchQueue.main)) { event in
            if playing || policy.pending != nil {
                stop(pausing: playing || paused, message: "声音已中断。请检查耳机后手动播放。")
            }
            if event.name == AVAudioSession.mediaServicesWereLostNotification {
                files = [:]
            } else {
                refreshSounds()
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .active {
                refreshSounds()
            } else if playing || policy.pending != nil {
                stop(pausing: playing || paused)
            }
        }
        .onChange(of: session.endAt) { _, _ in stop(pausing: false) }
        .onDisappear { stop(pausing: false) }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if !isGuide && !playing && !paused {
                Menu {
                    ForEach(AmbientSound.allCases, id: \.self) { sound in
                        if files[sound] != nil {
                            Button("播放\(sound.title)") {
                                guard !playing, !showingConfirmation, files[sound] != nil else { return }
                                selection = sound
                                play()
                            }
                            .accessibilityIdentifier("ambient." + sound.rawValue)
                        }
                    }
                } label: {
                    Label("环境音", systemImage: "headphones")
                        .frame(minHeight: 36)
                }
                .accessibilityValue("当前静音")
                .accessibilityIdentifier("ambient.menu")
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    Button {
                        if playing { stop(pausing: true) } else { play() }
                    } label: {
                        Label((playing ? "暂停" : paused ? "继续" : "播放") + name,
                              systemImage: playing ? "pause.fill" : "play.fill")
                            .frame(minHeight: 36)
                    }
                    .accessibilityIdentifier(isGuide ? "guide.toggle" : "ambient.toggle")
                    if playing || paused {
                        Button(isGuide ? "停止引导" : "停止") { stop(pausing: false) }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier(isGuide ? "guide.stop" : "ambient.stop")
                    }
                }
            }
            if let hint = message ?? guideHint {
                Text(hint)
                    .font(.footnote).foregroundStyle(RecessStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.bordered)
    }

    private var guideHint: String? {
        guard isGuide else { return nil }
        return playing ? "每隔半分钟会听到一句提示" : "当前静音。戴上耳机后可手动播放，蓝牙耳机需确认设备。"
    }

    private func refreshSounds() {
        guard !isGuide else { return }
        files = AmbientSound.available(for: session, at: Date(), outputs: outputs) { sound in
            // Reading the file header does not activate the audio session.
            guard let url = sound.resourceURL(),
                  let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
            return url
        }
    }

    private func play() {
        guard phase == .active, !playing, !showingConfirmation else { return }
        policy.request(outputs)
        if policy.pending != nil {
            showingConfirmation = true
        } else if policy.validate(outputs) {
            startPlayback()
        } else {
            stop(pausing: paused, message: "请先连接耳机，并确保只选中一个输出设备。当前仍为静音。")
            refreshSounds()
        }
    }

    private func startPlayback() {
        guard phase == .active, !playing else {
            stop(pausing: paused)
            return
        }
        guard session.remaining(at: Date()) > 0, !session.extended else {
            stop(pausing: false)
            return
        }
        if isGuide && GuideScript.cue(for: session, at: Date()) == nil {
            stop(pausing: false, message: "引导已结束。")
            return
        }
        guard policy.validate(outputs) else {
            outputChanged()
            return
        }
        do {
            try audio.setCategory(.playback, mode: mode)
            try audio.setPrefersInterruptionOnRouteDisconnect(true)
            try audio.setActive(true)
            activated = true
            // Activation itself can change the route.
            guard policy.validate(outputs) else {
                outputChanged()
                return
            }
            if isGuide {
                let speaker = AVSpeechSynthesizer()
                speaker.usesApplicationAudioSession = true
                playback = .guide(speaker)
            } else {
                guard session.allowsAmbientSound, let selection, let url = files[selection] else {
                    stop(pausing: false)
                    return
                }
                let player = try AVAudioPlayer(contentsOf: url)
                player.numberOfLoops = -1
                player.volume = 0.5
                if let pausedAt, pausedAt < player.duration { player.currentTime = pausedAt }
                guard player.prepareToPlay() else {
                    stop(pausing: false, message: "暂时无法播放，计时继续。")
                    return
                }
                guard phase == .active, session.remaining(at: Date()) > 0, policy.validate(outputs) else {
                    player.stop()
                    outputChanged()
                    return
                }
                guard player.play() else {
                    stop(pausing: false, message: "暂时无法播放，计时继续。")
                    return
                }
                playback = .ambient(player)
            }
            pausedAt = nil
            message = nil
        } catch {
            stop(pausing: paused, message: "暂时无法启用声音，计时会继续。")
        }
    }

    private func checkPlayback() {
        guard let playback else { return }
        guard phase == .active else {
            stop(pausing: true)
            return
        }
        guard session.remaining(at: Date()) > 0, !session.extended else {
            stop(pausing: false)
            return
        }
        guard policy.validate(outputs) else {
            outputChanged()
            return
        }
        switch playback {
        case .guide(let narrator):
            speakCurrentCue(narrator)
        case .ambient(let player):
            if !session.allowsAmbientSound || !player.isPlaying {
                stop(pausing: true, message: "声音已中断。请检查耳机后手动播放。")
            }
        }
    }

    private func speakCurrentCue(_ narrator: AVSpeechSynthesizer) {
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
        // Retain a loop position, never a live player or a route approval.
        // Resuming always goes through the same manual headphone check.
        var position = pausedAt ?? 0
        switch playback {
        case .guide(let narrator):
            narrator.stopSpeaking(at: .immediate)
        case .ambient(let player):
            position = player.currentTime
            player.stop()
        case nil:
            break
        }
        playback = nil
        if activated {
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            activated = false
        }
        pausedAt = pausing ? position : nil
        if !pausing { selection = nil }
        lastCue = nil
        self.message = message
    }
}
