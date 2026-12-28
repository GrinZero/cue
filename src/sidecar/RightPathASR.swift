import Foundation
@preconcurrency import AVFoundation
@preconcurrency import Speech

/// Right-path parallel local audio capture + on-device streaming speech recognizer.
///
/// P1-2 Guarantees:
/// - `stopAudioCaptureImmediately(sessionId:)` halts `AVAudioEngine` the instant `Fn Up` arrives
///   (never waiting for WeType AX stabilization!).
/// - `recognitionTask` completion/error callbacks also immediately stop the audio engine.
/// - `cancelAllSessions()` provides idempotent teardown for `tapDisabled`, watchdog timeout, and exit.
final class RightPathASR: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.pocketlake.cue.sidecar.asr")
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

    var isCurrentlyCapturing: Bool {
        queue.sync { isCapturing }
    }

    static var isMicrophoneAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    static var isSpeechAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    /// Requests Microphone permission natively if not yet determined.
    /// Returns `true` if a native macOS system alert was triggered, or `false` if already decided (e.g. denied/restricted).
    @discardableResult
    static func requestMicrophoneAccessAndNotify(completion: @escaping @Sendable (Bool) -> Void) -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            completion(true)
            return true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                SidecarLogger.shared.info("RightPathASR microphone permission granted=\(granted)")
                completion(granted)
            }
            return true
        default:
            return false
        }
    }

    /// Requests Speech Recognition permission natively if not yet determined.
    /// Returns `true` if a native macOS system alert was triggered, or `false` if already decided (e.g. denied/restricted).
    @discardableResult
    static func requestSpeechAccessAndNotify(completion: @escaping @Sendable (Bool) -> Void) -> Bool {
        let status = SFSpeechRecognizer.authorizationStatus()
        switch status {
        case .authorized:
            completion(true)
            return true
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { next in
                let granted = (next == .authorized)
                SidecarLogger.shared.info("RightPathASR speech authorization status=\(next.rawValue)")
                completion(granted)
            }
            return true
        default:
            return false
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

    /// P1-2: Stops microphone capture IMMEDIATELY when `Fn Up` fires, without cancelling finalization
    /// of buffered audio already submitted to `SFSpeechRecognizer`.
    func stopAudioCaptureImmediately(sessionId: UInt64) {
        queue.async { [weak self] in
            guard let self = self, self.activeSessionId == sessionId else { return }
            self.stopAudioCaptureLocked()
        }
    }

    /// Reads the finalized transcript after audio capture has already been stopped on `Fn Up`.
    func finishAndCollect(sessionId: UInt64, maxWaitMs: Int = 550) -> String {
        var waiter: DispatchSemaphore?
        var immediate: String?

        queue.sync {
            guard self.activeSessionId == sessionId else {
                immediate = ""
                return
            }
            // Idempotent safety stop in case capture wasn't already halted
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
            self.teardownLocked()
        }
    }

    /// Idempotent emergency cleanup called on `tapDisabled`, hold watchdog timeout, or app shutdown.
    func cancelAllSessions() {
        queue.async { [weak self] in
            self?.teardownLocked()
        }
    }

    // MARK: - Internal (must run on `queue`)

    private func teardownLocked() {
        stopAudioCaptureLocked()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        activeSessionId = 0
        latestTranscript = ""
        isFinalResult = true
        signalWaitersLocked()
    }

    private func startSessionLocked(sessionId: UInt64) {
        teardownLocked()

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
                        self.stopAudioCaptureLocked()
                        self.signalWaitersLocked()
                    }
                }
                if error != nil {
                    self.isFinalResult = true
                    self.stopAudioCaptureLocked()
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
