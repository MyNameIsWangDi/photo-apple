@preconcurrency import Photos
import CoreImage
import Foundation
import Observation
import UIKit

@Observable
final class PhotoEditorModel {
    let asset: PHAsset

    var recipe = EditRecipe()
    var selectedTool: EditTool = .exposure
    var activePreset: EditPreset? = .original
    var presetIntensity: Double = 1.0

    var originalImage: UIImage?
    var previewImage: UIImage?
    var isLoading = true
    var isSaving = false
    var errorMessage: String?
    var savedMessage: String?
    var statusMessage: String?
    var isFavorite: Bool
    var isComparing = false
    var analysis: ImageAnalysis?
    var faceGeometry: FaceGeometry?

    var histogram: [Double] { analysis?.histogram ?? [] }
    var canAutoEnhance: Bool { sourceAnalysis != nil }
    var supportsPortrait: Bool { faceGeometry != nil }
    var isLivePhoto: Bool {
        asset.mediaType == .image && asset.mediaSubtypes.contains(.photoLive)
    }
    var showsPresetIntensity: Bool {
        activePreset != nil && activePreset != .original
    }

    private let imageManager = PHCachingImageManager()
    private let ciContext = CIContext()
    private var sourceCIImage: CIImage?
    private var sourceAnalysis: ImageAnalysis?
    private let maxPreviewDimension: CGFloat = 1600

    private var undoStack: [EditRecipe] = []
    private var redoStack: [EditRecipe] = []
    private var sliderBaseline: EditRecipe?
    private var watermarkBaseline: EditRecipe?
    private var portraitBaseline: EditRecipe?

    init(asset: PHAsset) {
        self.asset = asset
        self.isFavorite = asset.isFavorite
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    // MARK: - Loading

    func load() async {
        guard originalImage == nil else { return }
        isLoading = true
        defer { isLoading = false }

        let size = CGSize(width: maxPreviewDimension, height: maxPreviewDimension)
        let image = await requestImage(targetSize: size, contentMode: .aspectFit, resizeMode: .exact)
        guard let image else {
            errorMessage = "无法加载照片"
            return
        }

        let normalized = image.normalizedUp()
        originalImage = normalized
        previewImage = normalized
        if let cgImage = normalized.cgImage {
            sourceCIImage = CIImage(cgImage: cgImage)
            sourceAnalysis = ImageStatistics.analyze(cgImage)
            analysis = sourceAnalysis
            faceGeometry = FaceDetector.detect(in: cgImage)
        } else {
            errorMessage = "无法解析照片像素"
        }
    }

    // MARK: - Adjustments

    /// 滑块开始拖动：记录基准状态，整段拖动只生成一条撤销记录。
    func beginSliderEdit() {
        if sliderBaseline == nil {
            sliderBaseline = recipe
        }
        if activePreset != nil {
            activePreset = nil
        }
    }

    func setSelectedValue(_ value: Double) {
        if sliderBaseline == nil {
            sliderBaseline = recipe
        }
        if activePreset != nil {
            activePreset = nil
        }
        recipe.set(value, for: selectedTool)
        rerender()
    }

    func endSliderEdit() {
        guard let baseline = sliderBaseline else { return }
        sliderBaseline = nil
        recordHistory(from: baseline)
    }

    func selectPreset(_ preset: EditPreset) {
        if preset == .original {
            presetIntensity = 1.0
            applyRecipe(EditRecipe(), preset: .original)
            return
        }
        presetIntensity = 1.0
        // 风格预设只影响色彩与影调，保留当前的人像、水印与裁剪旋转。
        let target = recipe.applyingStyle(from: preset.recipe, intensity: 1.0)
        applyRecipe(target, preset: preset)
    }

    // MARK: - Preset intensity

    func beginPresetIntensityEditing() {
        if sliderBaseline == nil {
            sliderBaseline = recipe
        }
    }

    func setPresetIntensity(_ value: Double) {
        guard let preset = activePreset, preset != .original else { return }
        if sliderBaseline == nil {
            sliderBaseline = recipe
        }
        let clamped = min(max(value, 0), 1)
        presetIntensity = clamped
        recipe = recipe.applyingStyle(from: preset.recipe, intensity: clamped)
        rerender()
    }

    func endPresetIntensityEditing() {
        guard let baseline = sliderBaseline else { return }
        sliderBaseline = nil
        recordHistory(from: baseline)
    }

    // MARK: - Portrait

    /// 打开人像面板时记录基准，整段编辑合并为一条撤销记录。
    func beginPortraitEditing() {
        portraitBaseline = recipe
        sliderBaseline = nil
    }

    func endPortraitEditing() {
        guard let baseline = portraitBaseline else { return }
        portraitBaseline = nil
        recordHistory(from: baseline)
    }

    /// 取消本次人像编辑，回退到打开面板前的状态。
    func cancelPortraitEditing() {
        guard let baseline = portraitBaseline else { return }
        portraitBaseline = nil
        recipe = baseline
        rerender()
    }

    func updatePortrait(_ settings: PortraitSettings) {
        let clamped = settings.clamped()
        guard recipe.portrait != clamped else { return }
        var updated = recipe
        updated.portrait = clamped
        recipe = updated
        rerender()
    }

    /// 一键美颜：轻度磨皮、美白、祛痘、肤色、五官微调与立体光影。
    func applyOneTapBeauty() {
        guard supportsPortrait else {
            statusMessage = "未检测到人脸，无法应用一键美颜"
            return
        }
        var updated = recipe
        updated.portrait = .oneTapBeauty
        recipe = updated
        rerender()
        statusMessage = "已应用一键美颜，可继续微调"
    }

    func resetPortrait() {
        updatePortrait(PortraitSettings())
    }

    // MARK: - Watermark & frame

    /// 打开水印面板时记录基准，整段编辑合并为一条撤销记录。
    func beginWatermarkEditing() {
        watermarkBaseline = recipe
        sliderBaseline = nil
    }

    func endWatermarkEditing() {
        guard let baseline = watermarkBaseline else { return }
        watermarkBaseline = nil
        recordHistory(from: baseline)
    }

    /// 取消本次水印编辑，回退到打开面板前的状态。
    func cancelWatermarkEditing() {
        guard let baseline = watermarkBaseline else { return }
        watermarkBaseline = nil
        recipe = baseline
        rerender()
    }

    /// 实时更新水印参数并重绘预览；是否写入撤销历史由面板开关统一处理。
    func updateWatermark(_ settings: WatermarkSettings) {
        guard recipe.watermark != settings else { return }
        var updated = recipe
        updated.watermark = settings
        recipe = updated
        rerender()
    }

    /// 快速切换边框样式（供面板样式胶囊使用）。
    func setWatermarkStyle(_ style: WatermarkFrameStyle) {
        var settings = recipe.watermark
        settings.style = style
        updateWatermark(settings)
    }

    // MARK: - Crop & rotate

    func setCropAspect(_ aspect: CropAspect) {
        guard recipe.cropAspect != aspect else { return }
        var updated = recipe
        updated.cropAspect = aspect
        applyRecipe(updated, preset: activePreset)
    }

    func rotateClockwise() {
        var updated = recipe
        updated.rotateQuarterTurns = (recipe.rotateQuarterTurns + 1) % 4
        applyRecipe(updated, preset: activePreset)
    }

    func toggleFlipHorizontal() {
        var updated = recipe
        updated.flipHorizontal.toggle()
        applyRecipe(updated, preset: activePreset)
    }

    func resetCropAndRotation() {
        guard recipe.hasCropOrRotation else { return }
        var updated = recipe
        updated.cropAspect = .original
        updated.rotateQuarterTurns = 0
        updated.flipHorizontal = false
        applyRecipe(updated, preset: activePreset)
    }

    func resetSelectedTool() {
        var updated = recipe
        updated.set(recipe.neutralValue(for: selectedTool), for: selectedTool)
        applyRecipe(updated, preset: nil)
    }

    func resetAll() {
        presetIntensity = 1.0
        applyRecipe(EditRecipe(), preset: .original)
    }

    /// 一键自动增强：以原图平均亮度为依据自动调整曝光、对比与影调。
    func autoEnhance() {
        guard let sourceAnalysis else { return }
        let updated = AutoEnhance.recipe(from: recipe, analysis: sourceAnalysis)
        applyRecipe(updated, preset: nil)
        statusMessage = "已应用自动增强，可继续微调或撤销"
    }

    /// 拷贝当前编辑参数为 JSON 文本到系统剪贴板，可粘贴到其他照片。
    func copyEdits() {
        guard let data = try? JSONEncoder().encode(recipe),
              let text = String(data: data, encoding: .utf8) else {
            errorMessage = "拷贝编辑参数失败"
            return
        }
        UIPasteboard.general.string = text
        statusMessage = "已拷贝编辑参数"
    }

    /// 从剪贴板粘贴编辑参数；若与某个预设完全一致，会自动高亮该预设。
    func pasteEdits() {
        guard let text = UIPasteboard.general.string,
              let data = text.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(EditRecipe.self, from: data) else {
            errorMessage = "剪贴板中没有可用的编辑参数"
            return
        }
        let matchedPreset = EditPreset.allCases.first(where: { $0.recipe == decoded })
        applyRecipe(decoded, preset: matchedPreset)
        statusMessage = "已粘贴编辑参数"
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(recipe)
        recipe = previous
        activePreset = nil
        presetIntensity = 1.0
        sliderBaseline = nil
        watermarkBaseline = nil
        portraitBaseline = nil
        rerender()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe)
        recipe = next
        activePreset = nil
        presetIntensity = 1.0
        sliderBaseline = nil
        watermarkBaseline = nil
        portraitBaseline = nil
        rerender()
    }

    func toggleFavorite() async {
        let newValue = !isFavorite
        let box = PhotoAssetBox(asset: asset)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: box.asset).isFavorite = newValue
            }
            isFavorite = newValue
        } catch {
            errorMessage = "收藏操作失败：\(error.localizedDescription)"
        }
    }

    // MARK: - History

    private func recordHistory(from baseline: EditRecipe) {
        guard baseline != recipe else { return }
        undoStack.append(baseline)
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func applyRecipe(_ newRecipe: EditRecipe, preset: EditPreset?) {
        guard newRecipe != recipe else {
            activePreset = preset
            return
        }
        recordHistory(from: recipe)
        sliderBaseline = nil
        recipe = newRecipe
        activePreset = preset
        rerender()
    }

    // MARK: - Rendering

    private func rerender() {
        guard let source = sourceCIImage else { return }
        if recipe.isIdentity {
            previewImage = originalImage
            analysis = sourceAnalysis
            return
        }
        let output = recipe.apply(to: source, face: faceGeometry)
        if let cgImage = ciContext.createCGImage(output, from: output.extent) {
            let baseImage = UIImage(cgImage: cgImage)
            analysis = ImageStatistics.analyze(cgImage) ?? sourceAnalysis
            if recipe.watermark.isEnabled {
                previewImage = WatermarkComposer.render(
                    baseImage,
                    settings: recipe.watermark,
                    date: asset.creationDate ?? Date()
                )
            } else {
                previewImage = baseImage
            }
        }
    }

    // MARK: - Export

    /// 将调整后的照片另存为新照片，原图保持不变；实况照片会同步渲染动态视频并保存为新实况。
    func saveCopy() async {
        guard !isSaving else { return }
        if isLivePhoto {
            await saveLivePhotoCopy()
            return
        }
        isSaving = true
        defer { isSaving = false }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = "没有相册写入权限，无法保存"
            return
        }

        // 全尺寸载入原图用于导出
        let fullImage = await requestImage(
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            resizeMode: .none
        ) ?? originalImage

        guard let fullImage, let cgImage = fullImage.normalizedUp().cgImage else {
            errorMessage = "无法读取原图"
            return
        }

        let source = CIImage(cgImage: cgImage)
        var output = recipe.isIdentity ? source : recipe.apply(to: source, face: faceGeometry)
        // 将裁剪/旋转后的图像平移到原点，确保导出完整内容
        let extent = output.extent
        output = output.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let data: Data?
        if recipe.watermark.isEnabled {
            // 水印与画框需要按像素绘制文字：先渲染滤镜结果，再由合成器统一加框并编码 JPEG。
            if let baseCG = ciContext.createCGImage(output, from: output.extent, format: .RGBA8, colorSpace: colorSpace) {
                let composed = WatermarkComposer.render(
                    UIImage(cgImage: baseCG),
                    settings: recipe.watermark,
                    date: asset.creationDate ?? Date()
                )
                data = composed.jpegData(compressionQuality: 0.95)
            } else {
                data = nil
            }
        } else {
            data = ciContext.jpegRepresentation(of: output, colorSpace: colorSpace, options: [:])
        }

        guard let data else {
            errorMessage = "导出图片失败"
            return
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
            savedMessage = "已保存为新照片，原图未修改"
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 实况照片导出：复制原始实况后，把滤镜/人像逐帧写入副本的静帧与动态视频。
    private func saveLivePhotoCopy() async {
        isSaving = true
        defer {
            isSaving = false
            statusMessage = nil
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            errorMessage = "没有相册写入权限，无法保存实况照片"
            return
        }

        statusMessage = "正在生成实况照片…"
        do {
            try await LivePhotoExporter.exportCopy(of: PhotoAssetBox(asset: asset), recipe: recipe, face: faceGeometry)
            savedMessage = "已保存为新实况照片，原图未修改"
        } catch {
            errorMessage = "保存实况失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Image loading

    private func requestImage(
        targetSize: CGSize,
        contentMode: PHImageContentMode,
        resizeMode: PHImageRequestOptionsResizeMode
    ) async -> UIImage? {
        let payload: ImagePayload = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = resizeMode
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.isSynchronous = false
            self.imageManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: contentMode,
                options: options
            ) { image, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    continuation.resume(returning: ImagePayload(image: nil))
                    return
                }
                if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
                    return
                }
                continuation.resume(returning: ImagePayload(image: image))
            }
        }
        return payload.image
    }
}