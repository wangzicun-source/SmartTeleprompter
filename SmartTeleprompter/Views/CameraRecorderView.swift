import SwiftUI
import UIKit

/// 主拍摄界面：全屏相机预览 + 顶部悬浮智能提词框 + 录制控制栏
struct CameraRecorderView: View {
    @EnvironmentObject var scriptStore: ScriptStore
    @EnvironmentObject var settings: TeleprompterSettings
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var cameraManager = CameraManager()
    @StateObject private var speechManager = SpeechFollowManager()

    @State private var showScriptsSheet = false
    @State private var showSettingsSheet = false
    @State private var countdownRemaining: Int = 0
    @State private var countdownTimer: Timer?

    var body: some View {
        ZStack {
            // 1. 全屏相机实时预览
            CameraPreviewView(session: cameraManager.session)
                .ignoresSafeArea()

            // 2. 权限提示层
            if let errorMsg = cameraManager.permissionError {
                permissionErrorView(errorMsg)
            }

            // 3. 主交互叠层
            VStack(spacing: 10) {
                topBar

                // 紧贴前置镜头下方的悬浮智能提词框
                TeleprompterOverlayView(
                    speechManager: speechManager,
                    settings: settings,
                    isRecording: cameraManager.isRecording
                )

                // 实时语音识别状态微条（确认 AI 正在听讲）
                if speechManager.isListening && !speechManager.liveTranscriptTail.isEmpty {
                    liveSpeechCaptionPill
                }

                Spacer()

                // 底部拍摄与语音控制栏
                bottomControlBar
            }
            .padding(.top, 4)
            .padding(.bottom, 18)

            // 4. 开拍倒计时遮罩
            if countdownRemaining > 0 {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    Text("\(countdownRemaining)")
                        .font(.system(size: 92, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(radius: 12)
                }
                .transition(.opacity)
            }

            // 5. 底部轻提示（保存成功 / 报错）
            if let toast = cameraManager.toastMessage ?? speechManager.statusError {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.78), in: Capsule())
                        .padding(.bottom, 125)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            // 拍摄与提词期间禁止系统自动熄屏锁屏
            UIApplication.shared.isIdleTimerDisabled = true
            // 将相机采集到的麦克风音频流直接桥接给语音跟随引擎
            cameraManager.onAudioSampleBuffer = { [weak speechManager] sampleBuffer in
                speechManager?.appendAudioSampleBuffer(sampleBuffer)
            }
            speechManager.sensitivity = settings.sensitivity
            speechManager.loadScript(scriptStore.activeScript.content)
            cameraManager.checkPermissionsAndStart()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            countdownTimer?.invalidate()
            speechManager.stopListening()
            cameraManager.stopSession()
        }
        .onChange(of: scenePhase) { newPhase in
            UIApplication.shared.isIdleTimerDisabled = (newPhase == .active)
        }
        .onChange(of: scriptStore.activeScript) { newScript in
            speechManager.loadScript(newScript.content)
        }
        .onChange(of: settings.sensitivityRaw) { _ in
            speechManager.sensitivity = settings.sensitivity
        }
        .onChange(of: settings.languageRaw) { _ in
            if speechManager.isListening {
                speechManager.startListening(language: settings.language)
            }
        }
        .sheet(isPresented: $showScriptsSheet) {
            ScriptListAndEditorView()
                .environmentObject(scriptStore)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheetView(settings: settings)
        }
    }

    // MARK: - UI Components

    private var topBar: some View {
        HStack {
            // 录制时长指示器
            if cameraManager.isRecording {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 9, height: 9)
                    Text(formatDuration(cameraManager.recordingDuration))
                        .font(.subheadline.monospacedDigit().bold())
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.6), in: Capsule())
            } else {
                Button {
                    showScriptsSheet = true
                } label: {
                    Label("台本", systemImage: "doc.text")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.55), in: Capsule())
                }
            }

            Spacer()

            Button {
                showSettingsSheet = true
            } label: {
                Label("设置", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.55), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
    }

    private var liveSpeechCaptionPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform")
                .font(.caption2)
                .foregroundColor(.green)
            Text(speechManager.liveTranscriptTail)
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.5), in: Capsule())
    }

    private var bottomControlBar: some View {
        HStack(spacing: 36) {
            // 左侧：手动开启/关闭 AI 语音跟读（可在开拍前提前试读）
            Button {
                if speechManager.isListening {
                    speechManager.stopListening()
                } else {
                    speechManager.startListening(language: settings.language)
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: speechManager.isListening ? "mic.fill" : "mic.slash")
                        .font(.title3)
                        .foregroundColor(speechManager.isListening ? .green : .white)
                        .frame(width: 48, height: 48)
                        .background(Color.black.opacity(0.55), in: Circle())
                    Text(speechManager.isListening ? "听讲中" : "试读跟词")
                        .font(.caption2)
                        .foregroundColor(.white)
                }
            }
            .opacity(settings.scrollMode == .voiceFollow ? 1 : 0.35)
            .disabled(settings.scrollMode != .voiceFollow)

            // 中间：开始/停止录像主按钮
            Button {
                handleRecordButtonTap()
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 74, height: 74)

                    if cameraManager.isRecording {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.red)
                            .frame(width: 30, height: 30)
                    } else {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 60, height: 60)
                    }
                }
            }

            // 右侧：切换前后摄像头
            Button {
                cameraManager.switchCamera()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                        .background(Color.black.opacity(0.55), in: Circle())
                    Text("翻转镜头")
                        .font(.caption2)
                        .foregroundColor(.white)
                }
            }
            .disabled(cameraManager.isRecording)
            .opacity(cameraManager.isRecording ? 0.45 : 1.0)
        }
    }

    private func permissionErrorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.badge.ellipsis")
                .font(.largeTitle)
                .foregroundColor(.yellow)
            Text(message)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(.white)
            Button("前往系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16))
        .padding(32)
    }

    // MARK: - Actions

    private func handleRecordButtonTap() {
        if countdownRemaining > 0 {
            countdownTimer?.invalidate()
            countdownRemaining = 0
            return
        }

        if cameraManager.isRecording {
            cameraManager.stopRecording()
            speechManager.stopListening()
            return
        }

        let delay = settings.countdownSeconds
        if delay <= 0 {
            beginRecordingAndFollow()
        } else {
            countdownRemaining = delay
            countdownTimer?.invalidate()
            countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
                if countdownRemaining > 1 {
                    countdownRemaining -= 1
                } else {
                    timer.invalidate()
                    countdownRemaining = 0
                    beginRecordingAndFollow()
                }
            }
        }
    }

    private func beginRecordingAndFollow() {
        cameraManager.startRecording()
        if settings.scrollMode == .voiceFollow {
            speechManager.startListening(language: settings.language)
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let total = Int(duration)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
