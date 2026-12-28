import Foundation
import Observation
import SwiftUI

nonisolated enum ProControl: String, Identifiable {
    case ev
    case iso
    case shutter
    case whiteBalance
    case focus

    var id: String { rawValue }
}

struct CameraView: View {
    var isActive: Bool = true
    var onOpenLibrary: () -> Void = {}

    @State private var model = CameraModel()
    @State private var level = LevelModel()
    @State private var activeProControl: ProControl?
    @State private var previewStore = CameraPreviewStore()
    @State private var focusIndicator: FocusIndicator?
    @State private var focusHideTask: Task<Void, Never>?
    @State private var pinchStartZoom: CGFloat?
    @State private var isPinching = false
    @State private var showsToolsTray = false
    @Namespace private var glassNamespace
    @AppStorage(SettingsKey.showGrid) private var showGrid = false
    @AppStorage(SettingsKey.showLevel) private var showLevel = false
    @AppStorage(SettingsKey.preferHEIF) private var preferHEIF = true

    private let accent = Color(red: 1.0, green: 0.58, blue: 0.0)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            overlays

            if model.countdown > 0 {
                countdownOverlay
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            if let error = model.errorMessage {
                VStack {
                    EditorNoticeBanner(
                        text: error,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        actionTitle: "知道了"
                    ) {
                        model.errorMessage = nil
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: model.countdown)
        .animation(.snappy(duration: 0.15), value: isPinching)
        .animation(.snappy(duration: 0.22), value: model.errorMessage)
        .preferredColorScheme(.dark)
        .task(id: isActive) {
            guard isActive else {
                // TabView 会保留非当前 Tab 的视图；切走时释放相机并停止水平仪
                model.stop()
                level.stop()
                focusHideTask?.cancel()
                return
            }
            #if DEBUG
            if DebugScreenshotMode.isActive || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                // 截图模式 / 单元测试宿主进程不触碰相机权限：
                // 否则模拟器会留下系统权限弹窗，遮挡后续所有页面截图
                model.isCameraAvailable = false
                if ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_TOOLS"] == "1" {
                    showsToolsTray = true
                }
                if ProcessInfo.processInfo.environment["PHOTOAPPLE_CAMERA_MODE"] == "video" {
                    model.mode = .video
                }
                if ProcessInfo.processInfo.environment["PHOTOAPPLE_CAMERA_LOG"] == "1" {
                    model.supportsLogVideo = true
                    model.isLogVideoEnabled = true
                }
                return
            }
            #endif
            await model.start()
            if showLevel { level.start() }
        }
        .onChange(of: showLevel) { _, newValue in
            if newValue, model.isCameraAvailable {
                level.start()
            } else {
                level.stop()
            }
        }
        .onChange(of: model.mode) { _, newMode in
            if newMode != .pro {
                activeProControl = nil
            }
            if newMode == .video {
                model.cancelCountdown()
            }
            model.syncVideoColorSpace()
            Haptics.selection()
        }
        .onChange(of: model.isFrontCamera) { _, _ in
            activeProControl = nil
            focusIndicator = nil
        }
        .onDisappear {
            model.stop()
            level.stop()
            focusHideTask?.cancel()
        }
    }

    // MARK: - Viewfinder

    // MARK: - Viewfinder card

    private var viewfinderCard: some View {
        ZStack {
            viewfinderContent

            if model.isCameraAvailable && !model.authorizationDenied {
                if showGrid {
                    GridOverlayView()
                        .allowsHitTesting(false)
                }
                if showLevel, let angle = level.rollAngle {
                    LevelIndicatorView(angle: angle)
                        .allowsHitTesting(false)
                }

                focusGestureLayer

                if isPinching {
                    Text(model.zoomLabel(model.zoomFactor))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Color.black.opacity(0.78))
                        .overlay {
                            Rectangle().stroke(accent.opacity(0.4), lineWidth: 0.5)
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .allowsHitTesting(false)
                }

                if model.isFocusExposureLocked {
                    Label("AE/AF 已锁定", systemImage: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Color.black.opacity(0.78))
                        .overlay {
                            Rectangle().stroke(accent.opacity(0.4), lineWidth: 0.5)
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay(alignment: .bottom) {
            if !model.authorizationDenied {
                zoomWheel
                    .padding(.bottom, 16)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.isCameraAvailable && !model.authorizationDenied {
                viewfinderSideControls
                    .padding(.trailing, 16)
                    .padding(.bottom, 16)
            }
        }
    }

    @ViewBuilder
    private var viewfinderContent: some View {
        if model.isCameraAvailable && !model.authorizationDenied {
            CameraPreviewView(session: model.engine.session, store: previewStore)
        } else {
            LinearGradient(
                colors: [Color(white: 0.14), Color.black, Color(white: 0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: model.authorizationDenied ? "camera.fill" : "camera.aperture")
                        .font(.system(size: 36, weight: .thin))
                        .foregroundStyle(.white.opacity(0.42))
                    Text(model.authorizationDenied ? "需要相机权限" : "相机预览")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Text(model.authorizationDenied ? "请在系统设置中允许 PhotoApple 访问相机" : "在 iPhone 真机上运行以查看实时取景")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 26)
                    if model.authorizationDenied {
                        Button("打开系统设置") { model.openSettings() }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.glassProminent)
                            .tint(accent)
                            .padding(.top, 4)
                    }
                }
            }
        }
    }

    private var viewfinderSideControls: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    model.mode = model.mode == .pro ? .photo : .pro
                }
                Haptics.selection()
            } label: {
                Text("M")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(model.mode == .pro ? Color.black : Color.white.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(model.mode == .pro ? accent : Color.black.opacity(0.55))
                    .overlay {
                        Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("专业模式")

            Button {
                showGrid.toggle()
                Haptics.selection()
            } label: {
                Image(systemName: "circle.grid.3x3.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(showGrid ? Color.black : Color.white.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(showGrid ? accent : Color.black.opacity(0.55))
                    .overlay {
                        Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("构图网格")
        }
    }

    // MARK: - Tap to focus / double-tap lock & pinch to zoom

    private var focusGestureLayer: some View {
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture(count: 2)
                            .exclusively(before: SpatialTapGesture(count: 1))
                            .onEnded { value in
                                switch value {
                                case .first(let doubleTap):
                                    handleDoubleTap(at: doubleTap.location)
                                case .second(let singleTap):
                                    handleTapToFocus(at: singleTap.location)
                                }
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                if pinchStartZoom == nil {
                                    pinchStartZoom = model.zoomFactor
                                    isPinching = true
                                }
                                let start = pinchStartZoom ?? model.zoomFactor
                                model.setZoomContinuous(start * value.magnification)
                            }
                            .onEnded { _ in
                                pinchStartZoom = nil
                                isPinching = false
                                Haptics.selection()
                            }
                    )

                if let indicator = focusIndicator {
                    FocusReticleView(isLocked: indicator.isLocked)
                        .position(indicator.location)
                        .id(indicator.id)
                        .transition(.scale(scale: 1.3).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func handleTapToFocus(at location: CGPoint) {
        guard let layer = previewStore.layer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: location)
        model.focus(at: devicePoint)
        Haptics.impact(.light, intensity: 0.7)
        showFocusIndicator(at: location, locked: false, autoHide: true)
    }

    /// 双击取景框：在该点锁定对焦与曝光（AE/AF Lock），对焦框常驻直到下一次点按或切换镜头。
    private func handleDoubleTap(at location: CGPoint) {
        guard let layer = previewStore.layer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: location)
        model.lockFocusExposure(at: devicePoint)
        Haptics.impact(.medium)
        showFocusIndicator(at: location, locked: true, autoHide: false)
    }

    private func showFocusIndicator(at location: CGPoint, locked: Bool, autoHide: Bool) {
        let newIndicator = FocusIndicator(location: location, isLocked: locked)
        focusHideTask?.cancel()
        focusHideTask = nil
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            focusIndicator = newIndicator
        }
        guard autoHide else { return }
        focusHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if Task.isCancelled { return }
            if focusIndicator?.id == newIndicator.id {
                withAnimation(.easeOut(duration: 0.2)) {
                    focusIndicator = nil
                }
            }
        }
    }

    private var countdownOverlay: some View {
        Text("\(model.countdown)")
            .font(.system(size: 110, weight: .bold, design: .rounded))
            .foregroundStyle(.yellow)
            .contentTransition(.numericText())
            .shadow(color: .black.opacity(0.55), radius: 12, y: 4)
            .allowsHitTesting(false)
    }

    // MARK: - Overlays

    private var overlays: some View {
        VStack(spacing: 0) {
            headerBlock

            viewfinderCard
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showsToolsTray {
                inlineToolsTray
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if model.mode == .video && !showsToolsTray {
                videoProRow
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if model.mode == .pro {
                proStrip
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            modeStrip

            bottomControls
        }
        .animation(.snappy(duration: 0.24), value: showsToolsTray)
        .animation(.snappy(duration: 0.24), value: model.mode)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    // MARK: - Header（顶部圆形按钮 / 5 项快捷参数 / 页面指示）

    private var headerBlock: some View {
        VStack(spacing: 7) {
            ZStack {
                HStack {
                    Button {
                        showLevel.toggle()
                        Haptics.selection()
                    } label: {
                        Image(systemName: "safari")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(showLevel ? accent : Color.white.opacity(0.9))
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("水平仪")

                    Spacer()

                    if model.isRecording {
                        recordingIndicator
                    }

                    Spacer()

                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            showsToolsTray.toggle()
                        }
                        Haptics.selection()
                    } label: {
                        Image(systemName: showsToolsTray ? "xmark" : "plus")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(showsToolsTray ? accent : Color.white.opacity(0.92))
                            .frame(width: 48, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsToolsTray ? "收起拍摄工具" : "拍摄工具")
                    .accessibilityIdentifier("camera-tools-toggle")
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 44)

            quickSettingsRow
                .padding(.horizontal, 24)

            pageIndicators
        }
        .padding(.bottom, 8)
    }

    private var quickSettingsRow: some View {
        HStack(spacing: 0) {
            Group {
                if model.mode == .video {
                    videoFormatQuickText
                } else if model.supportsProRAW {
                    Button {
                        model.toggleProRAW()
                        Haptics.selection()
                    } label: {
                        formatQuickText
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("RAW 格式")
                } else {
                    formatQuickText
                }
            }
            .frame(maxWidth: .infinity)

            Text("4:3")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity)
                .accessibilityLabel("画幅 4:3")

            Button {
                model.cycleFlash()
                Haptics.selection()
            } label: {
                Image(systemName: model.flashMode.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.flashMode == .off ? Color.white.opacity(0.9) : accent)
                    .frame(width: 40, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("闪光灯")

            Button {
                model.cycleTimer()
                Haptics.selection()
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.timer == .off ? Color.white.opacity(0.9) : accent)
                    .frame(width: 40, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .disabled(model.mode == .video || model.countdown > 0)
            .opacity(model.mode == .video ? 0.35 : 1)
            .accessibilityLabel(model.timer == .off ? "定时拍摄：关闭" : "定时拍摄：\(model.timer.title)")

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    model.mode = model.mode == .pro ? .photo : .pro
                }
                Haptics.selection()
            } label: {
                Image(systemName: "camera.aperture")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.mode == .pro ? accent : Color.white.opacity(0.9))
                    .frame(width: 40, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("专业模式")
        }
        .frame(height: 30)
    }

    private var formatQuickText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(model.isProRAWEnabled ? "RAW" : (preferHEIF ? "HEIF" : "JPG"))
                .font(.system(size: 15, weight: .heavy, design: .rounded))
            Text("12")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .baselineOffset(-3)
        }
        .foregroundStyle(model.isProRAWEnabled ? accent : Color.white.opacity(0.9))
    }

    /// 视频模式顶部格式：开启 Apple Log 时显示「LOG 10」，普通模式显示「HEVC 10」。
    private var videoFormatQuickText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(model.isLogVideoEnabled ? "LOG" : "HEVC")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
            Text("10")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .baselineOffset(-3)
        }
        .foregroundStyle(model.isLogVideoEnabled ? accent : Color.white.opacity(0.9))
        .accessibilityLabel(model.isLogVideoEnabled ? "Apple Log 10-bit" : "HEVC 10-bit")
    }

    /// 视频模式内联 LOG 录制胶囊（参考专业相机底部参数行的排布，不弹窗）。
    private var videoProRow: some View {
        HStack(spacing: 10) {
            Button {
                model.toggleLogVideo()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "camera.filters")
                        .font(.system(size: 14, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Apple Log")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                        Text(model.isLogVideoEnabled ? "HEVC 10-bit · 后期还原" : (model.supportsLogVideo ? "LOG 录制 · 点击开启" : "当前机型不支持 Apple Log"))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .opacity(0.82)
                    }
                    if model.isLogVideoEnabled {
                        Circle()
                            .fill(Color.black)
                            .frame(width: 6, height: 6)
                    }
                }
                .foregroundStyle(model.isLogVideoEnabled ? Color.black : Color.white.opacity(0.9))
                .padding(.horizontal, 14)
                .frame(height: 42)
                .background(model.isLogVideoEnabled ? accent : Color.white.opacity(0.08))
                .overlay {
                    Rectangle().stroke(
                        model.isLogVideoEnabled ? accent.opacity(0.9) : Color.white.opacity(0.1),
                        lineWidth: 0.6
                    )
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apple Log 录制")
            .accessibilityIdentifier("camera-log-toggle")

            Spacer(minLength: 0)

            Text("LOG 素材可在图库还原")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var pageIndicators: some View {
        HStack(spacing: 4) {
            Rectangle()
                .fill(.white.opacity(model.mode == .video ? 0.25 : 0.88))
                .frame(width: 16, height: 3)
            Rectangle()
                .fill(.white.opacity(model.mode == .video ? 0.88 : 0.25))
                .frame(width: 16, height: 3)
        }
    }

    private var recordingIndicator: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(.red)
                .frame(width: 7, height: 7)
            Text(model.recordingTimeText)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Color.black.opacity(0.78))
        .overlay {
            Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 0.5)
        }
    }

    // MARK: - Pro strip（专业参数圆钮行）

    private var proStrip: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                proDialButton
                Spacer(minLength: 0)
                proTextCircle(title: "ISO", isActive: activeProControl == .iso) {
                    guard model.supportsManualExposure else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if !model.manualExposureEnabled {
                            model.setManualExposureEnabled(true)
                        }
                        activeProControl = activeProControl == .iso ? nil : .iso
                    }
                }
                Spacer(minLength: 0)
                proIconCircle(systemName: "plusminus", title: "EV", isActive: activeProControl == .ev) {
                    withAnimation(.snappy(duration: 0.25)) {
                        activeProControl = activeProControl == .ev ? nil : .ev
                    }
                }
                Spacer(minLength: 0)
                proIconCircle(systemName: "viewfinder", title: "对焦", isActive: activeProControl == .focus) {
                    guard model.supportsManualFocus else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if activeProControl == .focus {
                            activeProControl = nil
                        } else {
                            if !model.manualFocusEnabled {
                                model.setManualFocusEnabled(true)
                            }
                            activeProControl = .focus
                        }
                    }
                }
                Spacer(minLength: 0)
                proIconCircle(systemName: "thermometer.medium", title: "色温", isActive: activeProControl == .whiteBalance) {
                    guard model.supportsManualWhiteBalance else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if activeProControl == .whiteBalance {
                            activeProControl = nil
                        } else {
                            if !model.manualWhiteBalanceEnabled {
                                model.setManualWhiteBalanceEnabled(true)
                            }
                            activeProControl = .whiteBalance
                        }
                    }
                }
                Spacer(minLength: 0)
                proIconCircle(systemName: "camera.shutter.button", title: "快门", isActive: activeProControl == .shutter) {
                    guard model.supportsManualExposure else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if !model.manualExposureEnabled {
                            model.setManualExposureEnabled(true)
                        }
                        activeProControl = activeProControl == .shutter ? nil : .shutter
                    }
                }
            }
            .padding(.horizontal, 16)

            if let control = activeProControl {
                proSliderRow(for: control)
                    .padding(.horizontal, 16)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .animation(.snappy(duration: 0.25), value: activeProControl)
        .animation(.snappy(duration: 0.25), value: model.manualExposureEnabled)
    }

    private var proDialButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) {
                if model.manualExposureEnabled {
                    model.setManualExposureEnabled(false)
                    if activeProControl == .iso || activeProControl == .shutter {
                        activeProControl = nil
                    }
                } else {
                    model.setManualExposureEnabled(true)
                }
            }
            Haptics.selection()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "camera.metering.center.weighted")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(model.manualExposureEnabled ? Color.black : Color.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(
                        model.manualExposureEnabled ? .regular.tint(accent).interactive() : .regular.interactive(),
                        in: .circle
                    )
                Text(model.manualExposureEnabled ? "手动" : "自动")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(model.manualExposureEnabled ? accent : Color.white.opacity(0.62))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.manualExposureEnabled ? "关闭手动曝光" : "开启手动曝光")
    }

    private func proTextCircle(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(isActive ? Color.black : Color.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(
                        isActive ? .regular.tint(accent).interactive() : .regular.interactive(),
                        in: .circle
                    )
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? accent : Color.white.opacity(0.62))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func proIconCircle(systemName: String, title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isActive ? Color.black : Color.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(
                        isActive ? .regular.tint(accent).interactive() : .regular.interactive(),
                        in: .circle
                    )
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? accent : Color.white.opacity(0.62))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var evSliderRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "plusminus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Slider(
                value: Binding(
                    get: { Double(model.exposureBias) },
                    set: { model.setExposureBias(Float($0)) }
                ),
                in: -2...2,
                step: 0.1
            )
            .tint(.yellow)
            Text(model.exposureBiasText + " EV")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // MARK: - Pro panel

    private var proPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                proMetric(title: "ISO", value: model.isoText)
                proDivider
                proMetric(title: "快门", value: model.shutterText)
                proDivider
                proMetric(title: "EV", value: model.exposureBiasText)
                proDivider
                proMetric(title: "白平衡", value: model.wbText)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))

            proControlChips

            if let control = activeProControl {
                proSliderRow(for: control)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(.bottom, 10)
        .animation(.snappy(duration: 0.25), value: activeProControl)
        .animation(.snappy(duration: 0.25), value: model.manualExposureEnabled)
    }

    private func proMetric(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var proDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.15))
            .frame(width: 1, height: 26)
    }

    private var proControlChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                proChip(
                    title: "曝光",
                    value: model.manualExposureEnabled ? "手动" : "自动",
                    isActive: model.manualExposureEnabled
                ) {
                    withAnimation(.snappy(duration: 0.25)) {
                        if model.manualExposureEnabled {
                            model.setManualExposureEnabled(false)
                            if activeProControl == .iso || activeProControl == .shutter || activeProControl == .ev {
                                activeProControl = nil
                            }
                        } else {
                            model.setManualExposureEnabled(true)
                            if activeProControl == .ev {
                                activeProControl = nil
                            }
                        }
                    }
                }

                if !model.manualExposureEnabled {
                    proChip(title: "EV", value: model.exposureBiasText, isActive: activeProControl == .ev) {
                        withAnimation(.snappy(duration: 0.25)) {
                            activeProControl = activeProControl == .ev ? nil : .ev
                        }
                    }
                }

                proChip(title: "ISO", value: model.isoText, isActive: activeProControl == .iso) {
                    guard model.supportsManualExposure else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if !model.manualExposureEnabled {
                            model.setManualExposureEnabled(true)
                        }
                        activeProControl = activeProControl == .iso ? nil : .iso
                    }
                }

                proChip(title: "快门", value: model.shutterText, isActive: activeProControl == .shutter) {
                    guard model.supportsManualExposure else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if !model.manualExposureEnabled {
                            model.setManualExposureEnabled(true)
                        }
                        activeProControl = activeProControl == .shutter ? nil : .shutter
                    }
                }

                proChip(title: "WB", value: model.wbText, isActive: activeProControl == .whiteBalance) {
                    guard model.supportsManualWhiteBalance else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if activeProControl == .whiteBalance {
                            activeProControl = nil
                        } else {
                            if !model.manualWhiteBalanceEnabled {
                                model.setManualWhiteBalanceEnabled(true)
                            }
                            activeProControl = .whiteBalance
                        }
                    }
                }

                proChip(title: "对焦", value: model.focusText, isActive: activeProControl == .focus) {
                    guard model.supportsManualFocus else { return }
                    withAnimation(.snappy(duration: 0.25)) {
                        if activeProControl == .focus {
                            activeProControl = nil
                        } else {
                            if !model.manualFocusEnabled {
                                model.setManualFocusEnabled(true)
                            }
                            activeProControl = .focus
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func proChip(title: String, value: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(isActive ? Color.black.opacity(0.65) : Color.white.opacity(0.65))
                Text(value)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isActive ? Color.black : Color.white)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isActive ? .regular.tint(.yellow).interactive() : .regular.interactive(), in: .capsule)
    }

    @ViewBuilder
    private func proSliderRow(for control: ProControl) -> some View {
        HStack(spacing: 10) {
            switch control {
            case .ev:
                Slider(
                    value: Binding(
                        get: { Double(model.exposureBias) },
                        set: { model.setExposureBias(Float($0)) }
                    ),
                    in: -2...2,
                    step: 0.1
                )
                .tint(.yellow)
                proValueText(model.exposureBiasText + " EV")
                proResetButton(title: "0") {
                    model.setExposureBias(0)
                    activeProControl = nil
                }
            case .iso:
                Slider(
                    value: Binding(
                        get: { Double(model.manualISO) },
                        set: { model.setManualISO(Float($0)) }
                    ),
                    in: Double(model.minISO)...Double(model.maxISO),
                    step: 1
                )
                .tint(.yellow)
                proValueText("ISO \(Int(model.manualISO.rounded()))")
                proResetButton(title: "AUTO") {
                    model.setManualExposureEnabled(false)
                    activeProControl = nil
                }
            case .shutter:
                Slider(
                    value: Binding(
                        get: { Double(model.manualShutterIndex) },
                        set: { model.setManualShutterIndex(Int($0.rounded())) }
                    ),
                    in: 0...Double(CameraModel.manualShutterPresets.count - 1),
                    step: 1
                )
                .tint(.yellow)
                proValueText(model.manualShutterLabel)
                proResetButton(title: "AUTO") {
                    model.setManualExposureEnabled(false)
                    activeProControl = nil
                }
            case .whiteBalance:
                Slider(
                    value: Binding(
                        get: { Double(model.wbTemperature) },
                        set: { model.setWBTemperature(Float($0)) }
                    ),
                    in: 2500...9000,
                    step: 50
                )
                .tint(.yellow)
                proValueText("\(Int(model.wbTemperature.rounded()))K")
                proResetButton(title: "AUTO") {
                    model.setManualWhiteBalanceEnabled(false)
                    activeProControl = nil
                }
            case .focus:
                Slider(
                    value: Binding(
                        get: { Double(model.focusLensPosition) },
                        set: { model.setFocusLensPosition(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(.yellow)
                proValueText(model.focusText)
                proResetButton(title: "AF") {
                    model.setManualFocusEnabled(false)
                    activeProControl = nil
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func proValueText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 64, alignment: .trailing)
    }

    private func proResetButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.yellow).interactive(), in: .capsule)
    }

    // MARK: - Zoom

    // MARK: - 轮盘变焦（刻度滚轮 + 连续变焦 + 预设刻度点按）

    private var zoomWheel: some View {
        ZoomWheelView(
            zoomFactor: model.zoomFactor,
            presets: model.zoomPresets,
            minZoom: model.minZoomFactor,
            maxZoom: model.maxZoomFactor,
            pointsPerOctave: 96,
            label: { model.zoomLabel($0) },
            onContinuous: { factor in
                model.setZoomContinuous(factor)
            },
            onTapPreset: { preset in
                withAnimation(.snappy(duration: 0.22)) {
                    model.setZoom(preset)
                }
            },
            onEnd: { factor in
                // 松手时靠近预设倍率则磁吸对齐，手感接近实体变焦环的档位
                guard let nearest = model.zoomPresets.min(by: {
                    abs($0 - factor) < abs($1 - factor)
                }) else { return }
                if abs(nearest - factor) / max(factor, 0.01) < 0.035 {
                    withAnimation(.snappy(duration: 0.18)) {
                        model.setZoom(nearest)
                    }
                }
            }
        )
        .accessibilityLabel("变焦轮盘")
    }

    // MARK: - Mode strip（页面内联模式切换）

    private var modeStrip: some View {
        HStack(spacing: 0) {
            ForEach(CaptureMode.allCases) { mode in
                let isSelected = model.mode == mode
                Button {
                    guard !model.isRecording && model.countdown == 0 else { return }
                    withAnimation(.snappy(duration: 0.22)) {
                        model.mode = mode
                        if mode != .pro {
                            showsToolsTray = false
                        }
                    }
                    Haptics.selection()
                } label: {
                    Text(mode.title)
                        .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color.white.opacity(0.52))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Rectangle()
                                    .fill(Color(red: 1.0, green: 0.84, blue: 0.04))
                                    .frame(width: 24, height: 2)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(model.isRecording || model.countdown > 0)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("camera-mode-\(mode.rawValue)")
            }
        }
        .frame(height: 36)
        .background(EditorPalette.dock)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
        .padding(.bottom, 2)
    }

    // MARK: - Inline tools tray（页面内联工具托盘，替代底部弹窗）

    private var inlineToolsTray: some View {
        VStack(spacing: 10) {
            HStack {
                Text("拍摄工具")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        showsToolsTray = false
                    }
                } label: {
                    Text("收起")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .frame(height: 28)
                        .padding(.horizontal, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起拍摄工具")
                .accessibilityIdentifier("camera-tools-collapse")
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                spacing: 12
            ) {
                cameraToolButton(title: "网格", systemName: "grid", isActive: showGrid) {
                    showGrid.toggle()
                    Haptics.selection()
                }
                cameraToolButton(title: "水平仪", systemName: "level", isActive: showLevel) {
                    showLevel.toggle()
                    Haptics.selection()
                }
                cameraToolButton(title: "倒计时", systemName: "timer", isActive: model.timer != .off) {
                    model.cycleTimer()
                    Haptics.selection()
                }
                cameraToolButton(title: "闪光灯", systemName: model.flashMode.symbol, isActive: model.flashMode != .off) {
                    model.cycleFlash()
                    Haptics.selection()
                }
                cameraToolButton(title: "曝光", systemName: "plusminus", isActive: activeProControl == .ev) {
                    withAnimation(.snappy(duration: 0.24)) {
                        if model.mode != .pro {
                            model.mode = .pro
                        }
                        activeProControl = activeProControl == .ev ? nil : .ev
                        showsToolsTray = false
                    }
                }
                cameraToolButton(
                    title: "RAW",
                    systemName: "r.circle",
                    isActive: model.isProRAWEnabled,
                    isEnabled: model.supportsProRAW
                ) {
                    model.toggleProRAW()
                    Haptics.selection()
                }
                cameraToolButton(title: "专业模式", systemName: "camera.aperture", isActive: model.mode == .pro) {
                    withAnimation(.snappy(duration: 0.26)) {
                        model.mode = model.mode == .pro ? .photo : .pro
                        showsToolsTray = false
                    }
                    Haptics.selection()
                }
                cameraToolButton(title: "翻转镜头", systemName: "camera.rotate", isActive: false) {
                    model.switchCamera()
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        showsToolsTray = false
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(EditorPalette.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
    }

    private func cameraToolButton(
        title: String,
        systemName: String,
        isActive: Bool,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isActive ? accent : Color.white)
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(isActive ? 0.16 : 0.09), in: Circle())
                    .overlay {
                        Circle().stroke(isActive ? accent.opacity(0.85) : Color.white.opacity(0.08), lineWidth: 1)
                    }
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? accent : Color.white.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(title)
    }

    // MARK: - Bottom dock（图库 / 工具 / 快门 / 模式 / 翻转）

    private var bottomControls: some View {
        HStack(alignment: .center, spacing: 0) {
            lastThumbnailButton
            Spacer(minLength: 0)
            toolsButton
            Spacer(minLength: 0)
            shutterButton
            Spacer(minLength: 0)
            flipButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var toolsButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                showsToolsTray.toggle()
            }
            Haptics.selection()
        } label: {
            Image(systemName: "camera")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(showsToolsTray ? 1 : 0.9))
                .frame(width: 48, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("拍摄工具")
        .accessibilityIdentifier("camera-tools-button")
    }

    private var flipButton: some View {
        Button {
            model.switchCamera()
            Haptics.selection()
        } label: {
            Image(systemName: "camera.rotate")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 48, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("切换镜头")
    }

    private var lastThumbnailButton: some View {
        Button(action: onOpenLibrary) {
            Group {
                if let thumbnail = model.lastCapturedThumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .frame(width: 48, height: 48)
            .background(Color.white.opacity(0.06))
            .clipShape(.rect)
            .overlay {
                Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开图库")
    }

    private var shutterButton: some View {
        Button {
            performPrimaryAction()
        } label: {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.95), lineWidth: 5)
                    .frame(width: 84, height: 84)

                if model.countdown > 0 {
                    Text("\(model.countdown)")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .contentTransition(.numericText())
                        .frame(width: 68, height: 68)
                        .background(.white.opacity(0.14), in: Circle())
                } else if model.mode == .video && model.isRecording {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(.red)
                        .frame(width: 30, height: 30)
                } else if model.isCapturing {
                    ProgressView()
                        .tint(.black)
                        .frame(width: 68, height: 68)
                        .background(.white.opacity(0.9), in: Circle())
                } else {
                    Circle()
                        .fill(model.mode == .video ? Color.red : Color.white)
                        .frame(width: 68, height: 68)
                }
            }
            .frame(width: 92, height: 92)
            .contentShape(Circle())
            .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shutterAccessibilityLabel)
    }

    private var shutterAccessibilityLabel: String {
        if model.countdown > 0 { return "取消倒计时" }
        if model.mode == .video {
            return model.isRecording ? "停止录制视频" : "录制视频"
        }
        return "拍照"
    }

    private func performPrimaryAction() {
        if model.authorizationDenied {
            model.errorMessage = "请在系统设置中允许 PhotoApple 访问相机"
        } else if !model.isCameraAvailable {
            model.errorMessage = "当前设备没有可用的相机（模拟器不支持相机）"
        } else {
            model.primaryAction()
        }
    }
}

// MARK: - Zoom wheel（轮盘变焦：横向刻度滚轮）

struct ZoomWheelView: View {
    let zoomFactor: CGFloat
    let presets: [CGFloat]
    let minZoom: CGFloat
    let maxZoom: CGFloat
    let pointsPerOctave: CGFloat
    let label: (CGFloat) -> String
    let onContinuous: (CGFloat) -> Void
    let onTapPreset: (CGFloat) -> Void
    let onEnd: (CGFloat) -> Void

    @State private var dragStartZoom: CGFloat?
    @State private var lastDetent: Int?

    private let accent = Color(red: 1.0, green: 0.58, blue: 0.0)
    private let wheelSize = CGSize(width: 256, height: 58)
    /// 每 1/16 个倍频程一根刻度线。
    private let tickStep = 0.0625

    var body: some View {
        ZStack {
            tickCanvas

            // 中心橙色指针线（读数块上下露出）
            Rectangle()
                .fill(accent)
                .frame(width: 2, height: wheelSize.height - 12)
                .allowsHitTesting(false)

            presetLabels

            // 当前倍率读数
            Text(label(zoomFactor))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.black)
                .contentTransition(.numericText())
                .frame(width: 64, height: 30)
                .background(accent)
                .allowsHitTesting(false)
        }
        .frame(width: wheelSize.width, height: wheelSize.height)
        .background(EditorPalette.dock.opacity(0.88))
        .overlay {
            Rectangle()
                .stroke(EditorPalette.hairline, lineWidth: 0.6)
        }
        .contentShape(.rect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    if dragStartZoom == nil {
                        dragStartZoom = zoomFactor
                        lastDetent = detentIndex(for: zoomFactor)
                    }
                    let start = dragStartZoom ?? zoomFactor
                    // 向左拖动刻度 → 倍率增大；按对数映射保证各倍率区间手感一致
                    let scale = pow(2, -Double(value.translation.width) / Double(pointsPerOctave))
                    let target = min(maxZoom, max(minZoom, start * CGFloat(scale)))
                    let detent = detentIndex(for: target)
                    if detent != lastDetent {
                        lastDetent = detent
                        Haptics.selection()
                    }
                    onContinuous(target)
                }
                .onEnded { _ in
                    dragStartZoom = nil
                    lastDetent = nil
                    onEnd(zoomFactor)
                }
        )
    }

    private var presetLabels: some View {
        GeometryReader { proxy in
            let centerX = proxy.size.width / 2
            let currentLog = log2(Double(max(zoomFactor, 0.01)))
            let halfSpan = Double(proxy.size.width / 2) / Double(pointsPerOctave)

            ForEach(presets, id: \.self) { preset in
                let logValue = log2(Double(preset))
                if abs(logValue - currentLog) <= halfSpan {
                    let x = centerX + CGFloat(logValue - currentLog) * pointsPerOctave
                    let distance = abs(x - centerX)
                    let fade = min(1, max(0, (min(x, proxy.size.width - x) - 4) / 28))
                    if distance > 48 {
                        Text(label(preset))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 48, height: 38)
                            .opacity(Double(fade))
                            .position(x: x, y: proxy.size.height / 2)
                            .contentShape(Rectangle())
                            .onTapGesture { onTapPreset(preset) }
                            .accessibilityLabel("变焦 \(label(preset))")
                    }
                }
            }
        }
    }

    private var tickCanvas: some View {
        let currentLog = log2(Double(max(zoomFactor, 0.01)))
        let minLogValue = Double(minZoom)
        let maxLogValue = Double(maxZoom)
        let pixelsPerOctave = Double(pointsPerOctave)
        let step = tickStep
        let presetLogs = presets.map { log2(Double($0)) }

        return Canvas { context, size in
            let centerX = size.width / 2
            let centerY = size.height / 2
            let halfSpan = Double(size.width / 2) / pixelsPerOctave

            // 刻度槽底线
            var groove = Path()
            groove.move(to: CGPoint(x: 16, y: centerY))
            groove.addLine(to: CGPoint(x: size.width - 16, y: centerY))
            context.stroke(groove, with: .color(.white.opacity(0.08)), lineWidth: 1)

            let lower = Int(floor((currentLog - halfSpan) / step)) - 1
            let upper = Int(ceil((currentLog + halfSpan) / step)) + 1
            guard lower <= upper else { return }

            for index in lower...upper {
                let logValue = Double(index) * step
                let value = exp2(logValue)
                guard value >= minLogValue * 0.999,
                      value <= maxLogValue * 1.001 else { continue }
                // 预设刻度由数字标签承担，避免刻度线穿过文字
                guard !presetLogs.contains(where: { abs($0 - logValue) < 0.004 }) else { continue }

                let x = centerX + CGFloat(logValue - currentLog) * CGFloat(pixelsPerOctave)
                guard x >= 0, x <= size.width else { continue }
                let fade = min(1, max(0, (min(x, size.width - x) - 8) / 30))
                let isMajor = index % 8 == 0
                let tickHeight: CGFloat = isMajor ? 12 : 6
                var path = Path()
                path.move(to: CGPoint(x: x, y: centerY - tickHeight / 2))
                path.addLine(to: CGPoint(x: x, y: centerY + tickHeight / 2))
                context.stroke(
                    path,
                    with: .color(.white.opacity((isMajor ? 0.42 : 0.22) * fade)),
                    lineWidth: isMajor ? 1.3 : 1
                )
            }
        }
    }

    private func detentIndex(for factor: CGFloat) -> Int {
        Int((log2(Double(max(factor, 0.01))) * 12).rounded())
    }
}

// MARK: - Tap-to-focus reticle

struct FocusIndicator: Identifiable, Equatable {
    let id = UUID()
    let location: CGPoint
    var isLocked: Bool = false
}

struct FocusReticleView: View {
    var isLocked: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.yellow, lineWidth: 1.6)
                .frame(width: 72, height: 72)
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.yellow)
            } else {
                Circle()
                    .fill(Color.yellow)
                    .frame(width: 5, height: 5)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 2)
    }
}

// MARK: - Composition grid

struct GridOverlayView: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let width = proxy.size.width
                let height = proxy.size.height
                for index in 1...2 {
                    let x = width * CGFloat(index) / 3.0
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: height))
                    let y = height * CGFloat(index) / 3.0
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
        }
    }
}

// MARK: - Level indicator

struct LevelIndicatorView: View {
    let angle: Double

    private var isLevel: Bool { abs(angle) < 0.035 }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Capsule()
                    .fill(.white.opacity(0.55))
                    .frame(width: 120, height: 2)
                Capsule()
                    .fill(isLevel ? Color.yellow : Color.white.opacity(0.9))
                    .frame(width: 64, height: 2)
            }
            .rotationEffect(.radians(-angle))
            .animation(.linear(duration: 0.05), value: angle)

            if isLevel {
                Text("水平")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.yellow)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 2)
    }
}
