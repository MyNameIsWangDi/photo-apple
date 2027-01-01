import SwiftUI

/// 局部调整面板：径向 / 线性蒙版、一键场景预设、光影与色彩参数，直角平面样式与全局一致。
struct LocalPanel: View {
    let model: PhotoEditorModel

    private var local: LocalAdjustment { model.recipe.local }

    var body: some View {
        VStack(spacing: 0) {
            header
            presetRow
            sectionRow
            slidersArea
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("局部")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)

            Text(local.isIdentity ? "未调整" : "已调整")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(local.isIdentity ? Color.white.opacity(0.38) : EditorPalette.yellow)
                .accessibilityIdentifier("local-state")

            Spacer(minLength: 4)

            ForEach(LocalMaskKind.allCases) { kind in
                let isSelected = local.kind == kind
                Button {
                    model.setLocalKind(kind)
                } label: {
                    VStack(spacing: 2) {
                        Text(kind.title)
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.6))
                        Rectangle()
                            .fill(isSelected ? EditorPalette.yellow : Color.clear)
                            .frame(width: 18, height: 2)
                    }
                    .frame(height: 34)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(kind.title)蒙版")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("local-kind-\(kind.rawValue)")
            }

            Button {
                model.resetLocal()
            } label: {
                Text("重置")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(local.isIdentity ? Color.white.opacity(0.28) : EditorPalette.yellow)
                    .frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(local.isIdentity)
            .accessibilityLabel("重置局部调整")
            .accessibilityIdentifier("local-reset")
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    // MARK: - Quick presets

    private var presetRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(LocalPreset.allCases) { preset in
                    let isActive = local == preset.adjustment()
                    Button {
                        model.applyLocalPreset(preset)
                    } label: {
                        Text("＋ \(preset.title)")
                            .font(.system(size: 11.5, weight: isActive ? .bold : .medium))
                            .foregroundStyle(isActive ? EditorPalette.yellow : Color.white.opacity(0.68))
                            .lineLimit(1)
                            .frame(height: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("应用\(preset.title)局部预设")
                    .accessibilityIdentifier("local-preset-\(preset.rawValue)")
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    // MARK: - Sections

    private var sectionRow: some View {
        HStack(spacing: 18) {
            ForEach(LocalSection.allCases) { section in
                let isSelected = model.localSection == section
                Button {
                    model.selectLocalSection(section)
                } label: {
                    VStack(spacing: 3) {
                        Text(section.title)
                            .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.56))
                        Rectangle()
                            .fill(isSelected ? EditorPalette.yellow : Color.clear)
                            .frame(width: 20, height: 2)
                    }
                    .frame(height: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("局部\(section.title)参数")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("local-section-\(section.rawValue)")
            }

            Spacer(minLength: 4)

            if model.localSection == .mask {
                Button {
                    model.toggleLocalInvert()
                } label: {
                    Text(local.invertMask ? "反转：开" : "反转：关")
                        .font(.system(size: 11.5, weight: local.invertMask ? .bold : .medium))
                        .foregroundStyle(local.invertMask ? EditorPalette.yellow : Color.white.opacity(0.55))
                        .frame(height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("反转局部蒙版")
                .accessibilityIdentifier("local-invert")
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 34)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    // MARK: - Parameter sliders (2-column compact grid)

    private var slidersArea: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 18),
                GridItem(.flexible(), spacing: 0)
            ],
            alignment: .leading,
            spacing: 8
        ) {
            switch model.localSection {
            case .mask:
                if local.kind == .radial {
                    sliderCell("水平位置", value: local.centerX, range: 0...1, display: percent, identifier: "x") {
                        model.setLocalCenter(x: $0, y: model.recipe.local.centerY)
                    }
                    sliderCell("垂直位置", value: local.centerY, range: 0...1, display: percent, identifier: "y") {
                        model.setLocalCenter(x: model.recipe.local.centerX, y: $0)
                    }
                    sliderCell("范围", value: local.radius, range: 0.08...0.9, display: percent, identifier: "radius") {
                        model.setLocalRadius($0)
                    }
                    sliderCell("羽化", value: local.feather, range: 0...1, display: percent, identifier: "feather") {
                        model.setLocalFeather($0)
                    }
                } else {
                    sliderCell("水平位置", value: local.centerX, range: 0...1, display: percent, identifier: "x") {
                        model.setLocalCenter(x: $0, y: model.recipe.local.centerY)
                    }
                    sliderCell("垂直位置", value: local.centerY, range: 0...1, display: percent, identifier: "y") {
                        model.setLocalCenter(x: model.recipe.local.centerX, y: $0)
                    }
                    sliderCell("角度", value: local.angle, range: -180...180, display: degrees, identifier: "angle") {
                        model.setLocalAngle($0)
                    }
                    sliderCell("过渡", value: local.transition, range: 0.03...0.9, display: percent, identifier: "transition") {
                        model.setLocalTransition($0)
                    }
                }
            case .tone:
                sliderCell("曝光", value: local.exposure, range: -2...2, display: ev, identifier: "exposure") {
                    model.setLocalExposure($0)
                }
                sliderCell("对比度", value: local.contrast, range: -0.5...0.5, display: signed2, identifier: "contrast") {
                    model.setLocalContrast($0)
                }
                sliderCell("饱和度", value: local.saturation, range: 0...2, display: plain2, identifier: "saturation") {
                    model.setLocalSaturation($0)
                }
                sliderCell("自然饱和", value: local.vibrance, range: -1...1, display: signed2, identifier: "vibrance") {
                    model.setLocalVibrance($0)
                }
            case .color:
                sliderCell("色温", value: local.temperature, range: 4000...9000, display: kelvin, identifier: "temperature") {
                    model.setLocalTemperature($0)
                }
                sliderCell("色调", value: local.tint, range: -1...1, display: signed2, identifier: "tint") {
                    model.setLocalTint($0)
                }
                sliderCell("色相", value: local.hue, range: -180...180, display: degrees, identifier: "hue") {
                    model.setLocalHue($0)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(height: 104, alignment: .top)
    }

    private func sliderCell(
        _ title: String,
        value: Double,
        range: ClosedRange<Double>,
        display: (Double) -> String,
        identifier: String? = nil,
        set: @escaping (Double) -> Void
    ) -> some View {
        let id = identifier ?? title
        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(display(value))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(EditorPalette.yellow)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Slider(
                value: Binding(
                    get: { value },
                    set: { set($0) }
                ),
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginLocalEditing()
                    } else {
                        model.endLocalEditing()
                    }
                }
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("局部\(title)")
            .accessibilityIdentifier("local-slider-\(id)")
        }
        .frame(height: 40)
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    private func degrees(_ value: Double) -> String { String(format: "%+.0f°", value) }
    private func ev(_ value: Double) -> String { String(format: "%+.2f", value) }
    private func signed2(_ value: Double) -> String { String(format: "%+.2f", value) }
    private func plain2(_ value: Double) -> String { String(format: "%.2f", value) }
    private func kelvin(_ value: Double) -> String { "\(Int(value.rounded()))K" }
}

/// 画布上的局部蒙版辅助线：拖动画面直接移动作用区域，不改变图像本身。
struct LocalMaskOverlay: View {
    let model: PhotoEditorModel
    let imageRect: CGRect
    let canvasSize: CGSize
    @State private var isDragging = false

    private var local: LocalAdjustment { model.recipe.local }

    var body: some View {
        Canvas { context, _ in
            guard imageRect.width > 1, imageRect.height > 1 else { return }
            let config = local.sanitized()
            let center = CGPoint(
                x: imageRect.minX + CGFloat(config.centerX) * imageRect.width,
                y: imageRect.minY + CGFloat(config.centerY) * imageRect.height
            )
            let yellow = Color(red: 1, green: 0.84, blue: 0.04)
            switch config.kind {
            case .radial:
                let radius = max(6, CGFloat(config.radius) * min(imageRect.width, imageRect.height))
                let outer = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.stroke(
                    outer,
                    with: colorWithShadow(config.invertMask ? yellow.opacity(0.9) : yellow)),
                    style: StrokeStyle(lineWidth: 1.4, dash: config.invertMask ? [6, 4] : [])
                )
                let innerRadius = radius * max(0, 1 - CGFloat(config.feather))
                if innerRadius > 4 {
                    let inner = Path(ellipseIn: CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2))
                    context.stroke(inner, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))
                }
                drawCenterDot(in: &context, center: center, color: yellow)
            case .linear:
                let radians = CGFloat(config.angle) * .pi / 180
                let direction = CGVector(dx: cos(radians), dy: sin(radians))
                let half = max(4, CGFloat(config.transition) * max(imageRect.width, imageRect.height) * 0.6)
                let perpendicular = CGVector(dx: -direction.dy, dy: direction.dx)
                let span = max(imageRect.width, imageRect.height) * 1.5
                let boundary = Path { path in
                    path.move(to: CGPoint(x: center.x - perpendicular.dx * span, y: center.y - perpendicular.dy * span))
                    path.addLine(to: CGPoint(x: center.x + perpendicular.dx * span, y: center.y + perpendicular.dy * span))
                }
                context.stroke(boundary, with: colorWithShadow(yellow)), style: StrokeStyle(lineWidth: 1.4))
                let whiteSide: CGFloat = config.invertMask ? -1 : 1
                for edge in [half, -half] {
                    let line = Path { path in
                        path.move(to: CGPoint(x: center.x + direction.dx * edge - perpendicular.dx * span, y: center.y + direction.dy * edge - perpendicular.dy * span))
                        path.addLine(to: CGPoint(x: center.x + direction.dx * edge + perpendicular.dx * span, y: center.y + direction.dy * edge + perpendicular.dy * span))
                    }
                    context.stroke(line, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                }
                let arrowLength = min(imageRect.width, imageRect.height) * 0.11
                let tip = CGPoint(x: center.x + direction.dx * arrowLength * whiteSide, y: center.y + direction.dy * arrowLength * whiteSide)
                var arrow = Path()
                arrow.move(to: center)
                arrow.addLine(to: tip)
                context.stroke(arrow, with: colorWithShadow(yellow)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                let wingBase = CGPoint(x: tip.x - direction.dx * 9 * whiteSide, y: tip.y - direction.dy * 9 * whiteSide)
                let wingLeft = CGPoint(x: wingBase.x + perpendicular.dx * 5, y: wingBase.y + perpendicular.dy * 5)
                let wingRight = CGPoint(x: wingBase.x - perpendicular.dx * 5, y: wingBase.y - perpendicular.dy * 5)
                var arrowHead = Path()
                arrowHead.move(to: wingLeft)
                arrowHead.addLine(to: tip)
                arrowHead.addLine(to: wingRight)
                context.stroke(arrowHead, with: colorWithShadow(yellow)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                drawCenterDot(in: &context, center: center, color: yellow)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard imageRect.width > 1, imageRect.height > 1 else { return }
                    if !isDragging {
                        isDragging = true
                        model.beginLocalEditing()
                    }
                    let x = Double((value.location.x - imageRect.minX) / imageRect.width)
                    let y = Double((value.location.y - imageRect.minY) / imageRect.height)
                    model.setLocalCenter(x: x, y: y)
                }
                .onEnded { _ in
                    isDragging = false
                    model.endLocalEditing()
                }
        )
        .accessibilityHidden(true)
    }

    private func drawCenterDot(in context: inout GraphicsContext, center: CGPoint, color: Color) {
        let dot = Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8))
        context.fill(dot, with: .color(color))
        context.stroke(dot, with: .color(.black.opacity(0.55)), lineWidth: 0.8)
    }

    private func colorWithShadow(_ color: Color) -> GraphicsContext.Shading {
        .color(color.shadow(.drop(color: .black.opacity(0.75), radius: 1.5, x: 0, y: 0)))
    }
}
