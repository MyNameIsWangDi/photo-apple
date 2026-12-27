@preconcurrency import AVFoundation
import Observation
import Photos
import UIKit

nonisolated enum CaptureMode: String, CaseIterable, Identifiable, Sendable {
    case photo
    case video
    case pro

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: return "照片"
        case .video: return "视频"
        case .pro: return "专业"
        }
    }
}

nonisolated enum FlashOption: Sendable, Equatable {
    case off
    case auto
    case on

    var symbol: String {
        switch self {
        case .off: return "bolt.slash"
        case .auto: return "bolt"
        case .on: return "bolt.fill"
        }
    }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }

    var next: FlashOption {
        switch self {
        case .off: return .auto
        case .auto: return .on
        case .on: return .off
        }
    }
}

nonisolated enum CaptureTimer: Int, CaseIterable, Identifiable, Sendable {
    case off = 0
    case seconds3 = 3
    case seconds10 = 10

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .seconds3: return "3 秒"
        case .seconds10: return "10 秒"
        }
    }

    var next: CaptureTimer {
        switch self {
        case .off: return .seconds3
        case .seconds3: return .seconds10
        case .seconds10: return .off
        }
    }
}

@Observable
final class CameraModel {
    /// 手动快门可选档位（秒）
    static let manualShutterPresets: [Double] = [
        1.0 / 8000.0, 1.0 / 4000.0, 1.0 / 2000.0, 1.0 / 1000.0,
        1.0 / 500.0, 1.0 / 250.0, 1.0 / 125.0, 1.0 / 60.0,
        1.0 / 30.0, 1.0 / 15.0, 1.0 / 8.0, 1.0 / 4.0, 1.0 / 2.0
    ]

    let engine = CameraEngine()
    private let preferProRAW: Bool
    private let preferLogVideo: Bool

    // MARK: - 界面状态

    var mode: CaptureMode = .photo
    var authorizationDenied = false
    var isCameraAvailable = true
    var isSessionRunning = false
    var isCapturing = false
    var isRecording = false
    var recordingDuration: TimeInterval = 0
    var flashMode: FlashOption = .auto
    var supportsProRAW = false
    var isProRAWEnabled = false
    var supportsLogVideo = false
    var isLogVideoEnabled = false
    var isFrontCamera = false
    var zoomFactor: CGFloat = 1
    var zoomPresets: [CGFloat] = [0.5, 1, 2, 3, 5]
    var minZoomFactor: CGFloat = 0.5
    var maxZoomFactor: CGFloat = 5
    var timer: CaptureTimer = .off
    var countdown: Int = 0
    var exposureBias: Float = 0
    var isoValue: Float = 0
    var shutterSeconds: Double = 0
    var lastCapturedThumbnail: UIImage?
    var errorMessage: String?
    var isFocusExposureLocked = false

    // MARK: - 专业手动参数

    var supportsManualExposure = false
    var supportsManualWhiteBalance = false
    var supportsManualFocus = false
    var minISO: Float = 25
    var maxISO: Float = 3200

    var manualExposureEnabled = false
    var manualISO: Float = 100
    var manualShutterIndex: Int = 6

    var manualWhiteBalanceEnabled = false
    var wbTemperature: Float = 5200
    var wbTint: Float = 0

    var manualFocusEnabled = false
    var focusLensPosition: Float = 0.5

    private var started = false
    private var recordingTicker: Task<Void, Never>?
    private var proTicker: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?

    init() {
        preferProRAW = UserDefaults.standard.bool(forKey: SettingsKey.defaultProRAW)
        preferLogVideo = UserDefaults.standard.bool(forKey: SettingsKey.defaultLogVideo)
        engine.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
    }

    // MARK: - Lifecycle

    func start() async {
        guard !started else { return }
        started = true

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            engine.start()
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            if granted {
                engine.start()
            } else {
                authorizationDenied = true
            }
        default:
            authorizationDenied = true
        }
    }

    func stop() {
        engine.stop()
        recordingTicker?.cancel()
        proTicker?.cancel()
        cancelCountdown()
        isSessionRunning = false
        isCapturing = false
        isRecording = false
        started = false
    }

    // MARK: - Basic actions

    func cycleFlash() {
        flashMode = flashMode.next
        Haptics.selection()
    }

    func toggleProRAW() {
        guard supportsProRAW else { return }
        isProRAWEnabled.toggle()
        Haptics.selection()
    }

    /// 切换 Apple Log 视频录制：需要当前镜头格式支持 .appleLog；状态同步写入偏好设置。
    func toggleLogVideo() {
        guard supportsLogVideo else {
            errorMessage = "当前机型或镜头不支持 Apple Log（需 iPhone 15 Pro 及以上）"
            return
        }
        isLogVideoEnabled.toggle()
        UserDefaults.standard.set(isLogVideoEnabled, forKey: SettingsKey.defaultLogVideo)
        engine.setLogVideoEnabled(isLogVideoEnabled && mode == .video)
        Haptics.selection()
    }

    /// 切换拍摄模式时同步 LOG 色彩空间：只在视频模式启用 Apple Log，回到拍照/专业模式恢复 sRGB。
    func syncVideoColorSpace() {
        engine.setLogVideoEnabled(isLogVideoEnabled && supportsLogVideo && mode == .video)
    }

    func switchCamera() {
        engine.switchCamera()
        Haptics.selection()
    }

    func cycleTimer() {
        guard mode != .video, countdown == 0 else { return }
        timer = timer.next
        Haptics.selection()
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = 0
    }

    /// 预设倍率：平滑变焦过渡。
    func setZoom(_ factor: CGFloat) {
        let clamped = min(max(factor, minZoomFactor), maxZoomFactor)
        zoomFactor = clamped
        engine.setZoom(clamped, animated: true)
        Haptics.selection()
    }

    /// 捏合手势：连续变焦，立即生效。
    func setZoomContinuous(_ factor: CGFloat) {
        let clamped = min(max(factor, minZoomFactor), maxZoomFactor)
        zoomFactor = clamped
        engine.setZoom(clamped, animated: false)
    }

    /// 点按取景框对焦与测光（自动退出当前手动对焦/曝光）。
    func focus(at devicePoint: CGPoint) {
        if manualFocusEnabled {
            setManualFocusEnabled(false)
        }
        if manualExposureEnabled {
            setManualExposureEnabled(false)
        }
        isFocusExposureLocked = false
        engine.focus(at: devicePoint, includeExposure: true)
    }

    /// 双击取景框：锁定该点的对焦与曝光（AE/AF Lock）。
    func lockFocusExposure(at devicePoint: CGPoint) {
        if manualFocusEnabled {
            setManualFocusEnabled(false)
        }
        if manualExposureEnabled {
            setManualExposureEnabled(false)
        }
        isFocusExposureLocked = true
        engine.lockFocusExposure(at: devicePoint)
    }

    func primaryAction() {
        switch mode {
        case .video:
            if isRecording {
                Haptics.impact(.medium)
                engine.stopRecording()
            } else {
                Haptics.impact(.medium)
                Task { [weak self] in
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                    self?.engine.startRecording()
                }
            }
        case .photo, .pro:
            if countdown > 0 {
                cancelCountdown()
                return
            }
            guard !isCapturing else { return }
            if timer == .off {
                capturePhotoNow()
            } else {
                Haptics.impact(.light)
                startCountdown()
            }
        }
    }

    private func capturePhotoNow() {
        guard !isCapturing else { return }
        isCapturing = true
        Haptics.impact(.medium)
        let preferHEIF = UserDefaults.standard.object(forKey: SettingsKey.preferHEIF) as? Bool ?? true
        engine.capturePhoto(
            flash: flashMode.avMode,
            proRAW: isProRAWEnabled && supportsProRAW,
            preferHEIF: preferHEIF
        )
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdown = timer.rawValue
        countdownTask = Task { [weak self] in
            var remaining = self?.timer.rawValue ?? 0
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                guard let self else { return }
                remaining -= 1
                self.countdown = remaining
                if remaining > 0 {
                    Haptics.impact(.light, intensity: 0.6)
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.countdownTask = nil
            self.capturePhotoNow()
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Manual exposure

    func setManualExposureEnabled(_ enabled: Bool) {
        guard supportsManualExposure else { return }
        manualExposureEnabled = enabled
        if enabled {
            isFocusExposureLocked = false
            if isoValue > 0 {
                manualISO = clampISO(isoValue)
            } else {
                manualISO = clampISO(manualISO)
            }
            if shutterSeconds > 0 {
                manualShutterIndex = nearestShutterIndex(to: shutterSeconds)
            }
            engine.setManualExposure(enabled: true, iso: manualISO, shutterSeconds: manualShutterSeconds)
        } else {
            engine.setManualExposure(enabled: false, iso: manualISO, shutterSeconds: manualShutterSeconds)
            engine.setExposureBias(exposureBias)
        }
    }

    func setManualISO(_ iso: Float) {
        manualISO = clampISO(iso)
        guard manualExposureEnabled else { return }
        engine.setManualExposure(enabled: true, iso: manualISO, shutterSeconds: manualShutterSeconds)
    }

    func setManualShutterIndex(_ index: Int) {
        manualShutterIndex = min(max(index, 0), Self.manualShutterPresets.count - 1)
        guard manualExposureEnabled else { return }
        engine.setManualExposure(enabled: true, iso: manualISO, shutterSeconds: manualShutterSeconds)
    }

    func setExposureBias(_ bias: Float) {
        exposureBias = bias
        guard !manualExposureEnabled else { return }
        engine.setExposureBias(bias)
    }

    // MARK: - Manual white balance

    func setManualWhiteBalanceEnabled(_ enabled: Bool) {
        guard supportsManualWhiteBalance else { return }
        manualWhiteBalanceEnabled = enabled
        engine.setManualWhiteBalance(enabled: enabled, temperature: wbTemperature, tint: wbTint)
    }

    func setWBTemperature(_ temperature: Float) {
        wbTemperature = min(max(temperature, 2500), 9000)
        guard manualWhiteBalanceEnabled else { return }
        engine.setManualWhiteBalance(enabled: true, temperature: wbTemperature, tint: wbTint)
    }

    // MARK: - Manual focus

    func setManualFocusEnabled(_ enabled: Bool) {
        guard supportsManualFocus else { return }
        if enabled {
            isFocusExposureLocked = false
        }
        manualFocusEnabled = enabled
        engine.setManualFocus(enabled: enabled, lensPosition: focusLensPosition)
    }

    func setFocusLensPosition(_ position: Float) {
        focusLensPosition = min(max(position, 0), 1)
        guard manualFocusEnabled else { return }
        engine.setManualFocus(enabled: true, lensPosition: focusLensPosition)
    }

    // MARK: - Readouts

    var isoText: String {
        let value = manualExposureEnabled ? manualISO : isoValue
        return value > 0 ? "\(Int(value.rounded()))" : "—"
    }

    var shutterText: String {
        if manualExposureEnabled {
            return manualShutterLabel
        }
        guard shutterSeconds > 0 else { return "—" }
        return Self.shutterLabel(for: shutterSeconds)
    }

    var wbText: String {
        manualWhiteBalanceEnabled ? "\(Int(wbTemperature.rounded()))K" : "AUTO"
    }

    var focusText: String {
        manualFocusEnabled ? String(format: "%.2f", focusLensPosition) : "AF"
    }

    var exposureBiasText: String {
        String(format: "%+.1f", exposureBias)
    }

    var recordingTimeText: String {
        let total = Int(recordingDuration)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var manualShutterSeconds: Double {
        let index = min(max(manualShutterIndex, 0), Self.manualShutterPresets.count - 1)
        return Self.manualShutterPresets[index]
    }

    var manualShutterLabel: String {
        Self.shutterLabel(for: manualShutterSeconds)
    }

    func zoomLabel(_ factor: CGFloat) -> String {
        if factor == factor.rounded() {
            return "\(Int(factor))×"
        }
        return String(format: "%.1f×", factor)
    }

    static func shutterLabel(for seconds: Double) -> String {
        if seconds >= 1 {
            return String(format: "%.1fs", seconds)
        }
        return "1/\(Int((1.0 / seconds).rounded()))s"
    }

    // MARK: - Helpers

    private func clampISO(_ value: Float) -> Float {
        min(max(value, minISO), maxISO)
    }

    private func nearestShutterIndex(to seconds: Double) -> Int {
        let presets = Self.manualShutterPresets
        var bestIndex = 0
        var bestDifference = Double.greatestFiniteMagnitude
        for (index, value) in presets.enumerated() {
            let difference = abs(log(value) - log(seconds))
            if difference < bestDifference {
                bestDifference = difference
                bestIndex = index
            }
        }
        return bestIndex
    }

    // MARK: - Events

    private func handle(_ event: CameraEvent) {
        switch event {
        case .ready(let caps):
            authorizationDenied = false
            isCameraAvailable = caps.hasCamera
            isSessionRunning = caps.hasCamera
            supportsProRAW = caps.supportsProRAW
            isProRAWEnabled = caps.supportsProRAW ? preferProRAW : false
            supportsLogVideo = caps.supportsLogVideo
            isLogVideoEnabled = caps.supportsLogVideo ? preferLogVideo : false
            isFrontCamera = caps.isFront
            supportsManualExposure = caps.supportsManualExposure
            supportsManualWhiteBalance = caps.supportsManualWhiteBalance
            supportsManualFocus = caps.supportsManualFocus
            minISO = max(caps.minISO, 25)
            maxISO = max(min(caps.maxISO, 12800), minISO)
            manualISO = clampISO(manualISO)
            zoomPresets = caps.zoomPresets
            minZoomFactor = min(caps.zoomPresets.first ?? 1.0, 1.0)
            maxZoomFactor = max(caps.maxZoom, 1.0)
            if !caps.isFront {
                zoomFactor = caps.zoomPresets.contains(1.0) ? 1.0 : (caps.zoomPresets.first ?? 1.0)
            } else {
                zoomFactor = 1.0
            }
            cancelCountdown()

            // 重新开始会话或切换镜头后，设备回到自动模式，模型状态同步复位
            manualExposureEnabled = false
            manualWhiteBalanceEnabled = false
            manualFocusEnabled = false
            isFocusExposureLocked = false
            exposureBias = 0

            startProPolling()
            refreshExposureInfo()
            syncVideoColorSpace()

        case .unavailable:
            isCameraAvailable = false
            isSessionRunning = false
            recordingTicker?.cancel()
            proTicker?.cancel()

        case .sessionFailed(let message):
            isCameraAvailable = false
            isSessionRunning = false
            errorMessage = message

        case .photo(let data):
            isCapturing = false
            Task { await savePhoto(data) }

        case .captureFailed(let message):
            isCapturing = false
            cancelCountdown()
            if isRecording {
                isRecording = false
                recordingTicker?.cancel()
            }
            Haptics.notify(.error)
            errorMessage = message

        case .recordingStarted:
            isRecording = true
            recordingDuration = 0
            startRecordingTicker()

        case .movie(let url):
            isRecording = false
            recordingTicker?.cancel()
            Task { await saveVideo(url) }
        }
    }

    // MARK: - Saving

    private func savePhoto(_ data: Data) async {
        do {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                errorMessage = "没有相册写入权限，无法保存照片"
                return
            }
            try await PhotoLibraryWriter.addImageData(data)
            if let thumbnail = UIImage(data: data) {
                lastCapturedThumbnail = thumbnail
            }
        } catch {
            errorMessage = "保存照片失败：\(error.localizedDescription)"
        }
    }

    private func saveVideo(_ url: URL) async {
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                errorMessage = "没有相册写入权限，无法保存视频"
                return
            }
            try await PhotoLibraryWriter.addVideo(at: url)
        } catch {
            errorMessage = "保存视频失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Timers

    private func startRecordingTicker() {
        recordingTicker?.cancel()
        recordingTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.isRecording else { return }
                self.recordingDuration += 0.1
            }
        }
    }

    private func startProPolling() {
        proTicker?.cancel()
        proTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.isSessionRunning else { continue }
                self.refreshExposureInfo()
            }
        }
    }

    private func refreshExposureInfo() {
        guard isSessionRunning else { return }
        let info = engine.currentExposureInfo()
        if info.iso > 0 {
            isoValue = info.iso
        }
        if info.shutterSeconds > 0 {
            shutterSeconds = info.shutterSeconds
        }
    }
}