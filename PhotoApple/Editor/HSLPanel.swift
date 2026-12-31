import SwiftUI

/// 分色（HSL）面板：八条色相带独立调整色相 / 饱和度 / 明度，直角平面样式与全局一致。
struct HSLPanel: View {
    let model: PhotoEditorModel

    private var band: HSLBand { model.selectedHSLBand }
    private var adjustment: HSLAdjustment { model.recipe.hsl.adjustment(for: band) }

    var body: some View {
        VStack(spacing: 0) {
            header
            bandRow
            VStack(spacing: 2) {
                ForEach(HSLChannel.allCases) { channel in
                    sliderRow(channel)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("分色")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)

            Text(model.recipe.hsl.isIdentity ? "未调整" : "已调整 \(model.recipe.hsl.adjustedBandCount)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(model.recipe.hsl.isIdentity ? Color.white.opacity(0.38) : EditorPalette.yellow)
                .accessibilityIdentifier("hsl-state")

            Spacer(minLength: 4)

            Text("\(band.accessibilityTitle)通道")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(band.swatchColor)

            Button {
                model.resetHSLBand()
            } label: {
                Text("重置")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(adjustment.isIdentity ? Color.white.opacity(0.28) : EditorPalette.yellow)
                    .frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(adjustment.isIdentity)
            .accessibilityLabel("重置\(band.accessibilityTitle)分色")
            .accessibilityIdentifier("hsl-reset")

            if !model.recipe.hsl.isIdentity {
                Button {
                    model.resetHSLAll()
                } label: {
                    Text("全部")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                        .frame(height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重置全部分色")
                .accessibilityIdentifier("hsl-reset-all")
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    private var bandRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(HSLBand.allCases) { item in
                        let isSelected = item == band
                        Button {
                            model.selectHSLBand(item)
                        } label: {
                            VStack(spacing: 3) {
                                HStack(spacing: 5) {
                                    Rectangle()
                                        .fill(item.swatchColor)
                                        .frame(width: 6, height: 6)
                                    Text(item.title)
                                        .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.56))
                                        .lineLimit(1)
                                }
                                Rectangle()
                                    .fill(isSelected ? EditorPalette.yellow : Color.clear)
                                    .frame(width: 20, height: 2)
                            }
                            .frame(height: 34)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                        .accessibilityLabel("\(item.accessibilityTitle)分色")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier("hsl-band-\(item.rawValue)")
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 36)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(EditorPalette.softHairline).frame(height: 0.5)
            }
            .onAppear {
                proxy.scrollTo(band.id, anchor: .center)
            }
            .onChange(of: band) { _, newBand in
                withAnimation(.snappy(duration: 0.2)) {
                    proxy.scrollTo(newBand.id, anchor: .center)
                }
            }
        }
    }

    private func sliderRow(_ channel: HSLChannel) -> some View {
        HStack(spacing: 10) {
            Text(channel.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 32, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { adjustment.value(for: channel) },
                    set: { model.setHSLValue($0, for: channel) }
                ),
                in: channel.range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginHSLEditing()
                    } else {
                        model.endHSLEditing()
                    }
                }
            )
            .tint(EditorPalette.yellow)
            .controlSize(.small)
            .accessibilityLabel("\(band.accessibilityTitle)\(channel.title)")
            .accessibilityIdentifier("hsl-slider-\(channel.rawValue)")

            Text(channel.displayValue(adjustment.value(for: channel)))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(EditorPalette.yellow)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 48, alignment: .trailing)
        }
        .frame(height: 38)
    }
}

extension HSLBand {
    var swatchColor: Color {
        switch self {
        case .red: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .orange: return Color(red: 1.0, green: 0.56, blue: 0.16)
        case .yellow: return Color(red: 0.98, green: 0.83, blue: 0.18)
        case .green: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .aqua: return Color(red: 0.14, green: 0.78, blue: 0.82)
        case .blue: return Color(red: 0.16, green: 0.48, blue: 1.0)
        case .purple: return Color(red: 0.62, green: 0.36, blue: 1.0)
        case .magenta: return Color(red: 0.96, green: 0.25, blue: 0.68)
        }
    }
}
