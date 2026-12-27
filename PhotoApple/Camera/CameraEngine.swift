@preconcurrency import AVFoundation
import Foundation

nonisolated struct CameraCapabilities: Sendable {
    let hasCamera: Bool
    let supportsProRAW: Bool
    /// 以显示倍率表示的最大变焦（1.0 即 1×）
    let maxZoom: CGFloat
    /// 以显示倍率表示的变焦档位，例如 [0.5, 1, 2, 3, 5]
    let zoomPresets: [CGFloat]
    let minISO: Float
    let maxISO: Float
    let supportsManualExposure: Bool
    let supportsManualWhiteBalance: Bool
    let supportsManualFocus: Bool
    let isFront: Bool
    /// 当前镜头格式是否支持 Apple Log 色彩空间（iPhone 15 Pro 及以上，iOS 17+）
    let supportsLogVideo: Bool
}

nonisolated struct ExposureInfo: Sendable {
    let iso: Float
    let shutterSeconds: Double
    let lensPosition: Float
}

nonisolated enum CameraEvent: Sendable {
    case ready(CameraCapabilities)
    case unavailable
    case sessionFailed(String)
    case photo(Data)
    case movie(URL)
    case captureFailed(String)
    case recordingStarted
}

/// 封装 AVCaptureSession 的底层引擎。所有会话与设备操作都在私有串行队列执行。
nonisolated final class CameraEngine: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.mynameiswangdi.photoapple.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var isConfigured = false
    /// 用于取消过期的自动对焦恢复任务
    private var focusGeneration = 0

    /// 事件回调可能在任意队列触发，接收方需要自行切回主线程。
    var onEvent: (@Sendable (CameraEvent) -> Void)?

    // MARK: - Device helpers

    private static let backDeviceTypes: [AVCaptureDevice.DeviceType] = [
        .builtInTripleCamera,
        .builtInDualWideCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera
    ]

    private static func preferredBackDevice() -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: backDeviceTypes,
            mediaType: .video,
            position: .back
        )
        if let device = discovery.devices.first {
            return device
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private static func frontDevice() -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTrueDepthCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: .front
        )
        return discovery.devices.first ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    private static func makeInput(for device: AVCaptureDevice) -> AVCaptureDeviceInput? {
        try? AVCaptureDeviceInput(device: device)
    }

    /// 带超广角的三摄/双摄虚拟设备：videoZoomFactor 1.0 对应 0.5×，2.0 对应 1×。
    private static func zoomBase(for device: AVCaptureDevice) -> CGFloat {
        switch device.deviceType {
        case .builtInTripleCamera, .builtInDualWideCamera:
            return 2.0
        default:
            return 1.0
        }
    }

    // MARK: - Lifecycle

    func start() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession()
            }
            guard self.isConfigured else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            self.emitReady()
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    // MARK: - Configuration

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .high

        guard let device = Self.preferredBackDevice() else {
            emit(.unavailable)
            return
        }
        guard let input = Self.makeInput(for: device) else {
            emit(.sessionFailed("无法创建相机输入"))
            return
        }
        guard session.canAddInput(input) else {
            emit(.sessionFailed("无法添加相机输入"))
            return
        }
        session.addInput(input)
        videoInput = input
        currentDevice = device

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }

        // 麦克风输入：视频录制时同步收录声音
        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let input = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }

        applyConnectionRotation()
        applyVideoStabilization()

        if photoOutput.isAppleProRAWSupported {
            photoOutput.isAppleProRAWEnabled = true
        }

        // 默认落在 1×（主摄），而不是虚拟设备的默认 0.5× 超广角
        configureDevice(device) { device in
            device.videoZoomFactor = Self.zoomBase(for: device)
        }

        isConfigured = currentDevice != nil
    }

    private func applyConnectionRotation() {
        // UI 固定为竖屏，后置/前置相机竖拍均使用 90°
        if let connection = photoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if let connection = movieOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    private func applyVideoStabilization() {
        for output in [photoOutput as AVCaptureOutput, movieOutput as AVCaptureOutput] {
            if let connection = output.connection(with: .video), connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .auto
            }
        }
    }

    private func configureDevice(_ device: AVCaptureDevice, _ body: (AVCaptureDevice) -> Void) {
        do {
            try device.lockForConfiguration()
            body(device)
            device.unlockForConfiguration()
        } catch {
            // 设备配置失败不影响后续采集
        }
    }

    private func buildCapabilities(for device: AVCaptureDevice) -> CameraCapabilities {
        let base = Self.zoomBase(for: device)
        let maxVideoZoom = max(1.0, min(device.maxAvailableVideoZoomFactor, base * 10.0))
        let maxDisplayZoom = maxVideoZoom / base

        var videoFactors: [CGFloat] = [1.0]
        switch device.deviceType {
        case .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera:
            for value in device.virtualDeviceSwitchOverVideoZoomFactors {
                videoFactors.append(CGFloat(value.doubleValue))
            }
        default:
            break
        }

        var displaySet = Set(videoFactors.map { $0 / base })
        for candidate in [CGFloat(2.0), CGFloat(5.0)] where candidate <= maxDisplayZoom {
            displaySet.insert(candidate)
        }
        let presets = displaySet
            .filter { $0 >= 0.5 && $0 <= maxDisplayZoom + 0.001 }
            .sorted()

        let format = device.activeFormat
        return CameraCapabilities(
            hasCamera: true,
            supportsProRAW: device.position == .back && photoOutput.isAppleProRAWSupported,
            maxZoom: maxDisplayZoom,
            zoomPresets: presets.isEmpty ? [1.0] : presets,
            minISO: format.minISO,
            maxISO: format.maxISO,
            supportsManualExposure: device.isExposureModeSupported(.custom),
            supportsManualWhiteBalance: device.isWhiteBalanceModeSupported(.locked),
            supportsManualFocus: device.isFocusModeSupported(.locked) && device.isLockingFocusWithCustomLensPositionSupported,
            isFront: device.position == .front,
            supportsLogVideo: device.activeFormat.supportedColorSpaces.contains(.appleLog)
        )
    }

    /// 开启 / 关闭 Apple Log 录制：切换设备色彩空间为 .appleLog，并以 HEVC（10-bit）写入。
    /// 不支持 LOG 的设备（模拟器、非 Pro 机型）直接忽略，由上层显示不可用提示。
    func setLogVideoEnabled(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            guard device.activeFormat.supportedColorSpaces.contains(.appleLog) else { return }
            let target: AVCaptureColorSpace = enabled ? .appleLog : .sRGB
            if device.activeColorSpace != target {
                self.configureDevice(device) { device in
                    device.activeColorSpace = target
                }
            }
            if let connection = self.movieOutput.connection(with: .video) {
                if enabled {
                    self.movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
                } else {
                    self.movieOutput.setOutputSettings(nil, for: connection)
                }
            }
        }
    }

    private func emitReady() {
        guard let device = currentDevice else {
            emit(.unavailable)
            return
        }
        emit(.ready(buildCapabilities(for: device)))
    }

    // MARK: - Photo

    /// - Parameter preferHEIF: 为 true 且设备支持时，优先以 HEIF（HEVC）格式输出照片。
    func capturePhoto(flash: AVCaptureDevice.FlashMode, proRAW: Bool, preferHEIF: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }

            let settings: AVCapturePhotoSettings
            if proRAW,
               self.currentDevice?.position == .back,
               self.photoOutput.isAppleProRAWSupported,
               let rawFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first(where: {
                   AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
               }) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat)
            } else if preferHEIF,
                      self.photoOutput.availablePhotoFileTypes.contains(.heic),
                      self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                // 优先 HEIF（HEVC 编码）：同画质下体积更小
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }

            let device = self.currentDevice
            if device?.hasFlash == true,
               device?.isFlashAvailable == true,
               self.photoOutput.supportedFlashModes.contains(flash) {
                settings.flashMode = flash
            } else {
                settings.flashMode = .off
            }

            let maxPrioritization = self.photoOutput.maxPhotoQualityPrioritization
            if maxPrioritization.rawValue >= AVCapturePhotoOutput.QualityPrioritization.quality.rawValue {
                settings.photoQualityPrioritization = .quality
            }

            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Video

    func startRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning, !self.movieOutput.isRecording else { return }
            if let connection = self.movieOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("PhotoApple-\(UUID().uuidString)")
                .appendingPathExtension("mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    // MARK: - Lens / Zoom

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, let currentInput = self.videoInput else { return }
            let targetPosition: AVCaptureDevice.Position = currentInput.device.position == .back ? .front : .back
            let newDevice = targetPosition == .front ? Self.frontDevice() : Self.preferredBackDevice()
            guard let newDevice, let newInput = Self.makeInput(for: newDevice) else { return }

            self.session.beginConfiguration()
            self.session.removeInput(currentInput)
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.currentDevice = newDevice
            } else {
                self.session.addInput(currentInput)
            }
            self.session.commitConfiguration()

            self.applyConnectionRotation()
            self.applyVideoStabilization()
            if let device = self.currentDevice {
                let base = Self.zoomBase(for: device)
                self.configureDevice(device) { device in
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = base
                }
            }
            self.emitReady()
        }
    }

    /// displayZoom 为界面显示的倍率（0.5 表示 0.5×）。
    /// - Parameter animated: 为 true 时使用设备端平滑变焦（预设按钮）；捏合缩放时直接设置倍率。
    func setZoom(_ displayZoom: CGFloat, animated: Bool = false) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let base = Self.zoomBase(for: device)
            let maxVideoZoom = max(1.0, min(device.maxAvailableVideoZoomFactor, base * 10.0))
            let target = max(device.minAvailableVideoZoomFactor, min(displayZoom * base, maxVideoZoom))
            self.configureDevice(device) { device in
                if animated {
                    device.ramp(toVideoZoomFactor: target, withRate: 1.8)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = target
                }
            }
        }
    }

    // MARK: - Focus / Exposure point of interest

    /// 点按对焦/测光：先切到 AF/AE 指定点，约 1.5 秒后恢复连续自动对焦与自动曝光（除非期间进入了手动模式）。
    /// - Parameter point: 设备坐标系中的点（左上 0,0，右下 1,1）。
    func focus(at point: CGPoint, includeExposure: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.focusGeneration += 1
            let generation = self.focusGeneration
            self.configureDevice(device) { device in
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if includeExposure, device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    if device.isExposureModeSupported(.autoExpose) {
                        device.exposureMode = .autoExpose
                    } else if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
            }
            self.sessionQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.focusGeneration == generation, let device = self.currentDevice else { return }
                self.configureDevice(device) { device in
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if includeExposure, device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
            }
        }
    }

    /// 在指定点锁定对焦与曝光（AE/AF Lock），保持到下一次点按对焦或切回自动 / 手动模式。
    func lockFocusExposure(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.focusGeneration += 1
            self.configureDevice(device) { device in
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .autoExpose
                }
            }
        }
    }

    // MARK: - Exposure / White balance / Focus

    /// 自动曝光下的曝光补偿（EV）
    func setExposureBias(_ bias: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice, device.isExposureModeSupported(.continuousAutoExposure) else { return }
            let clamped = max(device.minExposureTargetBias, min(bias, device.maxExposureTargetBias))
            self.configureDevice(device) { device in
                if device.exposureMode == .continuousAutoExposure || device.exposureMode == .autoExpose {
                    device.setExposureTargetBias(clamped, completionHandler: nil)
                }
            }
        }
    }

    func setManualExposure(enabled: Bool, iso: Float, shutterSeconds: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.focusGeneration += 1
            self.configureDevice(device) { device in
                if enabled {
                    guard device.isExposureModeSupported(.custom) else { return }
                    let format = device.activeFormat
                    let minSeconds = CMTimeGetSeconds(format.minExposureDuration)
                    let maxSeconds = CMTimeGetSeconds(format.maxExposureDuration)
                    let seconds = max(minSeconds, min(shutterSeconds, maxSeconds))
                    let duration = CMTime(seconds: seconds, preferredTimescale: 1_000_000)
                    let clampedISO = max(format.minISO, min(iso, format.maxISO))
                    device.setExposureModeCustom(duration: duration, iso: clampedISO, completionHandler: nil)
                } else if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
            }
        }
    }

    func setManualWhiteBalance(enabled: Bool, temperature: Float, tint: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.configureDevice(device) { device in
                if enabled {
                    guard device.isWhiteBalanceModeSupported(.locked) else { return }
                    let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: temperature, tint: tint)
                    var gains = device.deviceWhiteBalanceGains(for: values)
                    let maxGain = device.maxWhiteBalanceGain
                    gains.redGain = max(1.0, min(gains.redGain, maxGain))
                    gains.greenGain = max(1.0, min(gains.greenGain, maxGain))
                    gains.blueGain = max(1.0, min(gains.blueGain, maxGain))
                    device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
            }
        }
    }

    func setManualFocus(enabled: Bool, lensPosition: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.focusGeneration += 1
            self.configureDevice(device) { device in
                if enabled {
                    guard device.isFocusModeSupported(.locked),
                          device.isLockingFocusWithCustomLensPositionSupported else { return }
                    device.setFocusModeLocked(lensPosition: max(0.0, min(lensPosition, 1.0)), completionHandler: nil)
                } else if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            }
        }
    }

    func currentExposureInfo() -> ExposureInfo {
        sessionQueue.sync {
            guard let device = currentDevice else {
                return ExposureInfo(iso: 0, shutterSeconds: 0, lensPosition: 0.5)
            }
            return ExposureInfo(
                iso: device.iso,
                shutterSeconds: CMTimeGetSeconds(device.exposureDuration),
                lensPosition: device.lensPosition
            )
        }
    }

    // MARK: - Emit

    private func emit(_ event: CameraEvent) {
        onEvent?(event)
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraEngine {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    ) {
        if let error {
            emit(.captureFailed(error.localizedDescription))
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            emit(.captureFailed("无法读取照片数据"))
            return
        }
        emit(.photo(data))
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraEngine {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didStartRecordingTo fileURL: URL,
        from connections: [AVCaptureConnection]
    ) {
        emit(.recordingStarted)
    }

    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: (any Error)?
    ) {
        if let error {
            emit(.captureFailed(error.localizedDescription))
        } else {
            emit(.movie(outputFileURL))
        }
    }
}