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
        let assets = self.assets
        // 并行请求所选照片，9 张图时也能明显缩短首屏等待；结果按原始顺序回填。
        let payloads: [Int: ImagePayload] = await withTaskGroup(of: (Int, ImagePayload).self) { group in
            for (index, asset) in assets.enumerated() {
                let box = PhotoAssetBox(asset: asset)
                group.addTask { [weak self] in
                    let image = await self?.requestImage(for: box.asset)
                    return (index, ImagePayload(image: image))
                }
            }
            var results: [Int: ImagePayload] = [:]
            for await (index, payload) in group {
                results[index] = payload
            }
            return results
        }
        // 统一在主线程归一化为 .up，后台合成器即可直接绘制。
        let images: [UIImage] = assets.indices.compactMap { index in
            payloads[index]?.image?.normalizedUp()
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
        let images = CollageImageBox(loadedImages)
        isRendering = true
        renderTask = Task.detached(priority: .userInitiated) { [weak self] in
            // 轻微防抖：滑杆连续变化时只渲染最后一帧；离屏绘制放到后台，避免拖动与切换模板时卡住主线程。
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            let rendered = CollageComposer.render(
                template: template,
                images: images.images,
                targetWidth: 1080,
                style: style
            ).map(CollageRenderResult.init)
            await MainActor.run {
                guard let self, !Task.isCancelled, self.template == template, self.style == style else { return }
                let image = rendered?.image
                self.previewImage = image
                self.isRendering = false
                if image == nil {
                    self.errorMessage = "拼图渲染失败，请重试。"
                } else {
                    self.errorMessage = nil
                }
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

/// 跨后台任务传递拼图源图数组（UIImage 只读，统一在主线程归一化后用于离屏绘制）。
nonisolated private final class CollageImageBox: @unchecked Sendable {
    let images: [UIImage]
    init(_ images: [UIImage]) { self.images = images }
}

/// 跨后台任务回传拼图渲染结果。
nonisolated private struct CollageRenderResult: @unchecked Sendable {
    let image: UIImage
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
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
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
                    .padding(.vertical, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                previewArea
                    .frame(maxHeight: .infinity)
                    .layoutPriority(1)

                stylePanel

                saveButton
            }
        }
        .preferredColorScheme(.dark)
        .animation(.snappy(duration: 0.24), value: model.errorMessage)
        .overlay(alignment: .bottom) {
            if let toast = model.toastMessage {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(EditorPalette.yellow)
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Color.black.opacity(0.9))
                .overlay {
                    Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
                }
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
        HStack(spacing: 6) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 44, height: 48)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("collage-close")

            VStack(spacing: 1) {
                Text("拼图")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(model.template.title) · \(model.template.subtitle) · 已选 \(model.assets.count) 张")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.resetStyle()
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .frame(width: 44, height: 48)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重置拼图样式")
        }
        .padding(.horizontal, 4)
        .frame(height: 48)
        .background(EditorPalette.dock)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            Color(white: 0.035)
                .ignoresSafeArea(edges: .horizontal)

            if let preview = model.previewImage {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .padding(16)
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
                    .tint(EditorPalette.yellow)
                    .padding(10)
                    .background(Color.black.opacity(0.72))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 220)
        .clipped()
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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(EditorPalette.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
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
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                Text(template.subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .opacity(isSelected ? 0.62 : 0.48)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(isEnabled ? 0.88 : 0.3))
            .frame(width: 84, height: 64)
            .background(isSelected ? EditorPalette.yellow : Color.white.opacity(isEnabled ? 0.07 : 0.035))
            .overlay(alignment: .bottom) {
                if isSelected {
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 2)
                }
            }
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

            HStack(spacing: 6) {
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
                Spacer(minLength: 0)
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
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.68))
                .frame(width: 32, alignment: .leading)
            Slider(value: value, in: range)
                .tint(EditorPalette.yellow)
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
                    .font(.system(size: 15, weight: .bold))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(EditorPalette.yellow)
        }
        .buttonStyle(.plain)
        .disabled(model.previewImage == nil || model.isSaving || model.isRendering)
        .opacity(model.previewImage == nil || model.isRendering ? 0.45 : 1)
        .accessibilityLabel("保存拼图到图库")
        .background(EditorPalette.yellow.ignoresSafeArea(edges: .bottom))
    }
}