import Foundation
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
    @State private var showsEVSlider = false
    @Namespace private var glassNamespace
    @AppStorage(SettingsKey.showGrid) private var showGrid = false
    @AppStorage(SettingsKey.showLevel) private var showLevel = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            viewfinder

            if model.isCameraAvailable && !model.authorizationDenied {
                focusGestureLayer
                if showGrid {
                    GridOverlayView()
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                if showLevel, let angle = level.rollAngle {
                    LevelIndicatorView(angle: angle)
                        .allowsHitTesting(false)
                }
            }

            scrims

            overlays

            if model.countdown > 0 {
                countdownOverlay
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: model.countdown)
        .animation(.snappy(duration: 0.15), value: isPinching)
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
            showsEVSlider = false
            Haptics.selection()
        }
        .onChange(of: model.isFrontCamera) { _, _ in
            activeProControl = nil
            showsEVSlider = false
            focusIndicator = nil
        }
        .onDisappear {
            model.stop()
            level.stop()
            focusHideTask?.cancel()
        }
        .alert("提示", isPresented: alertBinding) {
            Button("好", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { newValue in
                if !newValue { model.errorMessage = nil }
            }
        )
    }

    // MARK: - Viewfinder

    @ViewBuilder
    private var viewfinder: some View {
        if model.isCameraAvailable && !model.authorizationDenied {
            CameraPreviewView(session: model.engine.session, store: previewStore)
                .ignoresSafeArea()
        } else {
            LinearGradient(
                colors: [Color(white: 0.14), Color.black, Color(white: 0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .overlay {
                VStack(spacing: 12) {
                    Image(systemName: model.authorizationDenied ? "camera.fill" : "camera.aperture")
                        .font(.system(size: 46, weight: .thin))
                        .foregroundStyle(.white.opacity(0.45))
                    Text(model.authorizationDenied ? "需要相机权限" : "相机预览")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.9))
                    Text(model.authorizationDenied ? "请在系统设置中允许 PhotoApple 访问相机" : "在 iPhone 真机上运行以查看实时取景")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    if model.authorizationDenied {
                        Button("打开系统设置") { model.openSettings() }
                            .buttonStyle(.glassProminent)
                            .tint(.yellow)
                            .padding(.top, 6)
                    }
                }
            }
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
        .ignoresSafeArea()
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

    private var scrims: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(0.55), .black.opacity(0.18), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)
            Spacer(minLength: 0)
            LinearGradient(
                colors: [.clear, .black.opacity(0.35), .black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 360)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var overlays: some View {
        VStack(spacing: 0) {
            topBar
            if isPinching {
                Text(model.zoomLabel(model.zoomFactor))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 56)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }
            if model.isFocusExposureLocked {
                Label("AE/AF 已锁定", systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 8)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            Spacer(minLength: 0)

            if model.mode == .pro, model.isCameraAvailable {
                proPanel
            } else if showsEVSlider, model.isCameraAvailable, !model.authorizationDenied {
                evSliderRow
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if model.isCameraAvailable && !model.authorizationDenied {
                zoomBar
            }

            bottomControls
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var topBar: some View {
        ZStack {
            HStack(spacing: 8) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        GlassIconButton(
                            systemName: model.flashMode.symbol,
                            size: 42,
                            isActive: model.flashMode != .off,
                            action: { model.cycleFlash() }
                        )
                        .accessibilityLabel("闪光灯")

                        if model.mode != .video {
                            GlassIconButton(
                                systemName: "timer",
                                size: 42,
                                isActive: model.timer != .off,
                                action: { model.cycleTimer() }
                            )
                            .disabled(model.countdown > 0)
                            .opacity(model.countdown > 0 ? 0.4 : 1)
                            .accessibilityLabel(model.timer == .off ? "定时拍摄：关闭" : "定时拍摄：\(model.timer.title)")
                        }
                    }
                }

                Spacer()

                if model.mode != .pro, model.isCameraAvailable, !model.authorizationDenied {
                    evToggleButton
                }

                if model.supportsProRAW {
                    rawButton
                }
            }

            if model.isRecording {
                recordingIndicator
            }
        }
        .frame(minHeight: 42)
    }

    private var evToggleButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                showsEVSlider.toggle()
            }
        } label: {
            Text(model.exposureBias == 0 ? "EV" : model.exposureBiasText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(showsEVSlider ? Color.black : Color.white)
                .padding(.horizontal, 10)
                .frame(height: 42)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            showsEVSlider ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .capsule
        )
        .accessibilityLabel("曝光补偿")
    }

    private var rawButton: some View {
        Button {
            model.toggleProRAW()
        } label: {
            Text("RAW")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(model.isProRAWEnabled ? Color.black : Color.white)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(
            model.isProRAWEnabled ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .circle
        )
        .accessibilityLabel("ProRAW")
    }

    private var recordingIndicator: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(.red)
                .frame(width: 8, height: 8)
            Text(model.recordingTimeText)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
    }

    // MARK: - Exposure compensation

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

    private var zoomBar: some View {
        HStack(spacing: 2) {
            ForEach(model.zoomPresets, id: \.self) { preset in
                let isSelected = model.zoomFactor == preset
                Button {
                    model.setZoom(preset)
                } label: {
                    Text(model.zoomLabel(preset))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.92))
                        .frame(minWidth: 44, minHeight: 34)
                        .padding(.horizontal, 2)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.yellow)
                                    .matchedGeometryEffect(id: "zoom-selection", in: glassNamespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("变焦 \(model.zoomLabel(preset))")
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 12)
    }

    // MARK: - Bottom controls

    private var bottomControls: some View {
        VStack(spacing: 12) {
            modePicker

            HStack {
                lastThumbnailButton

                Spacer()

                shutterButton

                Spacer()

                GlassIconButton(systemName: "camera.rotate", size: 48) {
                    model.switchCamera()
                }
                .accessibilityLabel("切换镜头")
            }
            .padding(.horizontal, 12)
        }
    }

    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach(CaptureMode.allCases) { mode in
                let isSelected = model.mode == mode
                Button {
                    withAnimation(.snappy(duration: 0.28)) {
                        model.mode = mode
                    }
                } label: {
                    Text(mode.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.9))
                        .frame(width: 74, height: 38)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.yellow)
                                    .matchedGeometryEffect(id: "mode-selection", in: glassNamespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(model.isRecording || model.countdown > 0)
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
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
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("打开图库")
    }

    private var shutterButton: some View {
        Button {
            performPrimaryAction()
        } label: {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.95), lineWidth: 4)
                    .frame(width: 72, height: 72)

                if model.countdown > 0 {
                    Text("\(model.countdown)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.yellow)
                        .contentTransition(.numericText())
                        .frame(width: 58, height: 58)
                        .background(.white.opacity(0.14), in: Circle())
                } else if model.mode == .video && model.isRecording {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.red)
                        .frame(width: 28, height: 28)
                } else if model.isCapturing {
                    ProgressView()
                        .tint(.black)
                        .frame(width: 58, height: 58)
                        .background(.white.opacity(0.9), in: Circle())
                } else {
                    Circle()
                        .fill(model.mode == .video ? Color.red : Color.white)
                        .frame(width: 58, height: 58)
                }
            }
            .frame(width: 82, height: 82)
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