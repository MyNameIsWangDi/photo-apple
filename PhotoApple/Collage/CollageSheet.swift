import Observation
import Photos
import SwiftUI
import UIKit

/// 拼图数据模型：加载所选照片、按模板渲染预览并保存到系统相册。
@MainActor
@Observable
final class CollageModel {
    let assets: [PHAsset]
    var template: CollageTemplate = .hero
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
        let images = loadedImages
        isRendering = true
        renderTask = Task { [weak self] in
            guard let self else { return }
            let rendered = CollageComposer.render(template: template, images: images, targetWidth: 1080)
            guard !Task.isCancelled, self.template == template else { return }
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

nonisolated private final class CollageImageBox: @unchecked Sendable {
    let image: UIImage

    init(image: UIImage) {
        self.image = image
    }
}

/// 拼图面板：预览 + 模板切换 + 保存到图库。
struct CollageSheet: View {
    @State private var model: CollageModel
    @Environment(\.dismiss) private var dismiss

    init(assets: [PHAsset]) {
        _model = State(initialValue: CollageModel(assets: assets))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                previewArea
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 14)

                instructionRow

                templatePicker
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                saveButton
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
            }
            .background(Color(red: 0.04, green: 0.04, blue: 0.048).ignoresSafeArea())
            .navigationTitle("拼图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white.opacity(0.82))
                        .accessibilityIdentifier("collage-close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text("已选 \(model.assets.count) 张")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Color(red: 0.04, green: 0.04, blue: 0.048))
        .alert("提示", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toastMessage {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.72), in: .capsule)
                    .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
                    .padding(.bottom, 92)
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
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(.white.opacity(0.07), lineWidth: 1)
                )

            if let preview = model.previewImage {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.5), radius: 16, x: 0, y: 8)
                    .padding(12)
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
        .frame(height: 360)
    }

    private var instructionRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.yellow)
            Text(model.template.title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
            Text("· \(model.template.subtitle)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
            Spacer()
            Text("\(model.assets.count) 张")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Template picker

    private var templatePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(CollageTemplate.allCases) { template in
                    templateChip(template)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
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
            VStack(spacing: 4) {
                Image(systemName: symbol(for: template))
                    .font(.system(size: 17, weight: .semibold))
                Text(template.title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(template.subtitle)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.black.opacity(0.58) : Color.white.opacity(0.42))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(isEnabled ? 0.9 : 0.3))
            .frame(width: 102, height: 78)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSelected ? Color.yellow : Color.white.opacity(isEnabled ? 0.075 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? Color.clear : Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.62)
        .accessibilityLabel("\(template.title)，\(template.subtitle)")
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