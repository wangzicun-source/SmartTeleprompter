import AVFoundation
import Foundation
import Speech

/// 实时语音识别与提词进度控制器
/// 接收来自 CameraManager 的麦克风音频帧，驱动 VoiceAlignmentEngine 自动推进字幕
final class SpeechFollowManager: ObservableObject {
    @Published var isListening = false
    @Published var segments: [ScriptSegment] = []
    @Published var activeSegmentIndex: Int = 0
    @Published var currentCursor: Int = 0
    @Published var progress: Double = 0.0
    @Published var liveTranscriptTail: String = ""
    @Published var statusError: String?

    private let alignmentEngine = VoiceAlignmentEngine()
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var restartTimer: Timer?
    private var currentLanguage: RecognitionLanguage = .zhCN
    var sensitivity: FollowSensitivity = .balanced
    private var shouldKeepListening = false

    private let lock = NSLock()

    func loadScript(_ text: String) {
        alignmentEngine.loadScript(text)
        syncPublishedState()
    }

    func resetProgress() {
        alignmentEngine.reset()
        liveTranscriptTail = ""
        syncPublishedState()
    }

    func jumpToSegment(_ index: Int) {
        alignmentEngine.jumpToSegment(index)
        syncPublishedState()
    }

    func readRawCharacterCount(in segment: ScriptSegment) -> Int {
        alignmentEngine.readRawCharacterCount(in: segment)
    }

    /// 接收 CameraManager 采集到的实时音频帧
    func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        let request = recognitionRequest
        lock.unlock()
        request?.appendAudioSampleBuffer(sampleBuffer)
    }

    func startListening(language: RecognitionLanguage) {
        currentLanguage = language
        shouldKeepListening = true

        let authStatus = SFSpeechRecognizer.authorizationStatus()
        if authStatus == .authorized {
            DispatchQueue.main.async {
                self.beginRecognitionSession()
            }
            return
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status == .authorized {
                    if self.shouldKeepListening {
                        self.beginRecognitionSession()
                    }
                } else {
                    self.statusError = "请在「设置 -> 隐私与安全性 -> 语音识别」中开启权限。"
                    self.isListening = false
                    self.shouldKeepListening = false
                }
            }
        }
    }

    func stopListening() {
        shouldKeepListening = false
        restartTimer?.invalidate()
        restartTimer = nil
        teardownRecognitionTask()
        DispatchQueue.main.async {
            self.isListening = false
        }
    }

    private func beginRecognitionSession() {
        teardownRecognitionTask()

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLanguage.rawValue)),
              recognizer.isAvailable else {
            statusError = "当前语言语音识别暂不可用"
            isListening = false
            return
        }

        speechRecognizer = recognizer

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // 优先启用端侧离线识别，延迟更低且不耗流量
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        // 将台本关键词作为上下文提示，显著提升专有名词识别率
        request.contextualStrings = buildContextualHints()

        lock.lock()
        recognitionRequest = request
        lock.unlock()

        statusError = nil
        isListening = true

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }

            if let result = result {
                let text = result.bestTranscription.formattedString
                let advanced = self.alignmentEngine.update(
                    withRecognizedText: text,
                    sensitivity: self.sensitivity
                )

                DispatchQueue.main.async {
                    self.liveTranscriptTail = String(text.suffix(16))
                    if advanced {
                        self.syncPublishedState()
                    }
                }
            }

            if error != nil || (result?.isFinal ?? false) {
                DispatchQueue.main.async {
                    if self.shouldKeepListening {
                        // 识别任务结束或超时后自动无感重启，保持当前台词进度不丢失
                        self.beginRecognitionSession()
                    }
                }
            }
        }

        // Apple 语音识别单次任务限制约 60 秒；每 50 秒主动无感重建一次任务
        restartTimer?.invalidate()
        restartTimer = Timer.scheduledTimer(withTimeInterval: 50.0, repeats: false) { [weak self] _ in
            guard let self = self, self.shouldKeepListening else { return }
            self.beginRecognitionSession()
        }
    }

    private func teardownRecognitionTask() {
        lock.lock()
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        lock.unlock()

        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func buildContextualHints() -> [String] {
        // 提取当前进度附近的句段作为识别提示词（最多 15 句）
        let start = max(0, alignmentEngine.activeSegmentIndex)
        let end = min(alignmentEngine.segments.count, start + 15)
        guard start < end else { return [] }
        return alignmentEngine.segments[start..<end].map { $0.text }
    }

    private func syncPublishedState() {
        segments = alignmentEngine.segments
        activeSegmentIndex = alignmentEngine.activeSegmentIndex
        currentCursor = alignmentEngine.currentCursor
        progress = alignmentEngine.progress
    }
}
