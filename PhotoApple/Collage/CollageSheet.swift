import Observation
import Photos
import SwiftUI
import UIKit

/// 拼图数据模型：加载所选照片、按模板与样式渲染预览并保存到系统相册。
@MainActor
@Observable
final class CollageModel {
    let assets: [PHAsset]
    var template: CollageTemplate = .hero
    var style = CollageStyle()
    private(set) var previewImage: UIImage?
    var isRendering = false
    var isSaving = false
    var toastMessage: String?
    var errorMessage: String?

    private var loadedImages: [UIImage] = []
    private var renderTask: Task<Void, Never>?
    private let imageManager = PHImageManager.default()
    private let maxSourcePixels: CGFloat = 1800

    init(assets: [PHAsset]) {
        self.assets = assets
        let count = assets.count
        template = CollageTemplate.allCases.first(where: { $0.supports(count: count) }) ?? .hero
        Task { await loadImages() }
    }

    func supports(_ candidate: CollageTemplate) -> Bool {
        candidate.supports(count: assets.count)
    }

    func select(_ candidate: CollageTemplate) {
        guard supports(candidate), candidate != template else { return }
        template = candidate
        startRender()
    }

    /// 更新拼图样式（间距 / 圆角 / 背景），带 30ms 取消防抖避免拖动滑杆时堆积渲染。
    func updateStyle(_ newStyle: CollageStyle) {
        let clamped = newStyle.clamped()
        guard clamped != style else { return }
        style = clamped
        startRender()
    }

    func resetStyle() {
        updateStyle(CollageStyle())
    }

    func loadImages() async {
        guard loadedImages.isEmpty else { return }
        isRendering = true
        var images: [UIImage] = []
        for asset in assets {
            if let image = await requestImage(for: asset) {
                images.append(image)
            }
        }
        loadedImages = images
        if images.isEmpty {
            isRendering = false
            errorMessage = "无法读取所选照片，请重试。"
            return
        }
        startRender()
    }

    private func startRender() {
        renderTask?.cancel()
        guard !loadedImages.isEmpty else { return }
        let template = self.template
        let style = self.style
        let images = loadedImages
        isRendering = true
        renderTask = Task { [weak self] in
            // 轻微防抖：滑杆连续变化时只渲染最后一帧。
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled, let self else { return }
            let rendered = CollageComposer.render(
                template: template,
                images: images,
                targetWidth: 1080,
                style: style
            )
            guard !Task.isCancelled, self.template == template, self.style == style else { return }
            self.previewImage = rendered
            self.isRendering = false
            if rendered == nil {
                self.errorMessage = "拼图渲染失败，请重试。"
            }
        }
    }

    private func requestImage(for asset: PHAsset) async -> UIImage? {
        let box = ImageResumeBox()
        return await withCheckedContinuation { continuation in
            let longEdge = CGFloat(max(asset.pixelWidth, asset.pixelHeight))
            let scale = longEdge > maxSourcePixels ? maxSourcePixels / longEdge : 1
            let target = CGSize(
                width: max(64, CGFloat(asset.pixelWidth) * scale),
                height: max(64, CGFloat(asset.pixelHeight) * scale)
            )
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            imageManager.requestImage(
                for: asset,
                targetSize: target,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    if box.markResumed() {
                        continuation.resume(returning: nil)
                    }
                    return
                }
                let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                guard !degraded else { return }
                if box.markResumed() {
                    continuation.resume(returning: image)
                }
            }
        }
    }

    func save() async {
        guard let image = previewImage, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = "未获得相册写入权限，请在系统设置中允许添加照片。"
            return
        }

        guard let data = image.jpegData(compressionQuality: 0.95) else {
            errorMessage = "保存失败：无法编码图片"
            return
        }
        do {
            try await PhotoLibraryWriter.addImageData(data)
            Haptics.notify(.success)
            withAnimation(.snappy(duration: 0.22)) {
                toastMessage = "已保存到图库"
            }
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

nonisolated private final class ImageResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func markResumed() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !resumed else { return false }
        resumed = true
        return true
    }
}

/// 全屏拼图工作台：预览 + 模板切换 + 间距/圆角/背景样式 + 保存到图库。
/// 由图库 fullScreenCover 进入，页面内不再有 alert / sheet 弹窗。
struct CollageSheet: View {
    @State private var model: CollageModel
    @Environment(\.dismiss) private var dismiss

    init(assets: [PHAsset]) {
        _model = State(initialValue: CollageModel(assets: assets))
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.048).ignoresSafeArea()

            VStack(spacing: 8) {
                topBar

                if let error = model.errorMessage {
                    EditorNoticeBanner(
                        text: error,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        actionTitle: "知道了"
                    ) {
                        model.errorMessage = nil
                    }
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                previewArea
                    .padding(.horizontal, 16)
                    .frame(maxHeight: .infinity)
                    .layoutPriority(1)

                stylePanel
                    .padding(.horizontal, 12)

                saveButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
        }
        .preferredColorScheme(.dark)
        .animation(.snappy(duration: 0.24), value: model.errorMessage)
        .overlay(alignment: .bottom) {
            if let toast = model.toastMessage {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.78), in: .capsule)
                    .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
                    .padding(.bottom, 72)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: model.toastMessage) { _, newValue in
            guard newValue != nil else { return }
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                withAnimation(.snappy(duration: 0.25)) {
                    model.toastMessage = nil
                }
            }
        }
        #if DEBUG
        .task {
            guard ProcessInfo.processInfo.environment["PHOTOAPPLE_SCREENSHOT_MODE"] == "1" else { return }
            let env = ProcessInfo.processInfo.environment
            try? await Task.sleep(for: .milliseconds(500))
            if let raw = env["PHOTOAPPLE_COLLAGE_TEMPLATE"],
               let template = CollageTemplate(rawValue: raw),
               model.supports(template) {
                model.select(template)
            }
            if let rawPalette = env["PHOTOAPPLE_COLLAGE_PALETTE"],
               let palette = CollagePalette(rawValue: rawPalette) {
                var style = model.style
                style.palette = palette
                model.updateStyle(style)
            }
        }
        #endif
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("collage-close")

            Spacer(minLength: 4)

            VStack(spacing: 1) {
                Text("拼图")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("\(model.template.title) · \(model.template.subtitle) · 已选 \(model.assets.count) 张")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            Spacer(minLength: 4)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.resetStyle()
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("重置拼图样式")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(.white.opacity(0.07), lineWidth: 1)
                )

            if let preview = model.previewImage {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.5), radius: 16, x: 0, y: 8)
                    .padding(12)
                    .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("正在生成拼图…")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            if model.isRendering, model.previewImage != nil {
                ProgressView()
                    .tint(.white)
                    .padding(10)
                    .background(.black.opacity(0.45), in: .circle)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 220)
        .animation(.easeInOut(duration: 0.18), value: model.previewImage)
    }

    // MARK: - Style panel

    private var stylePanel: some View {
        VStack(spacing: 10) {
            templatePicker

            backgroundRow

            compactSlider(
                title: "间距",
                value: Binding(
                    get: { model.style.gapScale },
                    set: { newValue in
                        var style = model.style
                        style.gapScale = newValue
                        model.updateStyle(style)
                    }
                ),
                range: 0.3...2.0,
                display: String(format: "%.1f×", model.style.gapScale)
            )

            compactSlider(
                title: "圆角",
                value: Binding(
                    get: { model.style.cornerScale },
                    set: { newValue in
                        var style = model.style
                        style.cornerScale = newValue
                        model.updateStyle(style)
                    }
                ),
                range: 0...3.0,
                display: "\(Int((model.style.cornerScale * 100).rounded()))%"
            )
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var templatePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CollageTemplate.allCases) { template in
                    templateChip(template)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private func templateChip(_ template: CollageTemplate) -> some View {
        let isSelected = model.template == template
        let isEnabled = model.supports(template)
        return Button {
            guard isEnabled else { return }
            Haptics.selection()
            withAnimation(.snappy(duration: 0.22)) {
                model.select(template)
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol(for: template))
                    .font(.system(size: 15, weight: .semibold))
                Text(template.title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(template.subtitle)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .opacity(isSelected ? 0.62 : 0.48)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(isEnabled ? 0.9 : 0.3))
            .frame(width: 92, height: 66)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isSelected ? Color.yellow : Color.white.opacity(isEnabled ? 0.075 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(isSelected ? Color.clear : Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityLabel("\(template.title)，\(template.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func symbol(for template: CollageTemplate) -> String {
        switch template {
        case .grid4: return "square.grid.2x2.fill"
        case .hero: return "rectangle.split.2x1.fill"
        case .magazine: return "newspaper.fill"
        case .filmstrip: return "film.fill"
        case .polaroid: return "photo.on.rectangle.angled"
        }
    }

    private var backgroundRow: some View {
        HStack(spacing: 6) {
            Text("背景")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 30, alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(CollagePalette.allCases) { palette in
                        let isSelected = model.style.palette == palette
                        let swatchColor = palette.color ?? model.template.backgroundColor
                        Button {
                            Haptics.selection()
                            var style = model.style
                            style.palette = palette
                            model.updateStyle(style)
                        } label: {
                            Circle()
                                .fill(Color(uiColor: swatchColor))
                                .frame(width: 24, height: 24)
                                .overlay {
                                    Circle().stroke(.white.opacity(0.25), lineWidth: 0.8)
                                    if isSelected {
                                        Circle().stroke(Color.yellow, lineWidth: 2.4)
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("背景 \(palette.title)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 1)
            }
        }
        .frame(height: 32)
    }

    private func compactSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        display: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 30, alignment: .leading)
            Slider(value: value, in: range)
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel(title)
            Text(display)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
    }

    private var saveButton: some View {
        Button {
            Haptics.impact(.light)
            Task { await model.save() }
        } label: {
            HStack(spacing: 8) {
                if model.isSaving {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(model.isSaving ? "正在保存…" : "保存到图库")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.yellow, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(model.previewImage == nil || model.isSaving || model.isRendering)
        .opacity(model.previewImage == nil || model.isRendering ? 0.45 : 1)
        .accessibilityLabel("保存拼图到图库")
    }
}