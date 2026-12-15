import AVFoundation
import Photos
import SwiftUI
import UIKit

/// 管理内置相机预览、高清录像、相册保存，并将实时麦克风音频帧分发给语音识别引擎
final class CameraManager: NSObject, ObservableObject {
    @Published var isSessionRunning = false
    @Published var isRecording = false
    @Published var recordingDuration: TimeInterval = 0
    @Published var cameraPosition: AVCaptureDevice.Position = .front
    @Published var permissionError: String?
    @Published var toastMessage: String?

    let session = AVCaptureSession()

    /// 供语音跟随模块订阅的实时音频采样回调（在音频采集队列上触发）
    var onAudioSampleBuffer: ((CMSampleBuffer) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.smartteleprompter.camera.session")
    private let audioQueue = DispatchQueue(label: "com.smartteleprompter.camera.audio")

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()

    private var recordingTimer: Timer?
    private var recordingStartDate: Date?
    private var isConfigured = false

    func checkPermissionsAndStart() {
        let cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        if cameraStatus == .authorized && micStatus == .authorized {
            configureAndStartSession()
            return
        }

        AVCaptureDevice.requestAccess(for: .video) { [weak self] camGranted in
            guard let self = self else { return }
            if !camGranted {
                DispatchQueue.main.async {
                    self.permissionError = "请在「设置 -> 隐私与安全性 -> 相机」中允许访问相机。"
                }
                return
            }

            AVCaptureDevice.requestAccess(for: .audio) { micGranted in
                if !micGranted {
                    DispatchQueue.main.async {
                        self.permissionError = "请在「设置 -> 隐私与安全性 -> 麦克风」中允许访问麦克风，以支持录像和语音跟随。"
                    }
                    return
                }
                self.configureAndStartSession()
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async {
                self.isSessionRunning = false
            }
        }
    }

    private func configureAndStartSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }

            if !self.isConfigured {
                self.configureAudioSession()
                self.configureCaptureSession()
                self.isConfigured = true
            }

            if !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async {
                    self.isSessionRunning = true
                    self.permissionError = nil
                }
            }
        }
    }

    /// 统一配置音频会话，避免 AVCaptureSession 与 SFSpeechRecognizer 发生冲突
    private func configureAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
            )
            try audioSession.setActive(true)
        } catch {
            print("[CameraManager] AudioSession config error: \(error.localizedDescription)")
        }
    }

    private func configureCaptureSession() {
        session.beginConfiguration()
        session.automaticallyConfiguresApplicationAudioSession = false

        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else {
            session.sessionPreset = .high
        }

        // 1. 视频输入
        if let videoDevice = bestCamera(for: cameraPosition),
           let input = try? AVCaptureDeviceInput(device: videoDevice),
           session.canAddInput(input) {
            session.addInput(input)
            self.videoInput = input
        }

        // 2. 音频输入（同时供录像和语音跟随使用）
        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let input = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(input) {
            session.addInput(input)
            self.audioInput = input
        }

        // 3. 视频录制输出
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            if let connection = movieOutput.connection(with: .video) {
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode = .auto
                }
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = (cameraPosition == .front)
                }
            }
        }

        // 4. 实时音频数据输出（直接喂给 SFSpeechAudioBufferRecognitionRequest）
        audioDataOutput.setSampleBufferDelegate(self, queue: audioQueue)
        if session.canAddOutput(audioDataOutput) {
            session.addOutput(audioDataOutput)
        }

        session.commitConfiguration()
    }

    func switchCamera() {
        guard !isRecording else {
            showToast("录制中无法切换摄像头")
            return
        }

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let nextPosition: AVCaptureDevice.Position = (self.cameraPosition == .front) ? .back : .front
            guard let newDevice = self.bestCamera(for: nextPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else {
                return
            }

            self.session.beginConfiguration()
            if let currentInput = self.videoInput {
                self.session.removeInput(currentInput)
            }

            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                if let connection = self.movieOutput.connection(with: .video) {
                    if connection.isVideoMirroringSupported {
                        connection.isVideoMirrored = (nextPosition == .front)
                    }
                    if connection.isVideoStabilizationSupported {
                        connection.preferredVideoStabilizationMode = .auto
                    }
                }
                DispatchQueue.main.async {
                    self.cameraPosition = nextPosition
                }
            } else if let currentInput = self.videoInput {
                self.session.addInput(currentInput)
            }
            self.session.commitConfiguration()
        }
    }

    func startRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, !self.movieOutput.isRecording else { return }

            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("SmartTeleprompter_\(Int(Date().timeIntervalSince1970)).mov")

            if let connection = self.movieOutput.connection(with: .video) {
                if connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = (self.cameraPosition == .front)
                }
            }

            self.movieOutput.startRecording(to: tempURL, recordingDelegate: self)
            DispatchQueue.main.async {
                self.isRecording = true
                self.recordingDuration = 0
                self.recordingStartDate = Date()
                self.recordingTimer?.invalidate()
                self.recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                    guard let self = self, let start = self.recordingStartDate else { return }
                    self.recordingDuration = Date().timeIntervalSince(start)
                }
            }
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    private func bestCamera(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInTrueDepthCamera],
            mediaType: .video,
            position: position
        )
        return discovery.devices.first
    }

    private func saveVideoToPhotoLibrary(_ fileURL: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard let self = self else { return }
            guard status == .authorized || status == .limited else {
                self.showToast("无相册写入权限，请在系统设置中开启")
                try? FileManager.default.removeItem(at: fileURL)
                return
            }

            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }) { success, error in
                try? FileManager.default.removeItem(at: fileURL)
                if success {
                    self.showToast("视频已保存到系统相册")
                } else {
                    self.showToast("保存失败：\(error?.localizedDescription ?? "未知错误")")
                }
            }
        }
    }

    func showToast(_ message: String) {
        DispatchQueue.main.async {
            self.toastMessage = message
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                if self?.toastMessage == message {
                    self?.toastMessage = nil
                }
            }
        }
    }
}

// MARK: - AVCaptureAudioDataOutputSampleBufferDelegate
extension CameraManager: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onAudioSampleBuffer?(sampleBuffer)
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate
extension CameraManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isRecording = false
            self.recordingTimer?.invalidate()
            self.recordingTimer = nil
        }

        if let error = error {
            showToast("录制异常：\(error.localizedDescription)")
            try? FileManager.default.removeItem(at: outputFileURL)
            return
        }

        saveVideoToPhotoLibrary(outputFileURL)
    }
}

/// SwiftUI 相机全屏预览视图
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {}

    final class PreviewContainerView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
