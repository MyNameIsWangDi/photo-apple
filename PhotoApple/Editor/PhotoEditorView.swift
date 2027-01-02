@preconcurrency import Photos
import SwiftUI

/// 单屏修图工作台：顶部操作栏 + 画布 + 底部内联工具面板。
/// 所有工具都在同一页面内展开/收起，不再使用 sheet / alert 弹窗打断操作。
struct PhotoEditorView: View {
    let asset: PHAsset

    @State private var model: PhotoEditorModel
    @State private var draftText = ""
    @State private var showsCompareHint = false
    @State private var compareHintTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    init(asset: PHAsset) {
        self.asset = asset
        _model = State(initialValue: PhotoEditorModel(asset: asset))
    }

    private var displayImage: UIImage? {
        model.isComparing ? model.originalImage : (model.previewImage ?? model.originalImage)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Color.clear.frame(height: 46)
                canvas
                panelContainer
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                modeBar
                    .background(EditorPalette.dock.ignoresSafeArea(edges: .bottom))
            }

            VStack {
                topBar
                Spacer()
            }

            if model.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await model.load()
            #if DEBUG
            await applyScreenshotEnvironmentIfNeeded()
            #endif
        }
        .task(id: model.statusMessage) {
            guard model.statusMessage != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if Task.isCancelled { return }
            model.statusMessage = nil
        }
        .task(id: model.savedMessage) {
            guard model.savedMessage != nil else { return }
            try? await Task.sleep(for: .seconds(2.6))
            if Task.isCancelled { return }
            model.savedMessage = nil
        }
        .onChange(of: model.recipe) { _, _ in
            flashCompareHint()
        }
        .onDisappear {
            compareHintTask?.cancel()
        }
    }

    /// 编辑参数变化时短暂提示“按住画面对比原图”，随后自动淡出，避免长期遮挡水印、边框与叠加文字。
    private func flashCompareHint() {
        compareHintTask?.cancel()
        // 水印、裁剪、文字模式各有自己的状态提示，不再叠加对比提示。
        guard model.activeMode == .adjust || model.activeMode == .filter || model.activeMode == .portrait || model.activeMode == .backdrop || model.activeMode == .lut || model.activeMode == .curves || model.activeMode == .hsl || model.activeMode == .local else {
            showsCompareHint = false
            return
        }
        withAnimation(.snappy(duration: 0.2)) {
            showsCompareHint = true
        }
        compareHintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                showsCompareHint = false
            }
        }
    }

    // MARK: - Mode switching

    private func switchMode(_ mode: EditorMode) {
        guard model.activeMode != mode else { return }
        leaveCurrentMode()
        withAnimation(.snappy(duration: 0.25)) {
            model.activeMode = mode
        }
        enterMode(mode)
    }

    private func enterMode(_ mode: EditorMode) {
        switch mode {
        case .portrait:
            model.beginPortraitEditing()
        case .backdrop:
            model.beginBackdropEditing()
        case .watermark:
            model.beginWatermarkEditing()
        case .crop:
            model.beginCropEditing()
        case .lut:
            model.beginLUTEditing()
        default:
            break
        }
    }

    private func leaveCurrentMode() {
        switch model.activeMode {
        case .portrait:
            model.endPortraitEditing()
        case .backdrop:
            model.endBackdropEditing()
        case .watermark:
            model.endWatermarkEditing()
        case .crop:
            model.endCropEditing()
        case .text:
            model.endOverlayEditing()
        case .lut:
            model.endLUTEditing()
        case .curves:
            model.endCurveEditing()
        case .hsl:
            model.endHSLEditing()
        case .local:
            model.endLocalEditing()
        default:
            break
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 4) {
            topIconButton("xmark", label: "关闭", identifier: "editor-close") {
                leaveCurrentMode()
                dismiss()
            }
            topIconButton("arrow.uturn.backward", label: "撤销", disabled: !model.canUndo) {
                model.undo()
            }
            topIconButton("arrow.uturn.forward", label: "重做", disabled: !model.canRedo) {
                model.redo()
            }

            Spacer()

            Button {
                Task { await model.toggleFavorite() }
            } label: {
                Image(systemName: model.isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.isFavorite ? EditorPalette.yellow : Color.white)
                    .frame(width: 38, height: 38)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isFavorite ? "取消收藏" : "收藏")

            if model.isLivePhoto {
                Button {
                    leaveCurrentMode()
                    Task { await model.saveStillCopy() }
                } label: {
                    Text("存照片")
                        .appFont(size: 12, weight: .bold, relativeTo: .caption)
                        .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.92))
                        .padding(.horizontal, 9)
                        .frame(height: AppDesign.Layout.minTap)
                        .overlay {
                            Rectangle().stroke(AppDesign.Palette.hairlineStrong, lineWidth: 1)
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .disabled(model.isSaving || model.isLoading)
                .accessibilityLabel("另存为静态照片")
                .accessibilityIdentifier("editor-save-still")
            }

            Button {
                leaveCurrentMode()
                Task { await model.saveCopy() }
            } label: {
                if model.isSaving {
                    ProgressView().controlSize(.small).tint(EditorPalette.yellow)
                } else {
                    Text(model.isLivePhoto ? "保存实况" : "保存副本")
                }
            }
            .appFont(size: 15, weight: .bold, relativeTo: .subheadline)
            .foregroundStyle(EditorPalette.yellow)
            .buttonStyle(FlatPressButtonStyle())
            .padding(.horizontal, 8)
            .frame(height: AppDesign.Layout.minTap)
            .contentShape(.rect)
            .disabled(model.isSaving || model.isLoading)
        }
        .padding(.horizontal, 10)
        .padding(.top, 2)
    }

    private func topIconButton(
        _ systemName: String,
        label: String,
        identifier: String? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(disabled ? AppDesign.Palette.textDisabled : AppDesign.Palette.textPrimary)
                .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier ?? "")
    }

    /// 实况照片包含动态视频不写入的效果时，在画布下方给出明确提示与静态导出入口。
    @ViewBuilder
    private var liveExportHint: some View {
        if model.hasLiveUnsupportedEdits && !model.isSaving {
            HStack(spacing: 5) {
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("实况保存不含裁剪 / 背景 / 文字 / 颗粒 / 局部与边框，完整效果请点顶部「存照片」")
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                Spacer(minLength: 0)
            }
            .foregroundStyle(EditorPalette.yellow.opacity(0.92))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 24)
            .background(Color.black.opacity(0.78))
            .overlay {
                Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
            }
            .accessibilityIdentifier("live-export-hint")
            .transition(.opacity)
        }
    }

    // MARK: - Canvas

    private var canvas: some View {
        GeometryReader { proxy in
            let container = CGSize(
                width: max(proxy.size.width, 1),
                height: max(proxy.size.height, 1)
            )
            let imageRect = aspectFitRect(
                imageSize: displayImage?.size ?? CGSize(width: 1, height: 1),
                inside: CGRect(origin: .zero, size: container)
            )

            ZStack {
                if let image = displayImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: container.width, height: container.height)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                } else {
                    Color.clear
                }

                if model.activeMode == .crop, !model.isComparing {
                    CropGridView()
                        .frame(width: imageRect.width, height: imageRect.height)
                        .position(x: imageRect.midX, y: imageRect.midY)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if !model.recipe.overlays.isEmpty {
                    OverlayCanvasLayer(
                        model: model,
                        imageRect: imageRect,
                        canvasSize: proxy.size,
                        isInteractive: model.activeMode == .text && !model.isComparing
                    )
                    .opacity(model.isComparing ? 0 : 1)
                }

                if model.activeMode == .local, !model.isComparing {
                    LocalMaskOverlay(
                        model: model,
                        imageRect: imageRect,
                        canvasSize: proxy.size
                    )
                    .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            canvasHint
                .padding(.horizontal, 14)
                .padding(.top, 6)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                liveExportHint
                noticeBanner
                statusToast
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .contentShape(.rect)
        .modifier(CompareGestureModifier(enabled: model.activeMode != .text && model.activeMode != .local && !model.recipe.isIdentity, model: model))
        .animation(.snappy(duration: 0.22), value: model.activeMode)
        .animation(.snappy(duration: 0.22), value: model.isComparing)
    }

    @ViewBuilder
    private var noticeBanner: some View {
        if let error = model.errorMessage {
            EditorNoticeBanner(
                text: error,
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                actionTitle: "知道了"
            ) {
                model.errorMessage = nil
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let saved = model.savedMessage {
            EditorNoticeBanner(
                text: saved,
                symbol: "checkmark.circle.fill",
                tint: .green,
                actionTitle: nil,
                onAction: nil
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var statusToast: some View {
        if let status = model.statusMessage {
            Text(status)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.78))
                .overlay {
                    Rectangle().stroke(.white.opacity(0.12), lineWidth: 0.5)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var canvasHint: some View {
        if model.isComparing {
            Text("原图")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.68))
        } else if model.activeMode == .crop {
            Text("\(model.recipe.cropAspect.title)  ·  拉直 \(String(format: "%+.0f°", model.recipe.straighten))\(model.recipe.hasPerspective ? "  ·  透视" : "")")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.45))
                .allowsHitTesting(false)
        } else if model.activeMode == .local {
            Text("拖动画面移动作用区域")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.78))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.45))
                .allowsHitTesting(false)
        } else if model.activeMode == .text, !model.recipe.overlays.isEmpty {
            Text("点选图层后拖动画面调整位置")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.78))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.45))
                .allowsHitTesting(false)
        } else if showsCompareHint, !model.recipe.isIdentity, model.errorMessage == nil, model.savedMessage == nil {
            Text("按住画面对比原图")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.45))
                .allowsHitTesting(false)
        }
    }

    // MARK: - Bottom studio

    /// 参数面板：全宽平铺在底部选择栏上方，直角、无卡片边框。
    @ViewBuilder
    private var panelContainer: some View {
        Group {
            switch model.activeMode {
            case .adjust:
                AdjustPanel(model: model)
            case .filter:
                FilterPanel(model: model)
            case .portrait:
                PortraitPanel(model: model)
            case .backdrop:
                BackdropPanel(model: model)
            case .crop:
                CropPanel(model: model)
            case .watermark:
                WatermarkPanel(model: model)
            case .text:
                TextPanel(model: model, draftText: $draftText)
            case .lut:
                LUTPanel(model: model)
            case .curves:
                CurvePanel(model: model)
            case .hsl:
                HSLPanel(model: model)
            case .local:
                LocalPanel(model: model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.bottom, 8)
        .background(EditorPalette.panel)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(EditorPalette.hairline)
                .frame(height: 0.5)
        }
        .transition(.opacity)
    }

    /// 底部一级选择栏：直角平铺，选中项使用黄色图标、文字与顶部短横线。
    private var modeBar: some View {
        HStack(spacing: 0) {
            ForEach(EditorMode.allCases) { mode in
                let isSelected = model.activeMode == mode
                Button {
                    switchMode(mode)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .frame(height: 22)
                        Text(mode.title)
                            .appFont(size: 10.5, weight: isSelected ? .bold : .semibold, relativeTo: .caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    .foregroundStyle(isSelected ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: AppDesign.Layout.editorModeBarHeight)
                    .overlay(alignment: .top) {
                        if isSelected {
                            Rectangle()
                                .fill(AppDesign.Palette.accent)
                                .frame(width: 28, height: AppDesign.Layout.indicatorHeight)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel(mode.accessibilityLabel)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("editor-mode-\(mode.rawValue)")
            }
        }
        .padding(.horizontal, 2)
        .background(AppDesign.Palette.dock)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppDesign.Palette.hairline)
                .frame(height: AppDesign.Layout.hairlineWidth)
        }
    }

    // MARK: - Screenshot / UI-test environment

    #if DEBUG
    private func applyScreenshotEnvironmentIfNeeded() async {
        let env = ProcessInfo.processInfo.environment
        guard env["PHOTOAPPLE_SCREENSHOT_MODE"] == "1" else { return }

        if let rawPreset = env["PHOTOAPPLE_AUTO_PRESET"],
           let preset = EditPreset(rawValue: rawPreset) {
            try? await Task.sleep(for: .milliseconds(500))
            model.selectPreset(preset)
            switchMode(.filter)
        }

        if env["PHOTOAPPLE_AUTO_OPEN_CROP"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.crop)
            if let rawVertical = env["PHOTOAPPLE_PERSPECTIVE_VERTICAL"], let vertical = Double(rawVertical) {
                model.setPerspectiveVertical(vertical)
            }
            if let rawHorizontal = env["PHOTOAPPLE_PERSPECTIVE_HORIZONTAL"], let horizontal = Double(rawHorizontal) {
                model.setPerspectiveHorizontal(horizontal)
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_PORTRAIT"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.portrait)
            let style = PortraitPresetKind(rawValue: env["PHOTOAPPLE_PORTRAIT_STYLE"] ?? "natural") ?? .natural
            if model.supportsPortrait {
                model.applyPortraitPreset(style)
            }
            if env["PHOTOAPPLE_PORTRAIT_MAKEUP"] == "1" {
                model.selectedPortraitSection = .makeup
                model.selectedPortraitTool = .lipTint
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_WATERMARK"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            let rawStyle = env["PHOTOAPPLE_WATERMARK_STYLE"] ?? ""
            if let style = WatermarkFrameStyle(rawValue: rawStyle) {
                var settings = model.recipe.watermark
                settings.style = style
                settings.subtitle = env["PHOTOAPPLE_WATERMARK_SUBTITLE"] ?? settings.subtitle
                model.updateWatermark(settings)
            } else if model.recipe.watermark.style == .none {
                var settings = model.recipe.watermark
                settings.style = .white
                model.updateWatermark(settings)
            }
            switchMode(.watermark)
        }

        if env["PHOTOAPPLE_AUTO_OPEN_TEXT"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.text)
            if let text = env["PHOTOAPPLE_OVERLAY_TEXT"], !text.isEmpty {
                model.addOverlay(text: text, color: (OverlayColor(rawValue: env["PHOTOAPPLE_OVERLAY_COLOR"] ?? "") ?? .yellow))
            } else {
                model.addOverlay(text: "周末去看海", color: .white)
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_ADJUST"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.adjust)
            if let rawTool = env["PHOTOAPPLE_ADJUST_TOOL"], let tool = EditTool(rawValue: rawTool) {
                model.selectedTool = tool
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_CURVES"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.curves)
            // 等面板插入动画与首次渲染稳定后再套用预设，避免截图环境读到旧曲线。
            try? await Task.sleep(for: .milliseconds(450))
            if let rawPreset = env["PHOTOAPPLE_CURVE_PRESET"],
               let preset = ToneCurvePreset(rawValue: rawPreset) {
                model.applyCurvePreset(preset)
            } else if model.recipe.curve.isIdentity {
                // 截图模式默认展示一条可辨识的 S 曲线，避免环境变量值解析失败时拍到未调整面板。
                model.applyCurvePreset(.sCurve)
            }
            if let rawChannel = env["PHOTOAPPLE_CURVE_CHANNEL"],
               let channel = CurveChannel(rawValue: rawChannel) {
                model.selectCurveChannel(channel)
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_HSL"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.hsl)
            if let rawBand = env["PHOTOAPPLE_HSL_BAND"],
               let band = HSLBand(rawValue: rawBand) {
                model.selectHSLBand(band)
            }
            let rawHue = Double(env["PHOTOAPPLE_HSL_HUE"] ?? "")
            let rawSaturation = Double(env["PHOTOAPPLE_HSL_SAT"] ?? "")
            let rawLuminance = Double(env["PHOTOAPPLE_HSL_LUM"] ?? "")
            if rawHue != nil || rawSaturation != nil || rawLuminance != nil {
                model.beginHSLEditing()
                if let hue = rawHue { model.setHSLValue(hue, for: .hue) }
                if let saturation = rawSaturation { model.setHSLValue(saturation, for: .saturation) }
                if let luminance = rawLuminance { model.setHSLValue(luminance, for: .luminance) }
                model.endHSLEditing()
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_LOCAL"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.local)
            try? await Task.sleep(for: .milliseconds(350))
            if let rawPreset = env["PHOTOAPPLE_LOCAL_PRESET"],
               let preset = LocalPreset(rawValue: rawPreset) {
                model.applyLocalPreset(preset)
            } else if model.recipe.local.isIdentity {
                model.applyLocalPreset(.brightenSubject)
            }
            if let rawSection = env["PHOTOAPPLE_LOCAL_SECTION"],
               let section = LocalSection(rawValue: rawSection) {
                model.selectLocalSection(section)
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_BACKDROP"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.backdrop)
            let style = BackdropStyle(rawValue: env["PHOTOAPPLE_BACKDROP_STYLE"] ?? "blur") ?? .blur
            model.setBackdropStyle(style)
            if let rawBlur = env["PHOTOAPPLE_BACKDROP_BLUR"], let blur = Double(rawBlur) {
                model.setBackdropBlur(blur)
            }
            if let rawFeather = env["PHOTOAPPLE_BACKDROP_FEATHER"], let feather = Double(rawFeather) {
                model.setBackdropFeather(feather)
            }
        }

        if env["PHOTOAPPLE_AUTO_OPEN_LUT"] == "1" {
            try? await Task.sleep(for: .milliseconds(700))
            switchMode(.lut)
            if let rawProfile = env["PHOTOAPPLE_LUT_PROFILE"],
               let profile = LogProfile(rawValue: rawProfile) {
                model.selectLogProfile(profile)
            }
            if let rawEV = env["PHOTOAPPLE_LOG_EXPOSURE"], let ev = Double(rawEV) {
                model.setLOGValue(.exposure, ev)
            }
            if let rawTemp = env["PHOTOAPPLE_LOG_TEMPERATURE"], let temp = Double(rawTemp) {
                model.setLOGValue(.temperature, temp)
            }
            if let rawTint = env["PHOTOAPPLE_LOG_TINT"], let tint = Double(rawTint) {
                model.setLOGValue(.tint, tint)
            }
            if let rawStrength = env["PHOTOAPPLE_LOG_STRENGTH"], let strength = Double(rawStrength) {
                model.setLOGValue(.strength, strength)
            }
            if let rawTool = env["PHOTOAPPLE_LOG_TOOL"], let tool = LOGTool(rawValue: rawTool) {
                model.selectedLOGTool = tool
            }
            if let lut = env["PHOTOAPPLE_LUT_ID"], !lut.isEmpty, lut != "none" {
                model.selectLUT(lut)
                if let rawIntensity = env["PHOTOAPPLE_LUT_INTENSITY"], let intensity = Double(rawIntensity) {
                    model.setLUTIntensity(intensity)
                }
            }
        }

        // 等主体识别 / 重渲染 / 缩略图生成完成，再通知 CI 截图脚本拍摄。
        for _ in 0..<120 {
            if !model.isLoading && !model.isDetectingBackdrop && !model.isRenderingPreview && model.thumbnailsReady { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        try? await Task.sleep(for: .milliseconds(1200))
        DebugScreenshotMarker.markReady()
    }
    #endif
}

// MARK: - Shared helpers

/// 等比缩放并居中到指定区域。
func aspectFitRect(imageSize: CGSize, inside bounds: CGRect) -> CGRect {
    guard imageSize.width > 1, imageSize.height > 1 else { return bounds }
    let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
    let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    return CGRect(
        x: bounds.midX - size.width / 2,
        y: bounds.midY - size.height / 2,
        width: size.width,
        height: size.height
    )
}

/// 仅在允许时挂载“按住对比原图”手势，避免和文字层拖动冲突。
private struct CompareGestureModifier: ViewModifier {
    let enabled: Bool
    let model: PhotoEditorModel

    func body(content: Content) -> some View {
        if enabled {
            content.gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !model.isComparing, !model.recipe.isIdentity {
                            model.isComparing = true
                        }
                    }
                    .onEnded { _ in
                        model.isComparing = false
                    }
            )
        } else {
            content
        }
    }
}

/// 内联提示条（错误 / 保存成功），取代系统 alert 弹窗。
struct EditorNoticeBanner: View {
    let text: String
    let symbol: String
    let tint: Color
    let actionTitle: String?
    let onAction: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.yellow)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.86))
        .overlay {
            Rectangle().stroke(tint.opacity(0.35), lineWidth: 0.7)
        }
    }
}

/// 编辑器平面布局配色：黑底、直角深色面板与系统黄强调色。
enum EditorPalette {
    static let yellow = AppDesign.Palette.accent
    static let panel = AppDesign.Palette.surface
    static let dock = AppDesign.Palette.dock
    static let hairline = AppDesign.Palette.hairline
    static let softHairline = AppDesign.Palette.softHairline
}

/// 平面文字标签：直角下划线选中态，用于面板内的二级/三级文字菜单。
struct FlatTabButton: View {
    let title: String
    let isSelected: Bool
    var fontSize: CGFloat = 13
    var height: CGFloat = AppDesign.Layout.panelTabHeight
    var underlineWidth: CGFloat? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .appFont(size: fontSize, weight: isSelected ? .bold : .medium, relativeTo: .subheadline)
                .foregroundStyle(isSelected ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 2)
                .frame(minHeight: height)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Rectangle()
                            .fill(AppDesign.Palette.accent)
                            .frame(width: underlineWidth, height: 2)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 平面图标按钮：只保留图标和命中区域，不再使用圆形玻璃底。
struct FlatIconButton: View {
    let systemName: String
    var tint: Color = .white
    var size: CGFloat = AppDesign.Layout.minTap
    var fontSize: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
    }
}

/// 裁剪模式下的三分构图网格。
struct CropGridView: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let w = proxy.size.width
                let h = proxy.size.height
                for index in 1...2 {
                    let x = w * CGFloat(index) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: h))
                    let y = h * CGFloat(index) / 3
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: w, y: y))
                }
            }
            .stroke(.white.opacity(0.55), lineWidth: 0.7)
        }
    }
}