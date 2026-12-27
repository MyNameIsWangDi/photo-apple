@preconcurrency import Photos
import SwiftUI

struct PhotoEditorView: View {
    let asset: PHAsset

    @State private var model: PhotoEditorModel
    @State private var showCropSheet = false
    @State private var showWatermarkSheet = false
    @State private var showPortraitSheet = false
    @Environment(\.dismiss) private var dismiss

    init(asset: PHAsset) {
        self.asset = asset
        _model = State(initialValue: PhotoEditorModel(asset: asset))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 10) {
                Spacer(minLength: 0)
                canvas
                Spacer(minLength: 0)
                controlsPanel
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }

            VStack {
                topBar
                Spacer()
            }

            if let status = model.statusMessage {
                Text(status)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 330)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }

            if model.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .animation(.snappy(duration: 0.25), value: model.statusMessage)
        .preferredColorScheme(.dark)
        .task {
            await model.load()
            #if DEBUG
            if ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_CROP"] == "1" {
                try? await Task.sleep(for: .seconds(1))
                showCropSheet = true
            }
            if ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_WATERMARK"] == "1" {
                try? await Task.sleep(for: .seconds(1))
                let rawStyle = ProcessInfo.processInfo.environment["PHOTOAPPLE_WATERMARK_STYLE"] ?? ""
                if let style = WatermarkFrameStyle(rawValue: rawStyle) {
                    var settings = model.recipe.watermark
                    settings.style = style
                    model.updateWatermark(settings)
                } else if model.recipe.watermark.style == .none {
                    var settings = model.recipe.watermark
                    settings.style = .white
                    model.updateWatermark(settings)
                }
                showWatermarkSheet = true
            }
            if ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_PORTRAIT"] == "1" {
                try? await Task.sleep(for: .seconds(1))
                if model.supportsPortrait {
                    model.applyOneTapBeauty()
                }
                showPortraitSheet = true
            }
            if let rawPreset = ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_PRESET"],
               let preset = EditPreset(rawValue: rawPreset) {
                try? await Task.sleep(for: .milliseconds(600))
                model.selectPreset(preset)
            }
            #endif
        }
        .task(id: model.statusMessage) {
            guard model.statusMessage != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if Task.isCancelled { return }
            model.statusMessage = nil
        }
        .alert("提示", isPresented: alertBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? model.savedMessage ?? "")
        }
        .sheet(isPresented: $showCropSheet) {
            CropRotateSheet(model: model)
        }
        .sheet(isPresented: $showWatermarkSheet) {
            WatermarkSheet(model: model)
        }
        .sheet(isPresented: $showPortraitSheet) {
            PortraitSheet(model: model)
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil || model.savedMessage != nil },
            set: { newValue in
                if !newValue {
                    model.errorMessage = nil
                    model.savedMessage = nil
                }
            }
        )
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            GlassIconButton(systemName: "xmark", size: 42) {
                dismiss()
            }
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("editor-close")

            GlassIconButton(systemName: "arrow.uturn.backward", size: 42) {
                model.undo()
            }
            .opacity(model.canUndo ? 1 : 0.35)
            .disabled(!model.canUndo)
            .accessibilityLabel("撤销")

            GlassIconButton(systemName: "arrow.uturn.forward", size: 42) {
                model.redo()
            }
            .opacity(model.canRedo ? 1 : 0.35)
            .disabled(!model.canRedo)
            .accessibilityLabel("重做")

            Spacer()

            Button {
                Task { await model.toggleFavorite() }
            } label: {
                Image(systemName: model.isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(model.isFavorite ? Color.yellow : Color.white)
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(model.isFavorite ? "取消收藏" : "收藏")

            Menu {
                Button {
                    withAnimation(.snappy) {
                        model.autoEnhance()
                    }
                } label: {
                    Label("自动增强", systemImage: "wand.and.stars")
                }
                .disabled(!model.canAutoEnhance)

                Divider()

                Button {
                    model.copyEdits()
                } label: {
                    Label("拷贝编辑参数", systemImage: "doc.on.doc")
                }
                Button {
                    withAnimation(.snappy) {
                        model.pasteEdits()
                    }
                } label: {
                    Label("粘贴编辑参数", systemImage: "doc.on.clipboard")
                }

                Divider()

                Button(role: .destructive) {
                    withAnimation(.snappy) {
                        model.resetAll()
                    }
                } label: {
                    Label("重置全部", systemImage: "arrow.counterclockwise")
                }
                .disabled(model.recipe.isIdentity)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("更多编辑操作")

            Button {
                Task { await model.saveCopy() }
            } label: {
                if model.isSaving {
                    ProgressView().controlSize(.small)
                } else {
                    Text(model.isLivePhoto ? "保存实况" : "保存副本")
                }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.glassProminent)
            .tint(.yellow)
            .disabled(model.isSaving || model.isLoading)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    // MARK: - Canvas

    private var canvas: some View {
        Group {
            if let image = model.isComparing ? model.originalImage : (model.previewImage ?? model.originalImage) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 16))
                    .padding(.horizontal, 10)
            } else {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if model.isComparing {
                Text("原图")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 12)
            } else if !model.recipe.isIdentity {
                Text("按住画面对比原图")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.35), in: .capsule)
                    .padding(.bottom, 8)
            }
        }
        .contentShape(.rect)
        .gesture(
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
    }

    // MARK: - Controls

    private var controlsPanel: some View {
        VStack(spacing: 12) {
            if !model.histogram.isEmpty {
                HistogramView(histogram: model.histogram)
            }

            presetRow

            if model.showsPresetIntensity {
                presetIntensityRow
            }

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)

            toolRow
            sliderRow
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    private var presetIntensityRow: some View {
        HStack(spacing: 10) {
            Text("强度")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 28, alignment: .leading)

            Slider(
                value: Binding(
                    get: { model.presetIntensity },
                    set: { model.setPresetIntensity($0) }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if editing {
                        model.beginPresetIntensityEditing()
                    } else {
                        model.endPresetIntensityEditing()
                    }
                }
            )
            .tint(.yellow)
            .controlSize(.small)

            Text("\(Int((model.presetIntensity * 100).rounded()))%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 4)
    }

    private var presetRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                autoEnhanceChip

                ForEach(EditPreset.allCases) { preset in
                    presetChip(preset)
                }

                if !model.recipe.isIdentity {
                    Button {
                        withAnimation(.snappy) {
                            model.resetAll()
                        }
                    } label: {
                        Text("重置全部")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var autoEnhanceChip: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) {
                model.autoEnhance()
            }
        } label: {
            Label("自动", systemImage: "wand.and.stars")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.yellow)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .disabled(!model.canAutoEnhance)
        .accessibilityLabel("自动增强")
    }

    private func presetChip(_ preset: EditPreset) -> some View {
        let isSelected = model.activePreset == preset
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                model.selectPreset(preset)
            }
        } label: {
            Text(preset.title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.black : Color.white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(), in: .capsule)
    }

    private var toolRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                portraitButton
                cropButton
                watermarkButton

                ForEach(EditTool.allCases) { tool in
                    toolButton(tool)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var portraitButton: some View {
        let isActive = model.recipe.hasPortrait
        return Button {
            showPortraitSheet = true
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 16, weight: .semibold))
                Text("人像")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isActive ? Color.black : Color.white)
            .frame(width: 56, height: 52)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isActive
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityLabel("人像精修")
    }

    private var cropButton: some View {
        let isActive = model.recipe.hasCropOrRotation
        return Button {
            showCropSheet = true
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "crop.rotate")
                    .font(.system(size: 16, weight: .semibold))
                Text("裁剪")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isActive ? Color.black : Color.white)
            .frame(width: 56, height: 52)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isActive
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityLabel("裁剪与旋转")
    }

    private var watermarkButton: some View {
        let isActive = model.recipe.watermark.isEnabled
        return Button {
            showWatermarkSheet = true
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "text.below.photo")
                    .font(.system(size: 16, weight: .semibold))
                Text("水印边框")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isActive ? Color.black : Color.white)
            .frame(width: 62, height: 52)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isActive
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityLabel("添加水印边框")
    }

    private func toolButton(_ tool: EditTool) -> some View {
        let isSelected = model.selectedTool == tool
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                model.selectedTool = tool
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tool.symbol)
                    .font(.system(size: 16, weight: .semibold))
                Text(tool.title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .frame(width: 56, height: 52)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityLabel(tool.title)
    }

    private var sliderRow: some View {
        HStack(spacing: 12) {
            Image(systemName: model.selectedTool.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.yellow)
                .frame(width: 22)

            Slider(
                value: Binding(
                    get: { model.recipe.value(for: model.selectedTool) },
                    set: { model.setSelectedValue($0) }
                ),
                in: model.selectedTool.range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginSliderEdit()
                    } else {
                        model.endSliderEdit()
                    }
                }
            )
            .tint(.yellow)

            Text(model.selectedTool.displayValue(model.recipe.value(for: model.selectedTool)))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.9))
                .monospacedDigit()
                .frame(width: 62, alignment: .trailing)

            Button {
                withAnimation(.snappy) {
                    model.resetSelectedTool()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("重置当前参数")
        }
    }
}

// MARK: - Luminance histogram

struct HistogramView: View {
    let histogram: [Double]

    var body: some View {
        Canvas { context, size in
            guard histogram.count > 1 else { return }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            let step = size.width / CGFloat(histogram.count - 1)
            for (index, value) in histogram.enumerated() {
                let x = CGFloat(index) * step
                let clamped = CGFloat(min(max(value, 0), 1))
                let y = size.height * (1 - clamped)
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.8), Color.yellow.opacity(0.55)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
        }
        .frame(height: 46)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.black.opacity(0.28), in: .rect(cornerRadius: 10))
        .accessibilityLabel("亮度直方图")
    }
}

// MARK: - Crop & rotate sheet

struct CropRotateSheet: View {
    let model: PhotoEditorModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("裁剪与旋转")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { dismiss() }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.glassProminent)
                    .tint(.yellow)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            Group {
                if let image = model.previewImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 12))
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)

            VStack(spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CropAspect.allCases) { aspect in
                            aspectChip(aspect)
                        }
                    }
                    .padding(.vertical, 2)
                }

                HStack(spacing: 10) {
                    actionButton(title: "旋转 90°", symbol: "rotate.right") {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.rotateClockwise()
                        }
                        Haptics.impact(.light)
                    }
                    actionButton(
                        title: "水平翻转",
                        symbol: "arrow.left.and.right",
                        isActive: model.recipe.flipHorizontal
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.toggleFlipHorizontal()
                        }
                        Haptics.impact(.light)
                    }
                    actionButton(title: "还原", symbol: "arrow.counterclockwise") {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.resetCropAndRotation()
                        }
                        Haptics.impact(.light)
                    }
                    .opacity(model.recipe.hasCropOrRotation ? 1 : 0.4)
                    .disabled(!model.recipe.hasCropOrRotation)
                }
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.yellow)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func aspectChip(_ aspect: CropAspect) -> some View {
        let isSelected = model.recipe.cropAspect == aspect
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                model.setCropAspect(aspect)
            }
            Haptics.selection()
        } label: {
            Text(aspect.title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.black : Color.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .capsule
        )
    }

    private func actionButton(
        title: String,
        symbol: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(isActive ? Color.black : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isActive
                ? .regular.tint(.yellow).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
    }
}