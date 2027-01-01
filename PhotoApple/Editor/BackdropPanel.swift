import SwiftUI

/// V19 背景面板：AI 主体识别 + 光学虚化 / 纯色换底，全部内联展示。
struct BackdropPanel: View {
    let model: PhotoEditorModel

    private var backdrop: BackdropSettings { model.recipe.backdrop }

    var body: some View {
        VStack(spacing: 0) {
            header
            styleRow
            statusRow
            sliders
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("背景虚化")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)

            Text(model.backdropStatusText)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(backdrop.isEnabled || model.isDetectingBackdrop ? EditorPalette.yellow : Color.white.opacity(0.38))
                .accessibilityIdentifier("backdrop-state")

            if let message = model.backdropMessage {
                Text(message)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(EditorPalette.yellow.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("backdrop-message")
            }

            Spacer(minLength: 4)

            if model.backdropMessage != nil {
                Button {
                    model.retryBackdropDetection()
                } label: {
                    Text("重新识别")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .frame(height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重新识别背景主体")
                .accessibilityIdentifier("backdrop-retry")
            }

            Button {
                model.resetBackdrop()
            } label: {
                Text("重置")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(backdrop.isEnabled ? EditorPalette.yellow : Color.white.opacity(0.28))
                    .frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!backdrop.isEnabled)
            .accessibilityLabel("重置背景效果")
            .accessibilityIdentifier("backdrop-reset")
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    // MARK: - Style chips

    private var styleRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(BackdropStyle.allCases) { style in
                    let isSelected = backdrop.style == style || (model.isDetectingBackdrop && model.pendingBackdropStyle == style)
                    Button {
                        model.setBackdropStyle(style)
                    } label: {
                        HStack(spacing: 5) {
                            if let swatch = swatchColor(style) {
                                Rectangle()
                                    .fill(swatch)
                                    .frame(width: 9, height: 9)
                                    .overlay {
                                        Rectangle().stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                                    }
                            }
                            Text(style.title)
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? EditorPalette.yellow : Color.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        .frame(height: 34)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(style == .none ? "关闭背景效果" : "应用\(style.title)背景")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("backdrop-style-\(style.rawValue)")
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 38)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
        }
    }

    private func swatchColor(_ style: BackdropStyle) -> Color? {
        guard let components = style.solidComponents else { return nil }
        return Color(red: Double(components.red), green: Double(components.green), blue: Double(components.blue))
    }

    // MARK: - Status / hint

    private var statusRow: some View {
        HStack(spacing: 6) {
            Text((model.isDetectingBackdrop ? model.pendingBackdropStyle ?? backdrop.style : backdrop.style).subtitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            Spacer(minLength: 4)
            if model.isDetectingBackdrop {
                ProgressView()
                    .controlSize(.mini)
                    .tint(EditorPalette.yellow)
                    .accessibilityIdentifier("backdrop-detecting")
                Text("正在识别人像或物体主体…")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(EditorPalette.yellow.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text(backdrop.isEnabled ? "本地识别主体 · 原图不变" : "选择样式后自动识别人像或物体主体")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.36))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 30)
    }

    // MARK: - Sliders

    private var sliders: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 18),
                GridItem(.flexible(), spacing: 0)
            ],
            alignment: .leading,
            spacing: 8
        ) {
            sliderCell(
                "虚化强度",
                value: backdrop.blur,
                range: 0...1,
                identifier: "blur",
                enabled: backdrop.style == .blur
            ) { model.setBackdropBlur($0) }

            sliderCell(
                "边缘羽化",
                value: backdrop.feather,
                range: 0...1,
                identifier: "feather",
                enabled: backdrop.isEnabled
            ) { model.setBackdropFeather($0) }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .frame(height: 88, alignment: .top)
    }

    private func sliderCell(
        _ title: String,
        value: Double,
        range: ClosedRange<Double>,
        identifier: String,
        enabled: Bool,
        set: @escaping (Double) -> Void
    ) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(enabled ? 0.58 : 0.28))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(enabled ? EditorPalette.yellow : EditorPalette.yellow.opacity(0.35))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Slider(
                value: Binding(
                    get: { value },
                    set: { set($0) }
                ),
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginBackdropEditing()
                    } else {
                        model.endBackdropEditing()
                    }
                }
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.4)
            .accessibilityLabel("背景\(title)")
            .accessibilityIdentifier("backdrop-slider-\(identifier)")
        }
        .frame(height: 40)
    }
}
