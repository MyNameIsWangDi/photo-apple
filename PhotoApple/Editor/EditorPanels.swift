import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 调整面板

struct AdjustPanel: View {
    let model: PhotoEditorModel

    var body: some View {
        VStack(spacing: 10) {
            if !model.histogram.isEmpty {
                HistogramView(histogram: model.histogram)
                    .frame(height: 32)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(EditTool.allCases) { tool in
                        toolChip(tool)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            sliderRow
            actionRow
        }
    }

    private func toolChip(_ tool: EditTool) -> some View {
        let isSelected = model.selectedTool == tool
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                model.selectedTool = tool
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tool.symbol)
                    .font(.system(size: 15, weight: .semibold))
                Text(tool.title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .frame(width: 54, height: 46)
            .contentShape(.rect(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 13)
        )
        .accessibilityLabel(tool.title)
    }

    private var sliderRow: some View {
        HStack(spacing: 8) {
            Text(model.selectedTool.title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: 42, alignment: .leading)
                .lineLimit(1)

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
            .controlSize(.small)
            .accessibilityLabel(model.selectedTool.title)

            Text(model.selectedTool.displayValue(model.recipe.value(for: model.selectedTool)))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)

            Button {
                model.resetSelectedTool()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(abs(model.recipe.value(for: model.selectedTool) - model.recipe.neutralValue(for: model.selectedTool)) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.recipe.value(for: model.selectedTool) - model.recipe.neutralValue(for: model.selectedTool)) <= 0.0001)
            .accessibilityLabel("重置\(model.selectedTool.title)")
        }
    }

    private var actionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                PanelActionChip(
                    title: "自动增强",
                    symbol: "wand.and.stars",
                    tint: .yellow,
                    disabled: !model.canAutoEnhance
                ) {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.autoEnhance()
                    }
                }
                PanelActionChip(title: "拷贝参数", symbol: "doc.on.doc") {
                    model.copyEdits()
                }
                PanelActionChip(title: "粘贴参数", symbol: "doc.on.clipboard") {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.pasteEdits()
                    }
                }
                PanelActionChip(
                    title: "重置全部",
                    symbol: "arrow.counterclockwise",
                    tint: .red,
                    disabled: model.recipe.isIdentity
                ) {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.resetAll()
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }
}

// MARK: - 滤镜面板

struct FilterPanel: View {
    let model: PhotoEditorModel
    @State private var category: PresetCategory = .all

    private var visiblePresets: [EditPreset] {
        let base: [EditPreset]
        if category == .all {
            base = EditPreset.allCases.filter { $0 != .original }
        } else {
            base = EditPreset.allCases.filter { $0 != .original && $0.category == category }
        }
        return [.original] + base
    }

    var body: some View {
        VStack(spacing: 8) {
            categoryRow

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(visiblePresets) { preset in
                        presetThumbnail(preset)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }

            if model.showsPresetIntensity {
                intensityRow
                    .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 11, weight: .semibold))
                    Text("点选滤镜即可实时预览，选中后可调强度")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.58))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 24)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.showsPresetIntensity)
    }

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(PresetCategory.allCases) { item in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            category = item
                        }
                    } label: {
                        Text(item.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(category == item ? Color.black : Color.white.opacity(0.82))
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        category == item ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                        in: .capsule
                    )
                    // 分类胶囊与滤镜预设可能同名（如“胶片”），补充前缀避免无障碍元素重名。
                    .accessibilityLabel("分类 \(item.title)")
                    .accessibilityAddTraits(category == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func presetThumbnail(_ preset: EditPreset) -> some View {
        let isSelected = preset == .original
            ? (model.activePreset == nil || model.activePreset == .original)
            : (model.activePreset == preset)
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                model.selectPreset(preset)
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let image = model.filterThumbnails[preset] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.yellow, lineWidth: 2.5)
                    }
                }
                .frame(width: 62, height: 62)
                .clipShape(.rect(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.yellow)
                            .background(Circle().fill(.black.opacity(0.55)).padding(2))
                            .padding(3)
                    }
                }

                Text(preset.title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.82))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var intensityRow: some View {
        HStack(spacing: 8) {
            Text("强度")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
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
            .accessibilityLabel("强度")

            Text("\(Int((model.presetIntensity * 100).rounded()))%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - 人像面板

struct PortraitPanel: View {
    let model: PhotoEditorModel

    private var tools: [PortraitTool] {
        PortraitTool.allCases.filter { $0.section == model.selectedPortraitSection }
    }

    var body: some View {
        VStack(spacing: 8) {
            sectionRow

            if !model.supportsPortrait {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.yellow)
                    Text("未检测到人脸，换一张清晰正脸照片试试")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                    Spacer(minLength: 0)
                }
                .frame(height: 54)
                .padding(.horizontal, 4)
            } else if model.selectedPortraitSection == .oneTap {
                oneTapContent
            } else {
                toolContent
            }
        }
        .animation(.snappy(duration: 0.2), value: model.selectedPortraitSection)
        .animation(.snappy(duration: 0.2), value: model.selectedPortraitTool)
    }

    private var sectionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(PortraitSection.allCases) { section in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.selectedPortraitSection = section
                            if section != .oneTap, let first = PortraitTool.allCases.first(where: { $0.section == section }) {
                                model.selectedPortraitTool = first
                            }
                        }
                    } label: {
                        Text(section.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(model.selectedPortraitSection == section ? Color.black : Color.white.opacity(0.85))
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        model.selectedPortraitSection == section
                            ? .regular.tint(.yellow).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                    .accessibilityLabel(section.title)
                    .accessibilityAddTraits(model.selectedPortraitSection == section ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var oneTapContent: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PortraitPresetKind.allCases) { preset in
                        presetCard(preset)
                    }
                    Button {
                        model.resetPortrait()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 15, weight: .semibold))
                            Text("恢复原图")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(model.recipe.hasPortrait ? 0.85 : 0.35))
                        .frame(width: 74, height: 62)
                        .contentShape(.rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                    .disabled(!model.recipe.hasPortrait)
                    .accessibilityLabel("恢复原图")
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            HStack(spacing: 6) {
                Image(systemName: "face.smiling.inverse")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text("检测到 \(model.faceCount) 张人脸 · 一键美颜后可继续微调肤质、五官与美妆")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
        }
    }

    private func presetCard(_ preset: PortraitPresetKind) -> some View {
        let isSelected = model.recipe.portrait == preset.settings
        let label: String = {
            switch preset {
            case .natural: return "一键美颜"
            case .refined: return "精致美颜"
            case .clear: return "清透美颜"
            }
        }()
        return Button {
            model.applyPortraitPreset(preset)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 15, weight: .semibold))
                Text(preset.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Text(preset.subtitle)
                    .font(.system(size: 9, weight: .medium))
                    .opacity(0.78)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .frame(width: 86, height: 62)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var toolContent: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tools) { tool in
                        let isSelected = model.selectedPortraitTool == tool
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectedPortraitTool = tool
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tool.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(tool.title)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.86))
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .accessibilityLabel(tool.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            HStack(spacing: 8) {
                Text(model.selectedPortraitTool.title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 42, alignment: .leading)
                    .lineLimit(1)

                Slider(
                    value: Binding(
                        get: { model.selectedPortraitValue },
                        set: { model.updatePortraitTool($0) }
                    ),
                    in: model.selectedPortraitTool.range
                )
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel(model.selectedPortraitTool.title)

                Text(model.selectedPortraitTool.displayValue(model.selectedPortraitValue))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()
                    .frame(width: 38, alignment: .trailing)

                Button {
                    model.resetSelectedPortraitTool()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(abs(model.selectedPortraitValue - model.selectedPortraitTool.neutralValue) > 0.0001 ? 1 : 0.3)
                .disabled(abs(model.selectedPortraitValue - model.selectedPortraitTool.neutralValue) <= 0.0001)
                .accessibilityLabel("重置\(model.selectedPortraitTool.title)")
            }

            if model.selectedPortraitTool == .lipTint {
                lipColorRow
            } else if model.selectedPortraitTool == .blush {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.55))
                    Text("腮红会按每张人脸的颧骨位置自动贴合，强度越高气色越明显")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(height: 24)
            }
        }
    }

    private var lipColorRow: some View {
        HStack(spacing: 8) {
            Text("色号")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.68))
            ForEach(LipColor.allCases) { color in
                let isSelected = model.recipe.portrait.lipColor == color
                Button {
                    var settings = model.recipe.portrait
                    settings.lipColor = color
                    model.updatePortrait(settings)
                } label: {
                    Circle()
                        .fill(Color(uiColor: UIColor(ciColor: color.ciColor)))
                        .frame(width: 22, height: 22)
                        .overlay {
                            if isSelected {
                                Circle().stroke(Color.white, lineWidth: 2)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("口红色号 \(color.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .frame(height: 30)
    }
}

// MARK: - 裁剪面板

struct CropPanel: View {
    let model: PhotoEditorModel

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(CropAspect.allCases) { aspect in
                        let isSelected = model.recipe.cropAspect == aspect
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.setCropAspect(aspect)
                            }
                        } label: {
                            Text(aspect.title)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.85))
                                .padding(.horizontal, 11)
                                .frame(height: 28)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .accessibilityLabel(aspect.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            HStack(spacing: 8) {
                Text("拉直")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 30, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { model.recipe.straighten },
                        set: { model.setStraighten($0) }
                    ),
                    in: -15...15,
                    onEditingChanged: { editing in
                        if editing {
                            model.beginCropEditing()
                        } else {
                            model.endCropEditing()
                        }
                    }
                )
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel("拉直")

                Text(String(format: "%+.0f°", model.recipe.straighten))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)

                Button {
                    model.resetStraighten()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(abs(model.recipe.straighten) > 0.001 ? 1 : 0.3)
                .disabled(abs(model.recipe.straighten) <= 0.001)
                .accessibilityLabel("拉直归零")
            }

            HStack(spacing: 6) {
                PanelActionChip(title: "旋转 90°", symbol: "rotate.right") {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.rotateClockwise()
                    }
                }
                PanelActionChip(
                    title: "水平翻转",
                    symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    tint: model.recipe.flipHorizontal ? .yellow : .white
                ) {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.toggleFlipHorizontal()
                    }
                }
                PanelActionChip(
                    title: "还原裁剪",
                    symbol: "arrow.counterclockwise",
                    tint: .red,
                    disabled: !model.recipe.hasCropOrRotation
                ) {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.resetCropAndRotation()
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 水印边框面板

struct WatermarkPanel: View {
    let model: PhotoEditorModel

    private var settings: WatermarkSettings { model.recipe.watermark }

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WatermarkFrameStyle.allCases) { style in
                        let isSelected = settings.style == style
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.setWatermarkStyle(style)
                            }
                        } label: {
                            Text(style.title)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.85))
                                .padding(.horizontal, 11)
                                .frame(height: 28)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .accessibilityLabel(style.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            if settings.isEnabled {
                enabledControls
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.inset.filled")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.yellow)
                    Text("选择一种边框或水印风格，即可在画布上实时预览")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer(minLength: 0)
                }
                .frame(height: 46)
                .padding(.horizontal, 4)
            }
        }
        .animation(.snappy(duration: 0.22), value: settings.style)
    }

    private var enabledControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "eye")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.green)
                Text("实时预览")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer(minLength: 0)
                Button {
                    withAnimation(.snappy) {
                        model.updateWatermark(WatermarkSettings(style: settings.style))
                    }
                } label: {
                    Label("恢复默认", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("恢复默认水印设置")
            }

            HStack(spacing: 6) {
                compactField(placeholder: "品牌 / 署名", text: textBinding)
                    .accessibilityLabel("水印文字")
                compactField(placeholder: "副标题 / 地点", text: subtitleBinding)
                    .accessibilityLabel("副标题")
            }

            HStack(spacing: 6) {
                miniToggle(title: "日期", symbol: "calendar", isOn: settings.showDate) {
                    var updated = settings
                    updated.showDate.toggle()
                    model.updateWatermark(updated)
                }
                .accessibilityLabel("显示日期")

                Spacer(minLength: 0)

                ForEach([WatermarkAlignment.left, .center, .right], id: \.self) { alignment in
                    let isSelected = settings.alignment == alignment
                    Button {
                        var updated = settings
                        updated.alignment = alignment
                        model.updateWatermark(updated)
                    } label: {
                        Image(systemName: alignmentSymbol(alignment))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.78))
                            .frame(width: 34, height: 26)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                        in: .capsule
                    )
                    .accessibilityLabel(alignment.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            compactSliderRow(
                title: "边框",
                value: Binding(
                    get: { settings.borderWidth },
                    set: { newValue in
                        var updated = settings
                        updated.borderWidth = newValue
                        model.updateWatermark(updated)
                    }
                ),
                range: 0.03...0.12,
                display: "\(Int((settings.borderWidth * 100).rounded()))"
            )

            compactSliderRow(
                title: "字号",
                value: Binding(
                    get: { settings.fontSize },
                    set: { newValue in
                        var updated = settings
                        updated.fontSize = newValue
                        model.updateWatermark(updated)
                    }
                ),
                range: 0.018...0.06,
                display: "\(Int((settings.fontSize * 100).rounded()))"
            )
        }
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { model.recipe.watermark.text },
            set: { newValue in
                var updated = model.recipe.watermark
                updated.text = String(newValue.prefix(30))
                model.updateWatermark(updated)
            }
        )
    }

    private var subtitleBinding: Binding<String> {
        Binding(
            get: { model.recipe.watermark.subtitle },
            set: { newValue in
                var updated = model.recipe.watermark
                updated.subtitle = String(newValue.prefix(36))
                model.updateWatermark(updated)
            }
        )
    }

    private func compactField(placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.white.opacity(0.10), in: .rect(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .stroke(.white.opacity(0.14), lineWidth: 0.7)
            }
    }

    private func miniToggle(title: String, symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(isOn ? Color.yellow : Color.white.opacity(0.72))
            .padding(.horizontal, 9)
            .frame(height: 26)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func compactSliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        display: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 30, alignment: .leading)
            Slider(value: value, in: range)
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel(title)
            Text(display)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .monospacedDigit()
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func alignmentSymbol(_ alignment: WatermarkAlignment) -> String {
        switch alignment {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }
}

// MARK: - 文字与贴纸面板

struct TextPanel: View {
    let model: PhotoEditorModel
    @Binding var draftText: String

    var body: some View {
        VStack(spacing: 8) {
            addRow
            stickerRow

            if let selected = model.selectedOverlay {
                selectedEditor(selected)
                    .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 11, weight: .semibold))
                    Text("添加文字或贴纸后，可在画面中拖动、双指缩放与旋转")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(height: 38)
                .padding(.horizontal, 2)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.selectedOverlayID)
    }

    private var addRow: some View {
        HStack(spacing: 6) {
            TextField("输入文字…", text: $draftText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(addDraft)
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(.white.opacity(0.10), in: .rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.white.opacity(0.14), lineWidth: 0.7)
                }
                .accessibilityLabel("输入文字")

            Button(action: addDraft) {
                Text("添加")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .white.opacity(0.42) : .black)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(
                draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? .regular
                    : .regular.tint(.yellow).interactive(),
                in: .capsule
            )
            .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("添加文字")
        }
    }

    private func addDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = model.addOverlay(text: trimmed)
        draftText = ""
    }

    private var stickerRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(StickerPreset.all) { preset in
                    Button {
                        _ = model.addOverlay(text: preset.emoji, isSticker: true)
                    } label: {
                        Text(preset.emoji)
                            .font(.system(size: 20))
                            .frame(width: 40, height: 36)
                            .contentShape(.rect(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 11))
                    .accessibilityLabel("贴纸 \(preset.title)")
                    .accessibilityIdentifier("sticker-\(preset.id)")
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private func selectedEditor(_ overlay: TextOverlay) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                TextField(
                    "文字内容",
                    text: overlayTextBinding(overlay.id)
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(.white.opacity(0.10), in: .rect(cornerRadius: 11))
                .accessibilityLabel("选中图层文字")

                Button {
                    model.duplicateSelectedOverlay()
                } label: {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("复制图层")

                Button {
                    model.deleteSelectedOverlay()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.red)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("删除图层")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(OverlayFontStyle.allCases) { style in
                        let isSelected = overlay.fontStyle == style
                        Button {
                            model.mutateOverlay(id: overlay.id, commit: true) { $0.fontStyle = style }
                        } label: {
                            Text(style.title)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.84))
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .accessibilityLabel(style.title)
                    }

                    Divider()
                        .frame(height: 18)
                        .overlay(.white.opacity(0.2))
                        .padding(.horizontal, 2)

                    Button {
                        model.mutateOverlay(id: overlay.id, commit: true) { $0.hasBackground.toggle() }
                    } label: {
                        Label("底色", systemImage: overlay.hasBackground ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(overlay.hasBackground ? Color.yellow : Color.white.opacity(0.8))
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel("文字底色")
                }
                .padding(.horizontal, 2)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(OverlayColor.allCases) { color in
                        let isSelected = overlay.color == color
                        Button {
                            model.mutateOverlay(id: overlay.id, commit: true) { $0.color = color }
                        } label: {
                            Circle()
                                .fill(Color(uiColor: color.uiColor))
                                .frame(width: 22, height: 22)
                                .overlay {
                                    if isSelected {
                                        Circle().stroke(Color.white, lineWidth: 2)
                                    }
                                }
                                .frame(width: 30, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("颜色 \(color.title)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
            }

            overlaySlider(
                title: "字号",
                value: overlay.fontSize,
                range: 0.035...0.20,
                id: overlay.id
            ) { current, newValue in
                current.fontSize = newValue
            }

            overlaySlider(
                title: "旋转",
                value: overlay.rotationDegrees,
                range: -45...45,
                id: overlay.id
            ) { current, newValue in
                current.rotationDegrees = newValue
            }
        }
    }

    private func overlayTextBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { model.recipe.overlays.first(where: { $0.id == id })?.text ?? "" },
            set: { newValue in
                model.beginOverlayEditing()
                model.mutateOverlay(id: id) { $0.text = newValue }
            }
        )
    }

    private func overlaySlider(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        id: UUID,
        apply: @escaping (inout TextOverlay, Double) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 30, alignment: .leading)
            Slider(
                value: Binding(
                    get: {
                        model.recipe.overlays.first(where: { $0.id == id }).map {
                            title == "字号" ? $0.fontSize : $0.rotationDegrees
                        } ?? value
                    },
                    set: { newValue in
                        model.beginOverlayEditing()
                        model.mutateOverlay(id: id) { apply(&$0, newValue) }
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginOverlayEditing()
                    } else {
                        model.endOverlayEditing()
                    }
                }
            )
            .tint(.yellow)
            .controlSize(.small)
            .accessibilityLabel(title)

            Text(title == "字号" ? "\(Int((value * 100).rounded()))" : String(format: "%+.0f°", value))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
    }

}

// MARK: - 画布文字/贴纸交互层

struct OverlayCanvasLayer: View {
    let model: PhotoEditorModel
    let imageRect: CGRect
    let canvasSize: CGSize
    let isInteractive: Bool

    var body: some View {
        ZStack {
            ForEach(model.recipe.overlays) { overlay in
                OverlayCanvasItem(
                    model: model,
                    overlay: overlay,
                    imageRect: imageRect,
                    isInteractive: isInteractive,
                    isSelected: isInteractive && model.selectedOverlayID == overlay.id
                )
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .allowsHitTesting(isInteractive)
    }
}

private struct OverlayCanvasItem: View {
    let model: PhotoEditorModel
    let overlay: TextOverlay
    let imageRect: CGRect
    let isInteractive: Bool
    let isSelected: Bool

    @State private var dragStart: OverlayPosition?
    @State private var scaleStart: Double?
    @State private var rotationStart: Double?

    var body: some View {
        let shortSide = max(1, min(imageRect.width, imageRect.height))
        let fontSize = max(10, shortSide * CGFloat(overlay.fontSize) * (overlay.isSticker ? 1.12 : 1.0))

        Text(overlay.text)
            .font(.system(size: fontSize, weight: overlay.isSticker ? .regular : .bold, design: overlay.fontStyle.swiftUIDesign))
            .foregroundStyle(Color(uiColor: overlay.color.uiColor))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, overlay.hasBackground ? fontSize * 0.42 : 2)
            .padding(.vertical, overlay.hasBackground ? fontSize * 0.22 : 2)
            .background {
                if overlay.hasBackground {
                    Capsule().fill(Color.black.opacity(0.60))
                }
            }
            .shadow(color: overlay.hasBackground ? .clear : .black.opacity(0.42), radius: fontSize * 0.12, x: 0, y: fontSize * 0.04)
            .frame(maxWidth: imageRect.width * 0.86)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.yellow, lineWidth: 1.5)
                        .padding(-6)
                }
            }
            .rotationEffect(.degrees(overlay.rotationDegrees))
            .position(
                x: imageRect.minX + CGFloat(overlay.position.x) * imageRect.width,
                y: imageRect.minY + CGFloat(overlay.position.y) * imageRect.height
            )
            .contentShape(.rect)
            .onTapGesture {
                guard isInteractive else { return }
                model.selectOverlay(overlay.id)
            }
            .gesture(dragGesture)
            .simultaneousGesture(scaleGesture)
            .simultaneousGesture(rotateGesture)
            .accessibilityLabel("画布图层：\(overlay.text)")
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isInteractive, imageRect.width > 1, imageRect.height > 1 else { return }
                if dragStart == nil {
                    model.selectOverlay(overlay.id)
                    model.beginOverlayEditing()
                    dragStart = overlay.position
                }
                guard let start = dragStart else { return }
                let nx = start.x + Double(value.translation.width / imageRect.width)
                let ny = start.y + Double(value.translation.height / imageRect.height)
                model.mutateOverlay(id: overlay.id) { current in
                    current.position = OverlayPosition(x: nx, y: ny)
                }
            }
            .onEnded { _ in
                guard dragStart != nil else { return }
                dragStart = nil
                model.endOverlayEditing()
            }
    }

    private var scaleGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard isInteractive, isSelected else { return }
                if scaleStart == nil {
                    model.beginOverlayEditing()
                    scaleStart = overlay.fontSize
                }
                guard let start = scaleStart else { return }
                let newSize = min(max(start * Double(value.magnification), 0.035), 0.20)
                model.mutateOverlay(id: overlay.id) { current in
                    current.fontSize = newSize
                }
            }
            .onEnded { _ in
                guard scaleStart != nil else { return }
                scaleStart = nil
                model.endOverlayEditing()
            }
    }

    private var rotateGesture: some Gesture {
        RotateGesture()
            .onChanged { value in
                guard isInteractive, isSelected else { return }
                if rotationStart == nil {
                    model.beginOverlayEditing()
                    rotationStart = overlay.rotationDegrees
                }
                guard let start = rotationStart else { return }
                let degrees = start + Double(value.rotation.degrees)
                model.mutateOverlay(id: overlay.id) { current in
                    current.rotationDegrees = min(max(degrees, -45), 45)
                }
            }
            .onEnded { _ in
                guard rotationStart != nil else { return }
                rotationStart = nil
                model.endOverlayEditing()
            }
    }
}

// MARK: - LUT 与 LOG 面板

struct LUTPanel: View {
    let model: PhotoEditorModel
    @State private var showsImporter = false

    private static var cubeTypes: [UTType] {
        if let cube = UTType(filenameExtension: "cube") {
            return [cube, .plainText, .data]
        }
        return [.plainText, .data]
    }

    var body: some View {
        VStack(spacing: 7) {
            logHeader
            logProfileRow

            if let profile = model.recipe.logProfile {
                Text("\(profile.title) · \(profile.summary)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                logControlRow
                logSliderRow
            } else {
                Text("拍摄 Log 素材后选择对应曲线，将灰平画面还原为 Rec.709 再叠加创意 LUT")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }

            Divider()
                .overlay(.white.opacity(0.20))
                .padding(.vertical, 1)

            lutHeader
            lutThumbnailRow

            if model.recipe.lutID != nil {
                lutIntensityRow
            }

            if let url = model.exportedCubeURL {
                exportShareRow(url: url)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.recipe.logProfile)
        .animation(.snappy(duration: 0.2), value: model.recipe.lutID)
        .animation(.snappy(duration: 0.2), value: model.exportedCubeURL)
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: Self.cubeTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    model.importLUT(from: url)
                }
            case .failure(let error):
                model.errorMessage = "选择 LUT 文件失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: LOG section

    private var logHeader: some View {
        HStack(spacing: 6) {
            Label("LOG 还原", systemImage: "waveform.path.ecg.rectangle")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
            if let profile = model.recipe.logProfile {
                Text("→ Rec.709")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.yellow.opacity(0.95))
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(.yellow.opacity(0.14), in: .capsule)
            }
            Spacer(minLength: 0)
            if model.recipe.hasProColorLook || model.recipe.logProfile != nil {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.resetLUTAndLog()
                    }
                } label: {
                    Text("重置 LUT/LOG")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lut-reset")
            }
        }
        .padding(.horizontal, 2)
    }

    private var logProfileRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                logChip(title: "关闭", subtitle: "普通素材", selected: model.recipe.logProfile == nil, identifier: "log-chip-none") {
                    model.selectLogProfile(nil)
                }
                ForEach(LogProfile.allCases) { profile in
                    logChip(
                        title: profile.shortTitle,
                        subtitle: profile.gamut,
                        selected: model.recipe.logProfile == profile,
                        identifier: "log-chip-\(profile.rawValue)"
                    ) {
                        model.selectLogProfile(profile)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private func logChip(title: String, subtitle: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .opacity(0.72)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.86))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 11)
        )
        .accessibilityLabel("LOG \(title)")
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var logControlRow: some View {
        HStack(spacing: 6) {
            ForEach(LOGTool.allCases) { tool in
                let selected = model.selectedLOGTool == tool
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.selectedLOGTool = tool
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 10, weight: .semibold))
                        Text(tool.shortTitle)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        Text(tool.displayValue(tool.value(in: model.recipe)))
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .opacity(0.8)
                    }
                    .foregroundStyle(selected ? Color.black : Color.white.opacity(0.86))
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    selected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                    in: .capsule
                )
                .accessibilityLabel("LOG \(tool.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
    }

    private var logSliderRow: some View {
        HStack(spacing: 8) {
            Text(model.selectedLOGTool.shortTitle)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: 34, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { model.selectedLOGValue },
                    set: { model.setLOGTool($0) }
                ),
                in: model.selectedLOGTool.range
            )
            .tint(.yellow)
            .controlSize(.small)
            .accessibilityLabel("LOG \(model.selectedLOGTool.title)")

            Text(model.selectedLOGTool.displayValue(model.selectedLOGValue))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)

            Button {
                model.resetLOGTool()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) <= 0.0001)
            .accessibilityLabel("重置 LOG \(model.selectedLOGTool.title)")
        }
        .padding(.horizontal, 2)
    }

    // MARK: LUT section

    private var lutHeader: some View {
        HStack(spacing: 6) {
            Label("创意 LUT", systemImage: "cube.transparent")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
            if let item = model.selectedLUTItem {
                Text(item.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                showsImporter = true
            } label: {
                Label("导入 .cube", systemImage: "plus")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityIdentifier("lut-import")
            .accessibilityLabel("导入 LUT")

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.exportLookCube()
                }
            } label: {
                Label("导出 .cube", systemImage: "square.and.arrow.up")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(model.recipe.isIdentity ? .white.opacity(0.35) : .yellow)
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .disabled(model.recipe.isIdentity)
            .accessibilityIdentifier("lut-export")
            .accessibilityLabel("导出当前调色为 LUT")
        }
        .padding(.horizontal, 2)
    }

    private var lutThumbnailRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                lutThumbnail(
                    id: nil,
                    title: "原片",
                    image: model.filterThumbnails[.original],
                    isSelected: model.recipe.lutID == nil,
                    isImported: false,
                    identifier: "lut-thumb-none"
                )
                ForEach(model.lutItems) { item in
                    lutThumbnail(
                        id: item.id,
                        title: item.title,
                        image: model.lutThumbnails[item.id],
                        isSelected: model.recipe.lutID == item.id,
                        isImported: item.importedID != nil,
                        identifier: "lut-thumb-\(item.id)"
                    )
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func lutThumbnail(
        id: String?,
        title: String,
        image: UIImage?,
        isSelected: Bool,
        isImported: Bool,
        identifier: String
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                model.selectLUT(id)
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 13)
                            .stroke(Color.yellow, lineWidth: 2.5)
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(.rect(cornerRadius: 13))
                .overlay(alignment: .topLeading) {
                    if isImported {
                        Text("导入")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.88), in: .capsule)
                            .padding(3)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.yellow)
                            .background(Circle().fill(.black.opacity(0.55)).padding(2))
                            .padding(3)
                    }
                }

                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.82))
                    .lineLimit(1)
                    .frame(maxWidth: 66)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var lutIntensityRow: some View {
        HStack(spacing: 8) {
            Text("强度")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 30, alignment: .leading)

            Slider(
                value: Binding(
                    get: { model.recipe.lutIntensity },
                    set: { model.setLUTIntensity($0) }
                ),
                in: 0...1
            )
            .tint(.yellow)
            .controlSize(.small)
            .accessibilityLabel("LUT 强度")
            .accessibilityIdentifier("lut-intensity")

            Text("\(Int((model.recipe.lutIntensity * 100).rounded()))%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)

            Button {
                model.setLUTIntensity(1)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(abs(model.recipe.lutIntensity - 1) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.recipe.lutIntensity - 1) <= 0.0001)
            .accessibilityLabel("重置 LUT 强度")

            if let item = model.selectedLUTItem, let importedID = item.importedID {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.deleteImportedLUT(importedID)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.red.opacity(0.9))
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("移除导入的 LUT")
                .accessibilityIdentifier("lut-delete-imported")
            }
        }
        .padding(.horizontal, 2)
    }

    private func exportShareRow(url: URL) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.green)
            Text(url.lastPathComponent)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
            Spacer(minLength: 0)
            ShareLink(item: url) {
                Label("分享", systemImage: "square.and.arrow.up")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityIdentifier("lut-share")
            Button {
                model.clearExportedCube()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起导出结果")
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - 通用小组件

struct PanelActionChip: View {
    let title: String
    let symbol: String
    var tint: Color = .white
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(disabled ? tint.opacity(0.35) : tint)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
        .accessibilityLabel(title)
    }
}

private extension OverlayFontStyle {
    var swiftUIDesign: Font.Design {
        switch self {
        case .sans: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .mono: return .monospaced
        }
    }
}