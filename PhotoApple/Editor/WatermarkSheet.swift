import Observation
import SwiftUI

/// 修图「水印边框」面板：实时预览白边、黑边、拍立得、胶片四种画框与签名水印。
struct WatermarkSheet: View {
    @Bindable var model: PhotoEditorModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTextFieldFocused: Bool
    @State private var selectedDetent: PresentationDetent = .height(620)

    private var settings: WatermarkSettings { model.recipe.watermark }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    previewCard
                    styleSection

                    if settings.isEnabled {
                        textSection
                        optionsSection
                        slidersSection
                        resetRow
                    } else {
                        emptyHint
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(red: 0.055, green: 0.055, blue: 0.065).ignoresSafeArea())
            .navigationTitle("水印边框")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        isTextFieldFocused = false
                        model.cancelWatermarkEditing()
                        dismiss()
                    }
                    .foregroundStyle(.white.opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        isTextFieldFocused = false
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.yellow)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.height(620), .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Color(red: 0.055, green: 0.055, blue: 0.065))
        .onAppear {
            model.beginWatermarkEditing()
        }
        .onDisappear {
            model.endWatermarkEditing()
        }
        .onChange(of: isTextFieldFocused) { _, focused in
            withAnimation(.snappy(duration: 0.25)) {
                selectedDetent = focused ? .large : .height(620)
            }
        }
        .onChange(of: settings.text) { _, newValue in
            if newValue.count > 24 {
                updateSettings { $0.text = String(newValue.prefix(24)) }
            }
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
                    .clipShape(.rect(cornerRadius: 5))
                    .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 5)
                    .padding(12)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(height: 188)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            if settings.isEnabled {
                Text("实时预览")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.35), in: .capsule)
                    .padding(10)
            }
        }
        .animation(.snappy(duration: 0.2), value: settings.style)
    }

    // MARK: - Style

    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("边框样式")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WatermarkFrameStyle.allCases) { style in
                        styleChip(style)
                    }
                }
                .padding(.vertical, 2)
            }
            Text(settings.style.subtitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func styleChip(_ style: WatermarkFrameStyle) -> some View {
        let isSelected = settings.style == style
        return Button {
            Haptics.selection()
            withAnimation(.snappy(duration: 0.22)) {
                model.setWatermarkStyle(style)
            }
        } label: {
            HStack(spacing: 5) {
                if style != .none {
                    Image(systemName: "rectangle.portrait")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(style.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.92))
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? Color.yellow : Color.white.opacity(0.08))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(.white.opacity(isSelected ? 0 : 0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var emptyHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.below.photo")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.yellow.opacity(0.9))
            Text("选择一种边框样式")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("白边、黑边、拍立得、胶片、杂志、票根或节日画框，支持自定义签名文字、日期、对齐、粗细与字号。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 26)
        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: 20))
    }

    // MARK: - Text

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("水印文字")
            HStack(spacing: 10) {
                Image(systemName: "signature")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.yellow)
                TextField(
                    "输入签名文字（最多 24 字）",
                    text: Binding(
                        get: { settings.text },
                        set: { newValue in
                            updateSettings { $0.text = String(newValue.prefix(24)) }
                        }
                    )
                )
                .focused($isTextFieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { isTextFieldFocused = false }
                .foregroundStyle(.white)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .tint(.yellow)

                if !settings.text.isEmpty {
                    Button {
                        updateSettings { $0.text = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空水印文字")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isTextFieldFocused ? Color.yellow.opacity(0.7) : Color.white.opacity(0.10), lineWidth: 1)
            )
        }
    }

    // MARK: - Options

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("日期与对齐")
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text("显示拍摄日期")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(datePreviewText)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                Toggle(
                    "",
                    isOn: Binding(
                        get: { settings.showDate },
                        set: { newValue in
                            updateSettings { $0.showDate = newValue }
                        }
                    )
                )
                .labelsHidden()
                .tint(.yellow)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 14))

            Picker(
                "对齐方式",
                selection: Binding(
                    get: { settings.alignment },
                    set: { newValue in
                        updateSettings { $0.alignment = newValue }
                    }
                )
            ) {
                ForEach(WatermarkAlignment.allCases) { alignment in
                    Text(alignment.title).tag(alignment)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Sliders

    private var slidersSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("边框与字号")
            sliderRow(
                title: "边框粗细",
                symbol: "rectangle.inset.filled",
                valueText: "\(Int((settings.borderWidth * 100).rounded()))%",
                value: Binding(
                    get: { settings.borderWidth },
                    set: { newValue in
                        updateSettings { $0.borderWidth = newValue }
                    }
                ),
                range: 0.03...0.12
            )
            sliderRow(
                title: "水印字号",
                symbol: "textformat.size",
                valueText: "\(Int((settings.fontSize * 100).rounded()))%",
                value: Binding(
                    get: { settings.fontSize },
                    set: { newValue in
                        updateSettings { $0.fontSize = newValue }
                    }
                ),
                range: 0.018...0.06
            )
            Text(model.isLivePhoto ? "静态照片会把水印作为新照片保存；实况动态画面仅同步调色、滤镜与人像。" : "水印会作为新照片保存，原图保持不变。")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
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

    private var resetRow: some View {
        HStack {
            Spacer()
            Button {
                Haptics.selection()
                withAnimation(.snappy(duration: 0.22)) {
                    model.updateWatermark(WatermarkSettings(style: settings.style))
                }
            } label: {
                Label("恢复默认参数", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.white.opacity(0.07), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(settings == WatermarkSettings(style: settings.style))
            .opacity(settings == WatermarkSettings(style: settings.style) ? 0.4 : 1)
            Spacer()
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.55))
            .textCase(nil)
    }

    private func updateSettings(_ mutate: (inout WatermarkSettings) -> Void) {
        var next = model.recipe.watermark
        mutate(&next)
        model.updateWatermark(next)
    }

    private var datePreviewText: String {
        Self.dateFormatter.string(from: model.asset.creationDate ?? Date())
    }
}