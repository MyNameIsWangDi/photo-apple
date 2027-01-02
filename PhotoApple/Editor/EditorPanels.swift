import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 调整面板

struct AdjustPanel: View {
    let model: PhotoEditorModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 24) {
                        ForEach(EditTool.allCases) { tool in
                            FlatTabButton(title: tool.title, isSelected: model.selectedTool == tool) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    model.selectedTool = tool
                                }
                            }
                            .accessibilityLabel(tool.title)
                            .id(tool.id)
                        }
                    }
                    .padding(.horizontal, AppDesign.Spacing.xl)
                    .frame(height: AppDesign.Layout.panelTabHeight)
                }
                .onAppear {
                    proxy.scrollTo(model.selectedTool.id, anchor: .center)
                }
                .onChange(of: model.selectedTool) { _, tool in
                    withAnimation(.snappy(duration: 0.2)) {
                        proxy.scrollTo(tool.id, anchor: .center)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }

            VStack(spacing: 8) {
                if !model.histogram.isEmpty {
                    HistogramView(
                        histogram: model.histogram,
                        red: model.redHistogram,
                        green: model.greenHistogram,
                        blue: model.blueHistogram
                    )
                    .frame(height: 34)
                }

                sliderRow
                actionRow
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }

    private var sliderRow: some View {
        HStack(spacing: 10) {
            Text(model.selectedTool.title)
                .appFont(size: 12, weight: .semibold, relativeTo: .caption)
                .foregroundStyle(AppDesign.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(width: 60, alignment: .leading)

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
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel(model.selectedTool.title)

            Text(model.selectedTool.displayValue(model.recipe.value(for: model.selectedTool)))
                .appFont(size: 12, weight: .semibold, relativeTo: .caption, design: .monospaced)
                .foregroundStyle(AppDesign.Palette.accent)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 60, alignment: .trailing)

            Button {
                model.resetSelectedTool()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppDesign.Palette.textSecondary)
                    .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                    .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle())
            .opacity(abs(model.recipe.value(for: model.selectedTool) - model.recipe.neutralValue(for: model.selectedTool)) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.recipe.value(for: model.selectedTool) - model.recipe.neutralValue(for: model.selectedTool)) <= 0.0001)
            .accessibilityLabel("重置\(model.selectedTool.title)")
        }
    }

    private var actionRow: some View {
        HStack(spacing: 6) {
            adjustAction(title: "自动增强", symbol: "sparkles", tint: EditorPalette.yellow, disabled: !model.canAutoEnhance) {
                withAnimation(.snappy(duration: 0.25)) {
                    model.autoEnhance()
                }
            }
            Spacer(minLength: 4)
            adjustAction(title: "拷贝参数", symbol: nil, tint: .white.opacity(0.68)) {
                model.copyEdits()
            }
            Spacer(minLength: 4)
            adjustAction(title: "粘贴参数", symbol: nil, tint: .white.opacity(0.68)) {
                model.pasteEdits()
            }
            Spacer(minLength: 4)
            adjustAction(title: "重置", symbol: nil, tint: .white.opacity(0.34), disabled: model.recipe.isIdentity) {
                withAnimation(.snappy(duration: 0.25)) {
                    model.resetAll()
                }
            }
            .accessibilityLabel("重置全部")
        }
        .padding(.top, 4)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    private func adjustAction(
        title: String,
        symbol: String?,
        tint: Color,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .appFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .lineLimit(1)
            }
            .foregroundStyle(disabled ? tint.opacity(0.55) : tint)
            .frame(height: AppDesign.Layout.minTap)
            .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
        .disabled(disabled)
        .accessibilityLabel(title)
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
        VStack(spacing: 0) {
            categoryRow

            VStack(spacing: 8) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(visiblePresets) { preset in
                                presetThumbnail(preset)
                                    .id(preset.id)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                    }
                    .onAppear {
                        scrollToActivePreset(proxy)
                    }
                    .onChange(of: model.activePreset) { _, _ in
                        withAnimation(.snappy(duration: 0.2)) {
                            scrollToActivePreset(proxy)
                        }
                    }
                    .onChange(of: category) { _, _ in
                        withAnimation(.snappy(duration: 0.2)) {
                            scrollToActivePreset(proxy)
                        }
                    }
                }

                if model.showsPresetIntensity {
                    intensityRow
                        .padding(.horizontal, 20)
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
                    .padding(.horizontal, 20)
                }
            }
            .padding(.top, 6)
        }
        .animation(.snappy(duration: 0.2), value: model.showsPresetIntensity)
    }

    private func scrollToActivePreset(_ proxy: ScrollViewProxy) {
        let active = model.activePreset
        let target: EditPreset
        if let active, visiblePresets.contains(active) {
            target = active
        } else {
            target = .original
        }
        proxy.scrollTo(target.id, anchor: .center)
    }

    private var categoryRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(PresetCategory.allCases) { item in
                        FlatTabButton(title: item.title, isSelected: category == item) {
                            withAnimation(.snappy(duration: 0.2)) {
                                category = item
                            }
                        }
                        // 分类标签与滤镜预设可能同名（如“胶片”），补充前缀避免无障碍元素重名。
                        .accessibilityLabel("分类 \(item.title)")
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 38)
            }
            .onAppear {
                proxy.scrollTo(category.id, anchor: .center)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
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
            VStack(spacing: 5) {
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
                        Rectangle()
                            .stroke(EditorPalette.yellow, lineWidth: 2)
                    }
                }
                .frame(width: 60, height: 60)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 17, height: 17)
                            .background(EditorPalette.yellow)
                    }
                }

                Text(preset.title)
                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.8))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var intensityRow: some View {
        HStack(spacing: 10) {
            Text("强度")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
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
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("强度")

            Text("\(Int((model.presetIntensity * 100).rounded()))%")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
    }
}

// MARK: - 人像面板

struct PortraitPanel: View {
    let model: PhotoEditorModel

    private var tools: [PortraitTool] {
        PortraitTool.allCases.filter { $0.section == model.selectedPortraitSection }
    }

    var body: some View {
        VStack(spacing: 0) {
            sectionRow

            Group {
                if !model.supportsPortrait {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(EditorPalette.yellow)
                        Text("未检测到人脸，换一张清晰正脸照片试试")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                        Spacer(minLength: 0)
                    }
                    .frame(height: 54)
                    .padding(.horizontal, 20)
                } else if model.selectedPortraitSection == .oneTap {
                    oneTapContent
                } else {
                    toolContent
                }
            }
            .padding(.top, 8)
        }
        .animation(.snappy(duration: 0.2), value: model.selectedPortraitSection)
        .animation(.snappy(duration: 0.2), value: model.selectedPortraitTool)
    }

    private var sectionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(PortraitSection.allCases) { section in
                    FlatTabButton(title: section.title, isSelected: model.selectedPortraitSection == section) {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.selectedPortraitSection = section
                            if section != .oneTap, let first = PortraitTool.allCases.first(where: { $0.section == section }) {
                                model.selectedPortraitTool = first
                            }
                        }
                    }
                    .accessibilityLabel(section.title)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 38)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    private var oneTapContent: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 24) {
                    ForEach(PortraitPresetKind.allCases) { preset in
                        presetTab(preset)
                    }
                    Button {
                        model.resetPortrait()
                    } label: {
                        Text("恢复原图")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(model.recipe.hasPortrait ? 0.72 : 0.28))
                            .frame(height: 42)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.recipe.hasPortrait)
                    .accessibilityLabel("恢复原图")
                }
                .padding(.horizontal, 20)
                .frame(height: 44)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }

            HStack(spacing: 6) {
                Image(systemName: "face.smiling.inverse")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                Text("检测到 \(model.faceCount) 张人脸 · 一键美颜后可继续微调肤质、五官与美妆")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
        }
    }

    private func presetTab(_ preset: PortraitPresetKind) -> some View {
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
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.title)
                    .font(.system(size: 12.5, weight: isSelected ? .bold : .medium))
                Text(preset.subtitle)
                    .font(.system(size: 9, weight: .medium))
                    .opacity(0.62)
            }
            .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.62))
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                if isSelected {
                    Rectangle().fill(EditorPalette.yellow).frame(height: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var toolContent: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(tools) { tool in
                        let isSelected = model.selectedPortraitTool == tool
                        FlatTabButton(title: tool.title, isSelected: isSelected, fontSize: 13, height: AppDesign.Layout.panelTabHeight) {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectedPortraitTool = tool
                            }
                        }
                        .accessibilityLabel(tool.title)
                    }
                }
                .frame(height: AppDesign.Layout.panelTabHeight)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }

            HStack(spacing: 10) {
                Text(model.selectedPortraitTool.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.58))
                    .frame(width: 42, alignment: .leading)
                    .lineLimit(1)

                Slider(
                    value: Binding(
                        get: { model.selectedPortraitValue },
                        set: { model.updatePortraitTool($0) }
                    ),
                    in: model.selectedPortraitTool.range
                )
                .tint(EditorPalette.yellow)
                .controlSize(.small)
                .accessibilityLabel(model.selectedPortraitTool.title)

                Text(model.selectedPortraitTool.displayValue(model.selectedPortraitValue))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(EditorPalette.yellow)
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)

                Button {
                    model.resetSelectedPortraitTool()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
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
        .padding(.horizontal, 20)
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
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(CropAspect.allCases) { aspect in
                        let isSelected = model.recipe.cropAspect == aspect
                        FlatTabButton(title: aspect.title, isSelected: isSelected) {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.setCropAspect(aspect)
                            }
                        }
                        .accessibilityLabel(aspect.title)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 38)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }

            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text("拉直")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))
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
                    .tint(EditorPalette.yellow)
                    .controlSize(.small)
                    .accessibilityLabel("拉直")

                    Text(String(format: "%+.0f°", model.recipe.straighten))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(EditorPalette.yellow)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)

                    Button {
                        model.resetStraighten()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                            .frame(width: 26, height: 26)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .opacity(abs(model.recipe.straighten) > 0.001 ? 1 : 0.3)
                    .disabled(abs(model.recipe.straighten) <= 0.001)
                    .accessibilityLabel("拉直归零")
                }

                perspectiveSlider(
                    title: "垂直",
                    value: { model.recipe.perspective.vertical },
                    identifier: "crop-perspective-vertical",
                    set: { model.setPerspectiveVertical($0) }
                )
                perspectiveSlider(
                    title: "水平",
                    value: { model.recipe.perspective.horizontal },
                    identifier: "crop-perspective-horizontal",
                    set: { model.setPerspectiveHorizontal($0) }
                )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        PanelActionChip(title: "旋转 90°", symbol: "rotate.right") {
                            withAnimation(.snappy(duration: 0.25)) {
                                model.rotateClockwise()
                            }
                        }
                        PanelActionChip(
                            title: "水平翻转",
                            symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                            tint: model.recipe.flipHorizontal ? EditorPalette.yellow : .white.opacity(0.68)
                        ) {
                            withAnimation(.snappy(duration: 0.25)) {
                                model.toggleFlipHorizontal()
                            }
                        }
                        PanelActionChip(
                            title: "透视归零",
                            symbol: "perspective",
                            tint: .white.opacity(0.68),
                            disabled: !model.recipe.hasPerspective
                        ) {
                            withAnimation(.snappy(duration: 0.25)) {
                                model.resetPerspective()
                            }
                        }
                        .accessibilityIdentifier("crop-reset-perspective")
                        PanelActionChip(
                            title: "还原裁剪",
                            symbol: "arrow.counterclockwise",
                            tint: .red.opacity(0.85),
                            disabled: !model.recipe.hasCropOrRotation
                        ) {
                            withAnimation(.snappy(duration: 0.25)) {
                                model.resetCropAndRotation()
                            }
                        }
                    }
                    .frame(height: AppDesign.Layout.minTap)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }

    private func perspectiveSlider(
        title: String,
        value: @escaping () -> Double,
        identifier: String,
        set: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 30, alignment: .leading)

            Slider(
                value: Binding(get: value, set: set),
                in: -1...1,
                onEditingChanged: { editing in
                    if editing {
                        model.beginCropEditing()
                    } else {
                        model.endCropEditing()
                    }
                }
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("\(title)透视")
            .accessibilityIdentifier(identifier)

            Text(String(format: "%+.0f", value() * 100))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
    }
}

// MARK: - 水印边框面板

struct WatermarkPanel: View {
    let model: PhotoEditorModel

    private var settings: WatermarkSettings { model.recipe.watermark }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 22) {
                        ForEach(WatermarkFrameStyle.allCases) { style in
                            let isSelected = settings.style == style
                            FlatTabButton(title: style.title, isSelected: isSelected) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    model.setWatermarkStyle(style)
                                }
                            }
                            .accessibilityLabel(style.title)
                            .id(style.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 38)
                }
                .onAppear {
                    proxy.scrollTo(settings.style.id, anchor: .center)
                }
                .onChange(of: settings.style) { _, style in
                    withAnimation(.snappy(duration: 0.2)) {
                        proxy.scrollTo(style.id, anchor: .center)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }

            Group {
                if settings.isEnabled {
                    enabledControls
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.inset.filled")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(EditorPalette.yellow)
                        Text("选择一种边框或水印风格，即可在画布上实时预览")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer(minLength: 0)
                    }
                    .frame(height: 46)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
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
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer(minLength: 0)
                Button {
                    withAnimation(.snappy) {
                        model.updateWatermark(WatermarkSettings(style: settings.style))
                    }
                } label: {
                    Text("恢复默认")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow.opacity(0.9))
                        .frame(height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("恢复默认水印设置")
            }

            HStack(spacing: 14) {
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
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.62))
                            .frame(width: 32, height: 28)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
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
            .padding(.horizontal, 0)
            .frame(height: 30)
            .overlay(alignment: .bottom) {
                Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5)
            }
    }

    private func miniToggle(title: String, symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(isOn ? EditorPalette.yellow : Color.white.opacity(0.66))
            .frame(height: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func compactSliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        display: String
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 30, alignment: .leading)
            Slider(value: value, in: range)
                .tint(EditorPalette.yellow)
                .controlSize(.small)
                .accessibilityLabel(title)
            Text(display)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 30, alignment: .trailing)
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
                .frame(height: 34)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .animation(.snappy(duration: 0.2), value: model.selectedOverlayID)
    }

    private var addRow: some View {
        HStack(spacing: 12) {
            TextField("输入文字…", text: $draftText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(addDraft)
                .padding(.horizontal, 0)
                .frame(height: 34)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5)
                }
                .accessibilityLabel("输入文字")

            Button(action: addDraft) {
                Text("添加")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.white.opacity(0.32) : EditorPalette.yellow)
                    .frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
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
            HStack(spacing: 2) {
                ForEach(StickerPreset.all) { preset in
                    Button {
                        _ = model.addOverlay(text: preset.emoji, isSticker: true)
                    } label: {
                        Text(preset.emoji)
                            .font(.system(size: 21))
                            .frame(width: 40, height: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("贴纸 \(preset.title)")
                    .accessibilityIdentifier("sticker-\(preset.id)")
                }
            }
            .frame(height: 36)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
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
                .padding(.horizontal, 0)
                .frame(height: 32)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5)
                }
                .accessibilityLabel("选中图层文字")

                Button {
                    model.duplicateSelectedOverlay()
                } label: {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制图层")

                Button {
                    model.deleteSelectedOverlay()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.red)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除图层")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(OverlayFontStyle.allCases) { style in
                        let isSelected = overlay.fontStyle == style
                        FlatTabButton(title: style.title, isSelected: isSelected, fontSize: 12.5, height: AppDesign.Layout.panelTabHeight) {
                            model.mutateOverlay(id: overlay.id, commit: true) { $0.fontStyle = style }
                        }
                        .accessibilityLabel(style.title)
                    }

                    Rectangle()
                        .fill(.white.opacity(0.14))
                        .frame(width: 0.5, height: 16)

                    Button {
                        model.mutateOverlay(id: overlay.id, commit: true) { $0.hasBackground.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: overlay.hasBackground ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 11, weight: .semibold))
                            Text("底色")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(overlay.hasBackground ? EditorPalette.yellow : Color.white.opacity(0.72))
                        .frame(height: AppDesign.Layout.panelTabHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(FlatPressButtonStyle())
                    .accessibilityLabel("文字底色")
                }
                .frame(height: AppDesign.Layout.panelTabHeight)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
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
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)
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
                    Rectangle()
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
                .padding(.horizontal, 20)
                .padding(.top, 8)
            logProfileRow

            if let profile = model.recipe.logProfile {
                Text("\(profile.title) · \(profile.summary)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)

                logControlRow
                    .padding(.horizontal, 20)
                logSliderRow
                    .padding(.horizontal, 20)
            } else {
                Text("拍摄 Log 素材后选择对应曲线，将灰平画面还原为 Rec.709 再叠加创意 LUT")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }

            Rectangle()
                .fill(EditorPalette.softHairline)
                .frame(height: 0.5)
                .padding(.horizontal, 20)
                .padding(.vertical, 1)

            lutHeader
                .padding(.horizontal, 20)
            lutThumbnailRow

            if model.recipe.lutID != nil {
                lutIntensityRow
                    .padding(.horizontal, 20)
            }

            if let url = model.exportedCubeURL {
                exportShareRow(url: url)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.bottom, 2)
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
        HStack(spacing: 8) {
            Text("LOG 还原")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
            if model.recipe.logProfile != nil {
                Text("→ Rec.709")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(EditorPalette.yellow)
            }
            Spacer(minLength: 0)
            if model.recipe.hasProColorLook || model.recipe.logProfile != nil {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.resetLUTAndLog()
                    }
                } label: {
                    Text("重置 LUT/LOG")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .frame(height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lut-reset")
            }
        }
    }

    private var logProfileRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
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
                .padding(.horizontal, 20)
                .frame(height: 36)
            }
            .onAppear {
                proxy.scrollTo(logScrollID, anchor: .center)
            }
            .onChange(of: model.recipe.logProfile) { _, _ in
                withAnimation(.snappy(duration: 0.2)) {
                    proxy.scrollTo(logScrollID, anchor: .center)
                }
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    private var logScrollID: String {
        if let profile = model.recipe.logProfile {
            return "log-chip-\(profile.rawValue)"
        }
        return "log-chip-none"
    }

    private func logChip(title: String, subtitle: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        FlatTabButton(title: title, isSelected: selected) {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        }
        .accessibilityLabel("LOG \(title)")
        .accessibilityHint(subtitle)
        .accessibilityIdentifier(identifier)
        .id(identifier)
    }

    private var logControlRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(LOGTool.allCases) { tool in
                        let selected = model.selectedLOGTool == tool
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectedLOGTool = tool
                            }
                        } label: {
                            Text("\(tool.shortTitle) \(tool.displayValue(tool.value(in: model.recipe)))")
                                .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? EditorPalette.yellow : Color.white.opacity(0.56))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(height: 32)
                                .overlay(alignment: .bottom) {
                                    if selected {
                                        Rectangle().fill(EditorPalette.yellow).frame(height: 2)
                                    }
                                }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("LOG \(tool.title)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(tool.id)
                    }
                }
                .frame(height: 32)
            }
            .onAppear {
                proxy.scrollTo(model.selectedLOGTool.id, anchor: .center)
            }
            .onChange(of: model.selectedLOGTool) { _, tool in
                withAnimation(.snappy(duration: 0.2)) {
                    proxy.scrollTo(tool.id, anchor: .center)
                }
            }
        }
    }

    private var logSliderRow: some View {
        HStack(spacing: 10) {
            Text(model.selectedLOGTool.shortTitle)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 34, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { model.selectedLOGValue },
                    set: { model.setLOGTool($0) }
                ),
                in: model.selectedLOGTool.range
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("LOG \(model.selectedLOGTool.title)")

            Text(model.selectedLOGTool.displayValue(model.selectedLOGValue))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 60, alignment: .trailing)

            Button {
                model.resetLOGTool()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 26, height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) <= 0.0001)
            .accessibilityLabel("重置 LOG \(model.selectedLOGTool.title)")
        }
    }

    // MARK: LUT section

    private var lutHeader: some View {
        HStack(spacing: 8) {
            Text("创意 LUT")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
            if let item = model.selectedLUTItem {
                Text(item.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                showsImporter = true
            } label: {
                Text("导入 .cube")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lut-import")
            .accessibilityLabel("导入 LUT")

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.exportLookCube()
                }
            } label: {
                Text("导出 .cube")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(model.recipe.isIdentity ? Color.white.opacity(0.32) : EditorPalette.yellow)
                    .frame(height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(model.recipe.isIdentity)
            .accessibilityIdentifier("lut-export")
            .accessibilityLabel("导出当前调色为 LUT")
        }
    }

    private var lutThumbnailRow: some View {
        ScrollViewReader { proxy in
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
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(lutScrollID, anchor: .center)
            }
            .onChange(of: model.recipe.lutID) { _, _ in
                withAnimation(.snappy(duration: 0.2)) {
                    proxy.scrollTo(lutScrollID, anchor: .center)
                }
            }
        }
    }

    private var lutScrollID: String {
        "lut-thumb-\(model.recipe.lutID ?? "none")"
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
                        Rectangle()
                            .stroke(EditorPalette.yellow, lineWidth: 2)
                    }
                }
                .frame(width: 58, height: 58)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if isImported {
                        Text("导入")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.88))
                            .padding(2)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 17, height: 17)
                            .background(EditorPalette.yellow)
                    }
                }

                Text(title)
                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.78))
                    .lineLimit(1)
                    .frame(maxWidth: 64)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(identifier)
    }

    private var lutIntensityRow: some View {
        HStack(spacing: 10) {
            Text("强度")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 30, alignment: .leading)

            Slider(
                value: Binding(
                    get: { model.recipe.lutIntensity },
                    set: { model.setLUTIntensity($0) }
                ),
                in: 0...1
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("LUT 强度")
            .accessibilityIdentifier("lut-intensity")

            Text("\(Int((model.recipe.lutIntensity * 100).rounded()))%")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)

            Button {
                model.setLUTIntensity(1)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 26, height: 26)
                    .contentShape(.rect)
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
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("移除导入的 LUT")
                .accessibilityIdentifier("lut-delete-imported")
            }
        }
    }

    private func exportShareRow(url: URL) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.green)
            Text(url.lastPathComponent)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
            Spacer(minLength: 0)
            ShareLink(item: url) {
                Text("分享")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                    .frame(height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lut-share")
            Button {
                model.clearExportedCube()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 26, height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起导出结果")
        }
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
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .appFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .lineLimit(1)
            }
            .foregroundStyle(disabled ? tint.opacity(0.35) : tint)
            .frame(height: AppDesign.Layout.minTap)
            .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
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