import SwiftUI

/// 曲线面板：RGB 主曲线 + 红 / 绿 / 蓝分通道曲线，支持拖动控制点与一键预设。
struct CurvePanel: View {
    let model: PhotoEditorModel

    private var channel: CurveChannel { model.selectedCurveChannel }
    private var channelSettings: CurveChannelSettings {
        model.recipe.curve.channel(channel)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 16) {
                CurveGraphView(
                    channel: channel,
                    points: channelSettings.points,
                    model: model
                )
                .frame(width: 176, height: 176)

                sideColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            presetRow
                .padding(.top, 10)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("曲线")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)

            Text(model.recipe.curve.isIdentity ? "未调整" : "已调整")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(model.recipe.curve.isIdentity ? Color.white.opacity(0.38) : EditorPalette.yellow)
                .accessibilityIdentifier("curve-state")

            Spacer(minLength: 4)

            ForEach(CurveChannel.allCases) { item in
                FlatTabButton(
                    title: item.title,
                    isSelected: channel == item,
                    fontSize: 13,
                    height: AppDesign.Layout.panelTabHeight,
                    underlineWidth: 20
                ) {
                    model.selectCurveChannel(item)
                }
                .accessibilityLabel(item.accessibilityTitle)
                .accessibilityIdentifier("curve-channel-\(item.rawValue)")
            }

            Button {
                model.resetCurveChannel()
            } label: {
                Text("重置")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(channelSettings.isIdentity ? Color.white.opacity(0.28) : EditorPalette.yellow)
                    .frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(channelSettings.isIdentity)
            .accessibilityLabel("重置\(channel.title)曲线")
            .accessibilityIdentifier("curve-reset")
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(channel.accessibilityTitle)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(channel.tint)

            Text("拖动 5 个控制点调整亮度映射；中间点可左右移动，首尾点只调明暗。")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.48))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 2)

            readoutRow(label: "暗部", input: 0.25)
            readoutRow(label: "中调", input: 0.50)
            readoutRow(label: "亮部", input: 0.75)
        }
    }

    private func readoutRow(label: String, input: Double) -> some View {
        let output = channelSettings.value(at: input)
        return HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 4)
            Text("\(Int((input * 100).rounded())) → \(Int((output * 100).rounded()))")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.9))
                .monospacedDigit()
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    private var presetRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(ToneCurvePreset.allCases) { preset in
                    let isActive = model.recipe.curve.master == preset.channel
                    FlatTabButton(
                        title: preset.title,
                        isSelected: isActive,
                        fontSize: 13,
                        height: AppDesign.Layout.panelTabHeight,
                        underlineWidth: 20
                    ) {
                        model.applyCurvePreset(preset)
                    }
                    .accessibilityLabel("曲线预设：\(preset.title)")
                    .accessibilityIdentifier("curve-preset-\(preset.rawValue)")
                }
            }
            .padding(.horizontal, 20)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
        .frame(height: 40)
    }
}

private struct CurveGraphView: View {
    let channel: CurveChannel
    let points: [CurvePoint]
    let model: PhotoEditorModel

    @State private var draggingIndex: Int?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Canvas { context, canvasSize in
                    draw(in: &context, size: canvasSize)
                }

                ForEach(points.indices, id: \.self) { index in
                    let point = points[index]
                    Rectangle()
                        .fill(index == draggingIndex ? channel.tint : Color.black)
                        .frame(width: 10, height: 10)
                        .overlay {
                            Rectangle().stroke(channel.tint, lineWidth: 1.5)
                        }
                        .position(
                            x: CGFloat(point.x) * size.width,
                            y: CGFloat(1 - point.y) * size.height
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if draggingIndex == nil {
                            let start = normalized(point: value.startLocation, in: size)
                            guard let nearest = nearestIndex(to: start) else { return }
                            draggingIndex = nearest
                            model.beginCurveEditing()
                        }
                        guard let index = draggingIndex else { return }
                        let location = normalized(point: value.location, in: size)
                        model.setCurvePoint(index: index, x: location.x, y: location.y)
                    }
                    .onEnded { _ in
                        guard draggingIndex != nil else { return }
                        draggingIndex = nil
                        model.endCurveEditing()
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("\(channel.accessibilityTitle)曲线")
            .accessibilityValue(model.recipe.curve.isIdentity ? "未调整" : "已调整")
            .accessibilityIdentifier("curve-graph")
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let bounds = CGRect(origin: .zero, size: size)
        context.fill(Path(bounds), with: .color(Color(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 6.0 / 255.0)))

        var grid = Path()
        for index in 1...3 {
            let fraction = CGFloat(index) / 4
            let x = width * fraction
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: height))
            let y = height * fraction
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: width, y: y))
        }
        context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 0.6)

        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: height))
        diagonal.addLine(to: CGPoint(x: width, y: 0))
        context.stroke(
            diagonal,
            with: .color(.white.opacity(0.16)),
            style: StrokeStyle(lineWidth: 0.7, dash: [3, 3])
        )

        let evaluator = CurveEvaluator(points: points)
        var curve = Path()
        let samples = 96
        for sample in 0...samples {
            let input = Double(sample) / Double(samples)
            let output = evaluator.value(at: input)
            let point = CGPoint(
                x: CGFloat(input) * width,
                y: CGFloat(1 - output) * height
            )
            if sample == 0 {
                curve.move(to: point)
            } else {
                curve.addLine(to: point)
            }
        }
        context.stroke(
            curve,
            with: .color(channel.tint),
            style: StrokeStyle(lineWidth: 2, lineCap: .square, lineJoin: .round)
        )

        context.stroke(
            Path(CGRect(x: 0.5, y: 0.5, width: width - 1, height: height - 1)),
            with: .color(.white.opacity(0.14)),
            lineWidth: 0.8
        )
    }

    private func normalized(point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(point.x / max(size.width, 1), 0), 1),
            y: min(max(1 - point.y / max(size.height, 1), 0), 1)
        )
    }

    private func nearestIndex(to target: CGPoint) -> Int? {
        var bestIndex: Int?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (index, point) in points.enumerated() {
            let dx = CGFloat(point.x) - target.x
            let dy = CGFloat(point.y) - target.y
            let distance = dx * dx + dy * dy
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        guard bestDistance <= 0.18 * 0.18 else { return nil }
        return bestIndex
    }
}

extension CurveChannel {
    var tint: Color {
        switch self {
        case .master: return EditorPalette.yellow
        case .red: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .green: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .blue: return Color(red: 0.04, green: 0.52, blue: 1.0)
        }
    }
}
