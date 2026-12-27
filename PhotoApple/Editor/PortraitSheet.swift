import Observation
import SwiftUI

/// 人像精修面板：一键美颜、磨皮/美白/祛痘/肤色、五官微调与面部立体光影。
struct PortraitSheet: View {
    @Bindable var model: PhotoEditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDetent: PresentationDetent = .height(660)

    private var settings: PortraitSettings { model.recipe.portrait }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    previewCard

                    if model.supportsPortrait {
                        oneTapCard
                        skinSection
                        featureSection
                        contourSection
                        resetRow
                    } else {
                        noFaceHint
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .background(Color(red: 0.055, green: 0.055, blue: 0.065).ignoresSafeArea())
            .navigationTitle("人像精修")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        model.cancelPortraitEditing()
                        dismiss()
                    }
                    .foregroundStyle(.white.opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.yellow)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.height(660), .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Color(red: 0.055, green: 0.055, blue: 0.065))
        .onAppear {
            model.beginPortraitEditing()
        }
        .onDisappear {
            model.endPortraitEditing()
        }
    }

    // MARK: - Preview

    private var previewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.09), Color.white.opacity(0.035)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let image = model.previewImage ?? model.originalImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 5)
                    .padding(10)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(height: 184)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            if !settings.isIdentity {
                Text("实时预览")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.35), in: .capsule)
                    .padding(10)
            }
        }
    }

    // MARK: - One tap

    private var oneTapCard: some View {
        Button {
            Haptics.impact(.light)
            withAnimation(.snappy(duration: 0.22)) {
                model.applyOneTapBeauty()
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .frame(width: 44, height: 44)
                    .background(Color.yellow.opacity(0.14), in: .circle)

                VStack(alignment: .leading, spacing: 3) {
                    Text("一键美颜")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("自然质感 · 保留肌理 · 自动匹配肤色与光影")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: settings == .oneTapBeauty ? "checkmark.circle.fill" : "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(settings == .oneTapBeauty ? Color.black : Color.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .background(
                        Circle().fill(settings == .oneTapBeauty ? Color.yellow : Color.white.opacity(0.09))
                    )
            }
            .padding(12)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(settings == .oneTapBeauty ? Color.yellow.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
        )
        .accessibilityLabel("一键美颜")
    }

    // MARK: - Sections

    private var skinSection: some View {
        sliderCard(title: "肤质", symbol: "sparkles") {
            sliderRow(
                title: "磨皮",
                symbol: "drop.fill",
                valueText: percent(settings.smooth),
                value: Binding(
                    get: { settings.smooth },
                    set: { newValue in update { $0.smooth = newValue } }
                ),
                range: 0...1
            )
            sliderRow(
                title: "美白",
                symbol: "sun.max.fill",
                valueText: percent(settings.whiten),
                value: Binding(
                    get: { settings.whiten },
                    set: { newValue in update { $0.whiten = newValue } }
                ),
                range: 0...1
            )
            sliderRow(
                title: "祛痘",
                symbol: "bandage.fill",
                valueText: percent(settings.blemish),
                value: Binding(
                    get: { settings.blemish },
                    set: { newValue in update { $0.blemish = newValue } }
                ),
                range: 0...1
            )
            sliderRow(
                title: "肤色",
                symbol: "thermometer.medium",
                valueText: signedPercent(settings.skinTone),
                value: Binding(
                    get: { settings.skinTone },
                    set: { newValue in update { $0.skinTone = newValue } }
                ),
                range: -1...1
            )
        }
    }

    private var featureSection: some View {
        sliderCard(title: "五官微调", symbol: "face.smiling") {
            sliderRow(
                title: "瘦脸",
                symbol: "person.crop.circle",
                valueText: percent(settings.faceSlim),
                value: Binding(
                    get: { settings.faceSlim },
                    set: { newValue in update { $0.faceSlim = newValue } }
                ),
                range: 0...1
            )
            sliderRow(
                title: "大眼",
                symbol: "eye.fill",
                valueText: percent(settings.eyeSize),
                value: Binding(
                    get: { settings.eyeSize },
                    set: { newValue in update { $0.eyeSize = newValue } }
                ),
                range: 0...1
            )
            sliderRow(
                title: "鼻翼",
                symbol: "triangle",
                valueText: percent(settings.noseSlim),
                value: Binding(
                    get: { settings.noseSlim },
                    set: { newValue in update { $0.noseSlim = newValue } }
                ),
                range: 0...1
            )
        }
    }

    private var contourSection: some View {
        sliderCard(title: "立体光影", symbol: "light.max") {
            sliderRow(
                title: "立体",
                symbol: "circle.hexagongrid.fill",
                valueText: percent(settings.contour),
                value: Binding(
                    get: { settings.contour },
                    set: { newValue in update { $0.contour = newValue } }
                ),
                range: 0...1
            )
        }
    }

    private func sliderCard<Content: View>(
        title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }
            content()
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func sliderRow(
        title: String,
        symbol: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
                .tint(.yellow)
        }
    }

    private var noFaceHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.yellow.opacity(0.9))
            Text("未检测到人脸")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("人像精修支持清晰正面的人像照片。请换一张照片后重试。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: 20))
    }

    private var resetRow: some View {
        HStack {
            Spacer()
            Button {
                Haptics.selection()
                withAnimation(.snappy(duration: 0.22)) {
                    model.resetPortrait()
                }
            } label: {
                Label("恢复自然状态", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.white.opacity(0.07), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(settings.isIdentity)
            .opacity(settings.isIdentity ? 0.4 : 1)
            Spacer()
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func update(_ mutate: (inout PortraitSettings) -> Void) {
        var next = model.recipe.portrait
        mutate(&next)
        model.updatePortrait(next)
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))"
    }

    private func signedPercent(_ value: Double) -> String {
        String(format: "%+.0f", value * 100)
    }
}