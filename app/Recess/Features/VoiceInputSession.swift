import AVFoundation
import Combine
import Speech
import UIKit

/// Own the microphone only while the voice input sheet is capturing.
/// No recording file is created. A missing local model never falls back to a server.
@MainActor
final class VoiceInputSession: ObservableObject {
    @Published var draft = VoiceInputDraft()
    @Published private(set) var notice: String?

    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var input: SFSpeechAudioBufferRecognitionRequest?
    private var engine: AVAudioEngine?
    private var deadline: Task<Void, Never>?
    private var previousAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?

    static var isAvailable: Bool {
        let status = SFSpeechRecognizer.authorizationStatus()
        return (status == .authorized || status == .notDetermined)
            && localRecognizer() != nil
            && AVAudioApplication.shared.recordPermission != .denied
            && AVAudioSession.sharedInstance().isInputAvailable
    }

    private static func localRecognizer() -> SFSpeechRecognizer? {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              recognizer.locale.language.languageCode?.identifier == "zh",
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else { return nil }
        return recognizer
    }

    func begin() {
        guard UIApplication.shared.applicationState == .active, let id = draft.begin() else { return }
        notice = nil
        guard Self.isAvailable else {
            finish(id, notice: "本机暂时无法转写普通话。可以返回打字或粘贴。")
            return
        }
        // Each permission prompt can outlive the sheet, an interruption or a cancellation.
        Task { [weak self] in
            guard self?.draft.requestID == id else { return }
            let speech = await Self.authorizeSpeech()
            guard self?.draft.requestID == id else { return }
            guard speech else {
                self?.finish(id, notice: "没有语音识别权限。可以返回打字或粘贴。")
                return
            }
            let microphone = await Self.authorizeMicrophone()
            guard let self, draft.requestID == id else { return }
            guard microphone else {
                finish(id, notice: "没有麦克风权限。可以返回打字或粘贴。")
                return
            }
            guard UIApplication.shared.applicationState == .active else {
                finish(id, notice: "录音尚未开始。回到前台后请再点一次。")
                return
            }
            capture(id)
        }
    }

    private nonisolated static func authorizeSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func authorizeMicrophone() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { allowed in
                continuation.resume(returning: allowed)
            }
        }
    }

    private func capture(_ id: UUID) {
        guard draft.authorized(id) else { return }
        let audio = AVAudioSession.sharedInstance()
        guard let local = Self.localRecognizer(), audio.isInputAvailable else {
            finish(id, notice: "本机暂时无法转写普通话。可以返回打字或粘贴。")
            return
        }
        do {
            let previous = (audio.category, audio.mode, audio.categoryOptions)
            try audio.setCategory(.record, mode: .measurement)
            previousAudio = previous
            try audio.setActive(true)
            let engine = AVAudioEngine()
            let node = engine.inputNode
            let format = node.inputFormat(forBus: 0)
            let output = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0,
                  output.sampleRate > 0, output.channelCount > 0 else {
                finish(id, notice: "没有可用的麦克风。可以返回打字或粘贴。")
                return
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            input = request
            recognizer = local
            recognition = Self.listen(local, request: request, id: id, session: self)
            Self.connect(node, to: request)
            self.engine = engine
            engine.prepare()
            try engine.start()
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard self?.draft.requestID == id else { return }
                self?.stop()
            }
        } catch {
            finish(id, notice: "无法开始录音。请检查麦克风，或返回打字、粘贴。")
        }
    }

    // AVFoundation and Speech invoke these callbacks on their own queues.
    // Only copied text and flags cross back to the UI.
    private nonisolated static func connect(_ node: AVAudioInputNode,
                                            to request: SFSpeechAudioBufferRecognitionRequest) {
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func listen(_ recognizer: SFSpeechRecognizer,
                                           request: SFSpeechAudioBufferRecognitionRequest,
                                           id: UUID, session: VoiceInputSession) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { [weak session] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor [weak session] in
                guard let session, session.draft.requestID == id else { return }
                if let text { session.draft.receive(text, for: id) }
                if failed {
                    session.finish(id, notice: "转写中断。请核对已有文字，或返回打字、粘贴。")
                } else if final {
                    session.finish(id)
                }
            }
        }
    }

    func stop() {
        guard let id = draft.stop() else { return }
        releaseMicrophone()
        deadline?.cancel()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.finish(id, notice: "转写未全部完成。请核对已有文字，或返回打字、粘贴。")
        }
    }

    func interrupt() {
        guard let id = draft.requestID else { return }
        finish(id, notice: "录音已中断。请核对已有文字，或返回打字、粘贴。")
    }

    private func finish(_ id: UUID, notice: String? = nil) {
        guard draft.requestID == id else { return }
        draft.finish(id)
        close()
        self.notice = notice ?? (draft.canAdd ? nil : "没有听清。可以再试一次，或返回打字、粘贴。")
    }

    func cancel() {
        draft.cancel()
        close()
    }

    private func close() {
        deadline?.cancel()
        deadline = nil
        releaseMicrophone()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
    }

    private func releaseMicrophone() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        input?.endAudio()
        input = nil
        if let (category, mode, options) = previousAudio {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(category, mode: mode, options: options)
            previousAudio = nil
        }
    }
}
