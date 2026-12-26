import Foundation
@preconcurrency import AVFoundation
@preconcurrency import Speech

/// Right-path parallel local audio capture + on-device streaming speech recognizer.
///
/// CoreAudio hardware HAL allows zero-conflict concurrent microphone capture alongside WeType.
/// Used for:
/// 1. Non-text-field contexts (e.g. Desktop / Preview / Finder where `beforeValue == nil`) so user
///    can still press `Fn` and say `"F3"` / `"贴图"` / `"截图"`.
/// 2. Cross-validation / fallback signal in text-field contexts.
final class RightPathASR: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.asr")
    private let audioEngine = AVAudioEngine()
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isCapturing = false
    private var latestTranscript: String = ""
    private var isFinalResult = false
    private var finalWaiters: [DispatchSemaphore] = []
    private var activeSessionId: UInt64 = 0

    init() {
        let zhLocale = Locale(identifier: "zh-CN")
        if let rec = SFSpeechRecognizer(locale: zhLocale) {
            self.speechRecognizer = rec
        } else {
            self.speechRecognizer = SFSpeechRecognizer()
        }
    }

    /// Requests Speech & Microphone permissions asynchronously on startup (non-blocking).
    func requestPermissionsIfNeeded() {
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .notDetermined {
            SFSpeechRecognizer.requestAuthorization { status in
                SidecarLogger.shared.info("RightPathASR speech authorization status=\(status.rawValue)")
            }
        }
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                SidecarLogger.shared.info("RightPathASR microphone permission granted=\(granted)")
            }
        }
    }

    func startSession(sessionId: UInt64) {
        queue.async { [weak self] in
            self?.startSessionLocked(sessionId: sessionId)
        }
    }

    func finishAndCollect(sessionId: UInt64, maxWaitMs: Int = 550) -> String {
        var waiter: DispatchSemaphore?
        var immediate: String?

        queue.sync {
            guard self.activeSessionId == sessionId else {
                immediate = ""
                return
            }
            self.stopAudioCaptureLocked()
            if self.isFinalResult || self.recognitionTask == nil {
                immediate = self.latestTranscript
            } else {
                let sem = DispatchSemaphore(value: 0)
                self.finalWaiters.append(sem)
                waiter = sem
            }
        }

        if let text = immediate {
            return text
        }

        if let sem = waiter {
            _ = sem.wait(timeout: .now() + .milliseconds(maxWaitMs))
        }

        var result = ""
        queue.sync {
            if self.activeSessionId == sessionId {
                result = self.latestTranscript
                self.recognitionTask?.cancel()
                self.recognitionTask = nil
                self.recognitionRequest = nil
                self.signalWaitersLocked()
            }
        }
        return result
    }

    func cancelSession(sessionId: UInt64) {
        queue.async { [weak self] in
            guard let self = self, self.activeSessionId == sessionId else { return }
            self.stopAudioCaptureLocked()
            self.recognitionTask?.cancel()
            self.recognitionTask = nil
            self.recognitionRequest = nil
            self.signalWaitersLocked()
        }
    }

    // MARK: - Internal (must run on `queue`)

    private func startSessionLocked(sessionId: UInt64) {
        // Tear down any previous capture cleanly
        stopAudioCaptureLocked()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        signalWaitersLocked()

        activeSessionId = sessionId
        latestTranscript = ""
        isFinalResult = false

        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            SidecarLogger.shared.debug("RightPathASR skipped for session \(sessionId): permissions not yet authorized")
            return
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            SidecarLogger.shared.debug("RightPathASR skipped for session \(sessionId): SFSpeechRecognizer unavailable")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        if #available(macOS 13.0, *) {
            request.addsPunctuation = false
        }
        self.recognitionRequest = request

        let capturedSession = sessionId
        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            self.queue.async {
                guard self.activeSessionId == capturedSession else { return }
                if let res = result {
                    self.latestTranscript = res.bestTranscription.formattedString
                    if res.isFinal {
                        self.isFinalResult = true
                        self.signalWaitersLocked()
                    }
                }
                if error != nil {
                    self.isFinalResult = true
                    self.signalWaitersLocked()
                }
            }
        }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 && format.channelCount > 0 else {
            SidecarLogger.shared.warn("RightPathASR invalid audio input format; skipping audio tap")
            return
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
            request?.append(buffer)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isCapturing = true
        } catch {
            SidecarLogger.shared.warn("RightPathASR failed to start AVAudioEngine: \(error.localizedDescription)")
            inputNode.removeTap(onBus: 0)
            isCapturing = false
        }
    }

    private func stopAudioCaptureLocked() {
        if isCapturing {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
            isCapturing = false
        }
        recognitionRequest?.endAudio()
    }

    private func signalWaitersLocked() {
        for sem in finalWaiters {
            sem.signal()
        }
        finalWaiters.removeAll()
    }
}
