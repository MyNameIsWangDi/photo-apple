@preconcurrency import Photos
import SwiftUI

struct PhotoEditorView: View {
    let asset: PHAsset

    @State private var model: PhotoEditorModel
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

            if model.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .preferredColorScheme(.dark)
        .task { await model.load() }
        .alert("提示", isPresented: alertBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? model.savedMessage ?? "")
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

            Button {
                Task { await model.saveCopy() }
            } label: {
                if model.isSaving {
                    ProgressView().controlSize(.small)
                } else {
                    Text("保存副本")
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
            presetRow

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)

            toolRow
            sliderRow
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    private var presetRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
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
                ForEach(EditTool.allCases) { tool in
                    toolButton(tool)
                }
            }
            .padding(.vertical, 2)
        }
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