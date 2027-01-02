@preconcurrency import Photos
import CoreImage
import Foundation
import Observation
import UIKit

/// 跨后台任务传递已渲染完成的位图（CGImage 创建后不可变）。
nonisolated struct SendableCGImage: @unchecked Sendable {
    let image: CGImage
}

/// 跨后台任务传递 Core Image 图像（CIImage 不可变）。
nonisolated struct SendableCIImage: @unchecked Sendable {
    let image: CIImage
}

/// 后台渲染完成的导出结果：带水印/叠字时返回基准位图，否则直接返回编码好的 JPEG。
nonisolated struct PhotoExportRender: Sendable {
    let baseImage: SendableCGImage?
    let jpegData: Data?
}

/// 编辑器底部工作台的一级模式。
nonisolated enum EditorMode: String, CaseIterable, Identifiable, Sendable {
    case adjust
    case filter
    case portrait
    case backdrop
    case crop
    case watermark
    case text
    case lut
    case curves
    case hsl
    case local

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adjust: return "调整"
        case .filter: return "滤镜"
        case .portrait: return "人像"
        case .backdrop: return "背景"
        case .crop: return "裁剪"
        case .watermark: return "水印"
        case .text: return "文字"
        case .lut: return "LUT"
        case .curves: return "曲线"
        case .hsl: return "分色"
        case .local: return "局部"
        }
    }

    var symbol: String {
        switch self {
        case .adjust: return "slider.horizontal.3"
        case .filter: return "camera.filters"
        case .portrait: return "face.smiling"
        case .backdrop: return "person.crop.rectangle"
        case .crop: return "crop.rotate"
        case .watermark: return "rectangle.inset.filled"
        case .text: return "text.alignleft"
        case .lut: return "cube.transparent"
        case .curves: return "chart.line.uptrend.xyaxis"
        case .hsl: return "paintpalette"
        case .local: return "circle.dashed"
        }
    }

    /// 无障碍标签，兼容既有 UI 测试与朗读习惯。
    var accessibilityLabel: String {
        switch self {
        case .adjust: return "调整"
        case .filter: return "滤镜"
        case .portrait: return "人像精修"
        case .backdrop: return "背景虚化"
        case .crop: return "裁剪与旋转"
        case .watermark: return "添加水印边框"
        case .text: return "文字与贴纸"
        case .lut: return "LUT 与 LOG"
        case .curves: return "色彩曲线"
        case .hsl: return "HSL 分色"
        case .local: return "局部调整"
        }
    }
}

/// LUT 面板里 LOG 还原的四个专业参数（同一时间只显示一个滑杆）。
nonisolated enum LOGTool: String, CaseIterable, Identifiable, Sendable {
    case exposure
    case temperature
    case tint
    case strength

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: return "曝光补偿"
        case .temperature: return "白平衡"
        case .tint: return "色调"
        case .strength: return "还原强度"
        }
    }

    var shortTitle: String {
        switch self {
        case .exposure: return "曝光"
        case .temperature: return "色温"
        case .tint: return "色调"
        case .strength: return "强度"
        }
    }

    var symbol: String {
        switch self {
        case .exposure: return "plusminus.circle"
        case .temperature: return "thermometer.medium"
        case .tint: return "eyedropper"
        case .strength: return "dial.high"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .exposure: return -3.0...3.0
        case .temperature: return 4000.0...10000.0
        case .tint: return -1.0...1.0
        case .strength: return 0.0...1.0
        }
    }

    var neutralValue: Double {
        switch self {
        case .exposure: return 0
        case .temperature: return 6500
        case .tint: return 0
        case .strength: return 1
        }
    }

    func value(in recipe: EditRecipe) -> Double {
        switch self {
        case .exposure: return recipe.logExposure
        case .temperature: return recipe.logTemperature
        case .tint: return recipe.logTint
        case .strength: return recipe.logStrength
        }
    }

    func set(_ value: Double, in recipe: inout EditRecipe) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        switch self {
        case .exposure: recipe.logExposure = clamped
        case .temperature: recipe.logTemperature = clamped
        case .tint: recipe.logTint = clamped
        case .strength: recipe.logStrength = clamped
        }
    }

    func displayValue(_ value: Double) -> String {
        switch self {
        case .exposure:
            return String(format: "%+.2f EV", value)
        case .temperature:
            return "\(Int(value.rounded()))K"
        case .tint:
            return String(format: "%+.0f", value * 100)
        case .strength:
            return "\(Int((value * 100).rounded()))%"
        }
    }
}

/// 人像面板的分组。
nonisolated enum PortraitSection: String, CaseIterable, Identifiable, Sendable {
    case oneTap
    case skin
    case feature
    case makeup
    case contour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneTap: return "一键"
        case .skin: return "肤质"
        case .feature: return "五官"
        case .makeup: return "美妆"
        case .contour: return "光影"
        }
    }
}

/// 人像面板里的单个参数，同一时间只展示一个滑杆，避免长列表堆叠。
nonisolated enum PortraitTool: String, CaseIterable, Identifiable, Sendable {
    case smooth
    case whiten
    case blemish
    case skinTone
    case faceSlim
    case eyeSize
    case noseSlim
    case jawline
    case lipTint
    case blush
    case contour

    var id: String { rawValue }

    var section: PortraitSection {
        switch self {
        case .smooth, .whiten, .blemish, .skinTone: return .skin
        case .faceSlim, .eyeSize, .noseSlim, .jawline: return .feature
        case .lipTint, .blush: return .makeup
        case .contour: return .contour
        }
    }

    var title: String {
        switch self {
        case .smooth: return "磨皮"
        case .whiten: return "美白"
        case .blemish: return "祛痘"
        case .skinTone: return "肤色"
        case .faceSlim: return "瘦脸"
        case .eyeSize: return "大眼"
        case .noseSlim: return "鼻翼"
        case .jawline: return "下颌线"
        case .lipTint: return "口红"
        case .blush: return "腮红"
        case .contour: return "立体"
        }
    }

    var symbol: String {
        switch self {
        case .smooth: return "drop.fill"
        case .whiten: return "sun.max.fill"
        case .blemish: return "bandage.fill"
        case .skinTone: return "paintpalette.fill"
        case .faceSlim: return "face.smiling.inverse"
        case .eyeSize: return "eye.fill"
        case .noseSlim: return "nose.fill"
        case .jawline: return "angle"
        case .lipTint: return "mouth.fill"
        case .blush: return "heart.circle.fill"
        case .contour: return "circle.lefthalf.filled"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .skinTone: return -1.0...1.0
        default: return 0.0...1.0
        }
    }

    var neutralValue: Double {
        switch self {
        case .skinTone: return 0
        default: return 0
        }
    }

    func value(in settings: PortraitSettings) -> Double {
        switch self {
        case .smooth: return settings.smooth
        case .whiten: return settings.whiten
        case .blemish: return settings.blemish
        case .skinTone: return settings.skinTone
        case .faceSlim: return settings.faceSlim
        case .eyeSize: return settings.eyeSize
        case .noseSlim: return settings.noseSlim
        case .jawline: return settings.jawline
        case .lipTint: return settings.lipTint
        case .blush: return settings.blush
        case .contour: return settings.contour
        }
    }

    func set(_ value: Double, in settings: inout PortraitSettings) {
        switch self {
        case .smooth: settings.smooth = value
        case .whiten: settings.whiten = value
        case .blemish: settings.blemish = value
        case .skinTone: settings.skinTone = value
        case .faceSlim: settings.faceSlim = value
        case .eyeSize: settings.eyeSize = value
        case .noseSlim: settings.noseSlim = value
        case .jawline: settings.jawline = value
        case .lipTint: settings.lipTint = value
        case .blush: settings.blush = value
        case .contour: settings.contour = value
        }
    }

    func displayValue(_ value: Double) -> String {
        if self == .skinTone {
            return String(format: "%+.0f", value * 100)
        }
        return "\(Int((value * 100).rounded()))"
    }
}

@Observable
final class PhotoEditorModel {
    let asset: PHAsset

    var recipe = EditRecipe()
    var activeMode: EditorMode = .adjust
    var selectedTool: EditTool = .exposure
    var activePreset: EditPreset? = .original
    var presetIntensity: Double = 1.0
    var selectedPortraitSection: PortraitSection = .oneTap
    var selectedPortraitTool: PortraitTool = .smooth
    var selectedOverlayID: UUID?
    var filterThumbnails: [EditPreset: UIImage] = [:]
    var lutThumbnails: [String: UIImage] = [:]
    var thumbnailsReady = false
    var importedLUTs: [ImportedLUT] = []
    var selectedLOGTool: LOGTool = .exposure
    var selectedCurveChannel: CurveChannel = .master
    var selectedHSLBand: HSLBand = .red
    var localSection: LocalSection = .mask
    var backdropMask: CIImage?
    var isDetectingBackdrop = false
    var backdropMessage: String?
    var pendingBackdropStyle: BackdropStyle?
    private var backdropDetectionAttempted = false
    @ObservationIgnored private var backdropTask: Task<Void, Never>?
    @ObservationIgnored private var backdropGeneration = 0
    var isRenderingPreview = false
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewGeneration = 0
    @ObservationIgnored private var previewDirty = false
    var exportedCubeURL: URL?
    var lutStatusMessage: String?

    var lutItems: [LUTItem] {
        LUTItem.builtInItems + importedLUTs.map(LUTItem.imported)
    }

    var selectedLogProfile: LogProfile? { recipe.logProfile }
    var selectedLUTID: String? { recipe.lutID }
    var selectedLOGValue: Double {
        selectedLOGTool.value(in: recipe)
    }
    var selectedLUTItem: LUTItem? {
        guard let id = recipe.lutID else { return nil }
        return lutItems.first(where: { $0.id == id })
    }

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
    var faceGeometries: [FaceGeometry] = []

    var faceGeometry: FaceGeometry? { faceGeometries.first }
    var faceCount: Int { faceGeometries.count }
    var selectedOverlay: TextOverlay? {
        guard let selectedOverlayID else { return nil }
        return recipe.overlays.first(where: { $0.id == selectedOverlayID })
    }
    var selectedPortraitValue: Double {
        selectedPortraitTool.value(in: recipe.portrait)
    }

    var histogram: [Double] { analysis?.histogram ?? [] }
    var redHistogram: [Double] { analysis?.redHistogram ?? [] }
    var greenHistogram: [Double] { analysis?.greenHistogram ?? [] }
    var blueHistogram: [Double] { analysis?.blueHistogram ?? [] }
    var canAutoEnhance: Bool { sourceAnalysis != nil }
    var supportsPortrait: Bool { !faceGeometries.isEmpty }
    var isLivePhoto: Bool {
        asset.mediaType == .image && asset.mediaSubtypes.contains(.photoLive)
    }

    /// 实况照片当前是否包含「保存实况」不会写入的效果（裁剪、背景、局部、颗粒、水印、文字叠层）。
    var hasLiveUnsupportedEdits: Bool {
        isLivePhoto && recipe.hasLiveFrameUnsupportedFeatures
    }
    var showsPresetIntensity: Bool {
        activePreset != nil && activePreset != .original
    }

    private let imageManager = PHCachingImageManager()
    private let ciContext = CIContext()
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    private var sourceCIImage: CIImage?
    private var sourceAnalysis: ImageAnalysis?
    private let maxPreviewDimension: CGFloat = 1600

    private var undoStack: [EditRecipe] = []
    private var redoStack: [EditRecipe] = []
    private var sliderBaseline: EditRecipe?
    private var watermarkBaseline: EditRecipe?
    private var portraitBaseline: EditRecipe?
    private var cropBaseline: EditRecipe?
    private var overlayBaseline: EditRecipe?
    private var lutBaseline: EditRecipe?
    private var curveBaseline: EditRecipe?
    private var hslBaseline: EditRecipe?
    private var localBaseline: EditRecipe?
    private var backdropBaseline: EditRecipe?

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
            faceGeometries = FaceDetector.detectAll(in: cgImage)
            refreshLUTLibrary()
        } else {
            errorMessage = "无法解析照片像素"
        }
    }

    /// 后台异步生成滤镜 / LUT 缩略图，避免 1600px 原图打开时主线程被十几秒的渲染阻塞。
    /// 原图与预览先上屏，缩略图完成后在主线程一次性刷新。
    private func scheduleThumbnailGeneration() {
        guard let originalImage else { return }
        let side: CGFloat = 132
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = max(side / max(originalImage.size.width, 1), side / max(originalImage.size.height, 1))
            let drawSize = CGSize(width: originalImage.size.width * scale, height: originalImage.size.height * scale)
            let origin = CGPoint(x: (side - drawSize.width) / 2, y: (side - drawSize.height) / 2)
            originalImage.draw(in: CGRect(origin: origin, size: drawSize))
        }
        guard let squareCG = square.cgImage else { return }
        let base = SendableCGImage(image: squareCG)
        let lutIDs = lutItems.map(\.id)
        thumbnailTask?.cancel()
        thumbnailsReady = false
        thumbnailTask = Task.detached(priority: .utility) { [weak self] in
            let context = CIContext()
            let squareCI = CIImage(cgImage: base.image)
            var filters: [EditPreset: SendableCGImage] = [.original: base]
            for preset in EditPreset.allCases where preset != .original {
                if Task.isCancelled { return }
                let output = preset.recipe.apply(to: squareCI, face: nil)
                if let cg = context.createCGImage(output, from: output.extent) {
                    filters[preset] = SendableCGImage(image: cg)
                }
            }
            var luts: [String: SendableCGImage] = [:]
            for id in lutIDs {
                if Task.isCancelled { return }
                var sample = EditRecipe()
                sample.lutID = id
                sample.lutIntensity = 1
                let output = sample.apply(to: squareCI, faces: [])
                if let cg = context.createCGImage(output, from: output.extent) {
                    luts[id] = SendableCGImage(image: cg)
                }
            }
            await MainActor.run {
                guard let self, self.originalImage != nil else { return }
                self.filterThumbnails = filters.mapValues { UIImage(cgImage: $0.image) }
                self.lutThumbnails = luts.mapValues { UIImage(cgImage: $0.image) }
                self.thumbnailsReady = true
            }
        }
    }

    // MARK: - LUT & LOG

    /// 载入本地导入的 LUT 列表，并在后台刷新滤镜 / LUT 缩略图。
    func refreshLUTLibrary() {
        importedLUTs = LUTStore.shared.importedLUTs()
        guard originalImage != nil else { return }
        scheduleThumbnailGeneration()
    }

    /// 打开 LUT 面板时记录基准，整段 LUT / LOG 编辑合并为一条撤销记录。
    func beginLUTEditing() {
        lutBaseline = recipe
        sliderBaseline = nil
        lutStatusMessage = nil
    }

    func endLUTEditing() {
        guard let baseline = lutBaseline else { return }
        lutBaseline = nil
        recordHistory(from: baseline)
    }

    func cancelLUTEditing() {
        guard let baseline = lutBaseline else { return }
        lutBaseline = nil
        recipe = baseline
        exportedCubeURL = nil
        rerender()
    }

    func selectLogProfile(_ profile: LogProfile?) {
        guard recipe.logProfile != profile else { return }
        if lutBaseline == nil { lutBaseline = recipe }
        var updated = recipe
        updated.logProfile = profile
        if profile != nil {
            updated.logStrength = 1
        } else {
            updated.logExposure = 0
            updated.logTemperature = 6500
            updated.logTint = 0
            updated.logStrength = 1
        }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func setLOGTool(_ value: Double) {
        setLOGValue(selectedLOGTool, value)
    }

    func setLOGValue(_ tool: LOGTool, _ value: Double) {
        guard recipe.logProfile != nil else { return }
        if lutBaseline == nil { lutBaseline = recipe }
        var updated = recipe
        tool.set(value, in: &updated)
        guard updated != recipe else { return }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func resetLOGTool() {
        guard recipe.logProfile != nil else { return }
        setLOGTool(selectedLOGTool.neutralValue)
    }

    func selectLUT(_ id: String?) {
        guard recipe.lutID != id else { return }
        if lutBaseline == nil { lutBaseline = recipe }
        var updated = recipe
        updated.lutID = id
        updated.lutIntensity = id == nil ? 1 : min(max(recipe.lutIntensity, 0.01), 1)
        if id != nil && recipe.lutIntensity <= 0.001 {
            updated.lutIntensity = 1
        }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func setLUTIntensity(_ value: Double) {
        guard recipe.lutID != nil else { return }
        let clamped = min(max(value, 0), 1)
        guard abs(recipe.lutIntensity - clamped) > 0.0001 else { return }
        if lutBaseline == nil { lutBaseline = recipe }
        var updated = recipe
        updated.lutIntensity = clamped
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func resetLUTAndLog() {
        guard recipe.hasProColorLook || recipe.logProfile != nil else { return }
        if lutBaseline == nil { lutBaseline = recipe }
        var updated = recipe
        updated.lutID = nil
        updated.lutIntensity = 1
        updated.logProfile = nil
        updated.logExposure = 0
        updated.logTemperature = 6500
        updated.logTint = 0
        updated.logStrength = 1
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func importLUT(from url: URL) {
        do {
            let item = try LUTStore.shared.importCube(from: url)
            refreshLUTLibrary()
            selectLUT(item.listID)
            lutStatusMessage = "已导入「\(item.name)」· \(item.dimension)³"
            statusMessage = "已导入 LUT「\(item.name)」"
        } catch {
            errorMessage = "导入 LUT 失败：\(error.localizedDescription)"
        }
    }

    func deleteImportedLUT(_ id: UUID) {
        let listID = id.uuidString
        let wasSelected = recipe.lutID == listID
        LUTStore.shared.deleteImported(id)
        importedLUTs = LUTStore.shared.importedLUTs()
        if wasSelected {
            var updated = recipe
            updated.lutID = nil
            updated.lutIntensity = 1
            recipe = updated
        }
        refreshLUTLibrary()
        if wasSelected {
            exportedCubeURL = nil
            rerender()
        }
        lutStatusMessage = "已移除导入的 LUT"
        statusMessage = "已移除导入的 LUT"
    }

    func exportLookCube() {
        do {
            let url = try LUTCubeExporter.exportCube(recipe: recipe)
            exportedCubeURL = url
            lutStatusMessage = "已生成 \(url.lastPathComponent)"
            statusMessage = "已导出 \(url.lastPathComponent)，点「分享」保存到文件"
        } catch {
            errorMessage = "导出 LUT 失败：\(error.localizedDescription)"
        }
    }

    func clearExportedCube() {
        exportedCubeURL = nil
    }

    // MARK: - Tone curve

    func selectCurveChannel(_ channel: CurveChannel) {
        guard selectedCurveChannel != channel else { return }
        selectedCurveChannel = channel
        Haptics.selection()
    }

    /// 开始一段曲线拖动：整段拖动只生成一条撤销记录，并且不打断当前滤镜预设的高亮。
    func beginCurveEditing() {
        if curveBaseline == nil {
            curveBaseline = recipe
        }
    }

    /// 更新当前通道的单个控制点并实时重绘预览。
    func setCurvePoint(index: Int, x: Double, y: Double) {
        if curveBaseline == nil {
            curveBaseline = recipe
        }
        var updated = recipe
        guard updated.curve.setPoint(channel: selectedCurveChannel, index: index, x: x, y: y) else { return }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func endCurveEditing() {
        guard let baseline = curveBaseline else { return }
        curveBaseline = nil
        recordHistory(from: baseline)
    }

    func resetCurveChannel() {
        let baseline = recipe
        var updated = recipe
        updated.curve.reset(selectedCurveChannel)
        guard updated != recipe else { return }
        curveBaseline = nil
        recordHistory(from: baseline)
        recipe = updated
        exportedCubeURL = nil
        rerender()
        statusMessage = "已重置\(selectedCurveChannel.title)曲线"
    }

    func applyCurvePreset(_ preset: ToneCurvePreset) {
        let baseline = recipe
        var updated = recipe
        updated.curve.applyPreset(preset)
        guard updated != recipe else { return }
        curveBaseline = nil
        recordHistory(from: baseline)
        recipe = updated
        exportedCubeURL = nil
        rerender()
        statusMessage = preset == .linear ? "曲线已还原为线性" : "已套用「\(preset.title)」曲线"
    }

    // MARK: - HSL color mix

    func selectHSLBand(_ band: HSLBand) {
        guard selectedHSLBand != band else { return }
        selectedHSLBand = band
        Haptics.selection()
    }

    func beginHSLEditing() {
        if hslBaseline == nil {
            hslBaseline = recipe
        }
    }

    func setHSLValue(_ value: Double, for channel: HSLChannel) {
        if hslBaseline == nil {
            hslBaseline = recipe
        }
        var updated = recipe
        updated.hsl.setValue(value, channel: channel, band: selectedHSLBand)
        guard updated != recipe else { return }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    func endHSLEditing() {
        guard let baseline = hslBaseline else { return }
        hslBaseline = nil
        localBaseline = nil
        recordHistory(from: baseline)
    }

    func resetHSLBand() {
        let baseline = recipe
        var updated = recipe
        updated.hsl.reset(selectedHSLBand)
        guard updated != recipe else { return }
        hslBaseline = nil
        localBaseline = nil
        recordHistory(from: baseline)
        recipe = updated
        exportedCubeURL = nil
        rerender()
        statusMessage = "已重置\(selectedHSLBand.accessibilityTitle)分色"
    }

    func resetHSLAll() {
        let baseline = recipe
        var updated = recipe
        updated.hsl.resetAll()
        guard updated != recipe else { return }
        hslBaseline = nil
        localBaseline = nil
        recordHistory(from: baseline)
        recipe = updated
        exportedCubeURL = nil
        rerender()
        statusMessage = "已重置全部分色"
    }

    // MARK: - Local adjustments (V18)

    func selectLocalSection(_ section: LocalSection) {
        localSection = section
    }

    func beginLocalEditing() {
        if localBaseline == nil {
            localBaseline = recipe
        }
    }

    func endLocalEditing() {
        guard let baseline = localBaseline else { return }
        localBaseline = nil
        recordHistory(from: baseline)
    }

    func setLocalKind(_ kind: LocalMaskKind) {
        guard recipe.local.kind != kind else { return }
        var updated = recipe
        updated.local.kind = kind
        applyRecipe(updated, preset: nil)
    }

    func toggleLocalInvert() {
        var updated = recipe
        updated.local.invertMask.toggle()
        applyRecipe(updated, preset: nil)
    }

    func setLocalCenter(x: Double, y: Double) {
        setLocal { item in
            item.centerX = min(max(x, 0), 1)
            item.centerY = min(max(y, 0), 1)
        }
    }

    func setLocalRadius(_ value: Double) { setLocal { $0.radius = value } }
    func setLocalFeather(_ value: Double) { setLocal { $0.feather = value } }
    func setLocalAngle(_ value: Double) { setLocal { $0.angle = value } }
    func setLocalTransition(_ value: Double) { setLocal { $0.transition = value } }
    func setLocalExposure(_ value: Double) { setLocal { $0.exposure = value } }
    func setLocalContrast(_ value: Double) { setLocal { $0.contrast = value } }
    func setLocalSaturation(_ value: Double) { setLocal { $0.saturation = value } }
    func setLocalVibrance(_ value: Double) { setLocal { $0.vibrance = value } }
    func setLocalTemperature(_ value: Double) { setLocal { $0.temperature = value } }
    func setLocalTint(_ value: Double) { setLocal { $0.tint = value } }
    func setLocalHue(_ value: Double) { setLocal { $0.hue = value } }

    func applyLocalPreset(_ preset: LocalPreset) {
        var updated = recipe
        updated.local = preset.adjustment()
        guard updated != recipe else {
            statusMessage = "已应用“\(preset.title)”"
            return
        }
        applyRecipe(updated, preset: nil)
        statusMessage = "已应用“\(preset.title)”局部预设"
    }

    func resetLocal() {
        guard recipe.hasLocalAdjustment || recipe.local != LocalAdjustment() else { return }
        var updated = recipe
        updated.local = LocalAdjustment()
        applyRecipe(updated, preset: nil)
        statusMessage = "已重置局部调整"
    }

    private func setLocal(_ mutate: (inout LocalAdjustment) -> Void) {
        if localBaseline == nil {
            localBaseline = recipe
        }
        var updated = recipe
        mutate(&updated.local)
        guard updated != recipe else { return }
        recipe = updated
        exportedCubeURL = nil
        rerender()
    }

    // MARK: - Backdrop (V19)

    /// 用本地 Vision 在后台识别主体并缓存蒙版（每张照片只识别一次），识别期间不阻塞界面。
    func prepareBackdropMaskIfNeeded() {
        guard backdropMask == nil, !backdropDetectionAttempted, !isDetectingBackdrop, let source = sourceCIImage else { return }
        isDetectingBackdrop = true
        backdropDetectionAttempted = true
        backdropMessage = nil
        backdropGeneration &+= 1
        let generation = backdropGeneration
        let box = SendableCIImage(image: source)
        backdropTask = Task.detached(priority: .userInitiated) { [weak self] in
            let maskBox = BackdropRenderer.subjectMask(for: box.image).map(SendableCIImage.init)
            await MainActor.run {
                guard let self, self.backdropGeneration == generation else { return }
                self.backdropTask = nil
                self.backdropMask = maskBox?.image
                self.isDetectingBackdrop = false
                guard maskBox != nil else {
                    self.pendingBackdropStyle = nil
                    self.backdropMessage = "未检测到主体，请换一张主体清晰的照片"
                    return
                }
                self.backdropMessage = nil
                let pending = self.pendingBackdropStyle
                self.pendingBackdropStyle = nil
                if let pending, pending != .none {
                    if self.recipe.hasBackdrop && self.recipe.backdrop.style == pending {
                        self.rerender()
                    } else {
                        var updated = self.recipe
                        updated.backdrop.style = pending
                        self.applyRecipe(updated, preset: nil)
                        self.statusMessage = "已应用「\(pending.title)」背景"
                    }
                } else if self.recipe.hasBackdrop {
                    self.rerender()
                }
            }
        }
    }

    /// 重新识别主体（首次失败后重试）。
    func retryBackdropDetection() {
        backdropTask?.cancel()
        backdropTask = nil
        backdropGeneration &+= 1
        backdropMask = nil
        backdropMessage = nil
        backdropDetectionAttempted = false
        isDetectingBackdrop = false
        pendingBackdropStyle = nil
        prepareBackdropMaskIfNeeded()
    }

    /// 面板状态文案：未启用 / 识别中 / 已启用 / 未识别。
    var backdropStatusText: String {
        if isDetectingBackdrop { return "识别中" }
        if recipe.hasBackdrop { return "已启用" }
        if backdropMessage != nil { return "未识别" }
        return "未启用"
    }

    func beginBackdropEditing() {
        if backdropBaseline == nil {
            backdropBaseline = recipe
        }
    }

    func endBackdropEditing() {
        guard let baseline = backdropBaseline else { return }
        backdropBaseline = nil
        recordHistory(from: baseline)
    }

    func setBackdropStyle(_ style: BackdropStyle) {
        if style == .none {
            pendingBackdropStyle = nil
            guard recipe.hasBackdrop else { return }
            var updated = recipe
            updated.backdrop = BackdropSettings()
            applyRecipe(updated, preset: nil)
            statusMessage = "已关闭背景效果"
            return
        }
        if backdropMask == nil {
            pendingBackdropStyle = style
            prepareBackdropMaskIfNeeded()
            if isDetectingBackdrop {
                statusMessage = "正在识别主体…"
                return
            }
            pendingBackdropStyle = nil
            statusMessage = "未检测到主体，无法应用背景效果"
            return
        }
        var updated = recipe
        updated.backdrop.style = style
        guard updated != recipe else { return }
        applyRecipe(updated, preset: nil)
        statusMessage = "已应用「\(style.title)」背景"
    }

    func setBackdropBlur(_ value: Double) {
        setBackdrop { $0.blur = value }
    }

    func setBackdropFeather(_ value: Double) {
        setBackdrop { $0.feather = value }
    }

    func resetBackdrop() {
        guard recipe.hasBackdrop || backdropMessage != nil else { return }
        backdropMessage = nil
        guard recipe.hasBackdrop else { return }
        var updated = recipe
        updated.backdrop = BackdropSettings()
        applyRecipe(updated, preset: nil)
        statusMessage = "已移除背景效果"
    }

    private func setBackdrop(_ mutate: (inout BackdropSettings) -> Void) {
        if backdropBaseline == nil {
            backdropBaseline = recipe
        }
        var updated = recipe
        mutate(&updated.backdrop)
        guard updated != recipe else { return }
        recipe = updated
        exportedCubeURL = nil
        rerender()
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

    /// 一键美颜（自然档）：轻度磨皮、美白、祛痘、肤色、五官微调与立体光影。
    func applyOneTapBeauty() {
        applyPortraitPreset(.natural)
    }

    /// 套用三档一键美颜之一（自然 / 精致 / 清透）。
    func applyPortraitPreset(_ preset: PortraitPresetKind) {
        guard supportsPortrait else {
            statusMessage = "未检测到人脸，无法应用一键美颜"
            return
        }
        var updated = recipe
        updated.portrait = preset.settings.clamped()
        recipe = updated
        rerender()
        statusMessage = "已应用「\(preset.title)」美颜，可继续微调"
    }

    func updatePortraitTool(_ value: Double) {
        var settings = recipe.portrait
        selectedPortraitTool.set(value, in: &settings)
        updatePortrait(settings)
    }

    func resetSelectedPortraitTool() {
        var settings = recipe.portrait
        selectedPortraitTool.set(selectedPortraitTool.neutralValue, in: &settings)
        updatePortrait(settings)
    }

    func resetPortrait() {
        updatePortrait(PortraitSettings())
    }

    // MARK: - Text & sticker overlays

    func beginOverlayEditing() {
        if overlayBaseline == nil {
            overlayBaseline = recipe
        }
    }

    func endOverlayEditing() {
        guard let baseline = overlayBaseline else { return }
        overlayBaseline = nil
        recordHistory(from: baseline)
    }

    @discardableResult
    func addOverlay(text: String, isSticker: Bool = false, color: OverlayColor? = nil) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // 新图层稍微错开，避免连续添加时完全重叠。
        let offset = Double(recipe.overlays.count % 5) * 0.045
        var overlay = TextOverlay(
            text: String(trimmed.prefix(60)),
            fontStyle: isSticker ? .sans : .sans,
            color: color ?? (isSticker ? .yellow : .white),
            fontSize: isSticker ? 0.14 : 0.09,
            position: OverlayPosition(x: 0.5, y: 0.42 + offset),
            isSticker: isSticker
        )
        overlay.id = UUID()
        endOverlayEditing()
        var updated = recipe
        updated.overlays.append(overlay.clamped())
        applyRecipe(updated, preset: activePreset)
        selectedOverlayID = overlay.id
        return overlay.id
    }

    func selectOverlay(_ id: UUID?) {
        selectedOverlayID = id
    }

    /// 连续改写叠加层（不重新渲染 Core Image 预览，画面由 SwiftUI 叠加层实时绘制）。
    func mutateOverlay(id: UUID, commit: Bool = false, _ mutate: (inout TextOverlay) -> Void) {
        guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
        if commit { beginOverlayEditing() }
        var overlay = recipe.overlays[index]
        mutate(&overlay)
        recipe.overlays[index] = overlay.clamped()
        if commit { endOverlayEditing() }
    }

    func deleteSelectedOverlay() {
        guard let selectedOverlayID else { return }
        endOverlayEditing()
        var updated = recipe
        updated.overlays.removeAll { $0.id == selectedOverlayID }
        applyRecipe(updated, preset: activePreset)
        self.selectedOverlayID = recipe.overlays.last?.id
    }

    func duplicateSelectedOverlay() {
        guard let selected = selectedOverlay, let index = recipe.overlays.firstIndex(where: { $0.id == selected.id }) else { return }
        var copy = selected
        copy.id = UUID()
        copy.position = OverlayPosition(x: selected.position.x + 0.06, y: selected.position.y + 0.05)
        endOverlayEditing()
        var updated = recipe
        updated.overlays.insert(copy.clamped(), at: min(index + 1, updated.overlays.count))
        applyRecipe(updated, preset: activePreset)
        selectedOverlayID = copy.id
    }

    func clearOverlays() {
        guard !recipe.overlays.isEmpty else { return }
        endOverlayEditing()
        var updated = recipe
        updated.overlays = []
        applyRecipe(updated, preset: activePreset)
        selectedOverlayID = nil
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

    func beginCropEditing() {
        if cropBaseline == nil {
            cropBaseline = recipe
        }
    }

    func endCropEditing() {
        guard let baseline = cropBaseline else { return }
        cropBaseline = nil
        recordHistory(from: baseline)
    }

    func setStraighten(_ value: Double) {
        let clamped = min(max(value, -15), 15)
        guard abs(recipe.straighten - clamped) > 0.001 else { return }
        if cropBaseline == nil {
            cropBaseline = recipe
        }
        var updated = recipe
        updated.straighten = clamped
        recipe = updated
        rerender()
    }

    func setCropAspect(_ aspect: CropAspect) {
        guard recipe.cropAspect != aspect else { return }
        var updated = recipe
        updated.cropAspect = aspect
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    func rotateClockwise() {
        var updated = recipe
        updated.rotateQuarterTurns = (recipe.rotateQuarterTurns + 1) % 4
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    func toggleFlipHorizontal() {
        var updated = recipe
        updated.flipHorizontal.toggle()
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    func resetCropAndRotation() {
        guard recipe.hasCropOrRotation else { return }
        var updated = recipe
        updated.cropAspect = .original
        updated.rotateQuarterTurns = 0
        updated.flipHorizontal = false
        updated.straighten = 0
        updated.perspective = PerspectiveSettings()
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    /// 仅把拉直角度归零，保留裁剪比例与旋转方向。
    func resetStraighten() {
        guard abs(recipe.straighten) > 0.001 else { return }
        var updated = recipe
        updated.straighten = 0
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    func setPerspectiveVertical(_ value: Double) {
        let clamped = min(max(value, -1), 1)
        guard abs(recipe.perspective.vertical - clamped) > 0.001 else { return }
        if cropBaseline == nil {
            cropBaseline = recipe
        }
        var updated = recipe
        updated.perspective.vertical = clamped
        recipe = updated
        rerender()
    }

    func setPerspectiveHorizontal(_ value: Double) {
        let clamped = min(max(value, -1), 1)
        guard abs(recipe.perspective.horizontal - clamped) > 0.001 else { return }
        if cropBaseline == nil {
            cropBaseline = recipe
        }
        var updated = recipe
        updated.perspective.horizontal = clamped
        recipe = updated
        rerender()
    }

    func resetPerspective() {
        guard recipe.perspective.isEnabled else { return }
        var updated = recipe
        updated.perspective = PerspectiveSettings()
        applyRecipe(updated, preset: activePreset)
        cropBaseline = nil
    }

    func resetSelectedTool() {
        var updated = recipe
        updated.set(recipe.neutralValue(for: selectedTool), for: selectedTool)
        applyRecipe(updated, preset: nil)
    }

    func resetAll() {
        presetIntensity = 1.0
        selectedOverlayID = nil
        applyRecipe(EditRecipe(), preset: .original)
    }

    /// 清空内联提示（错误/保存成功）。
    func dismissNotice() {
        errorMessage = nil
        savedMessage = nil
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
        if decoded.hasBackdrop && backdropMask == nil {
            prepareBackdropMaskIfNeeded()
        }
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
        cropBaseline = nil
        overlayBaseline = nil
        lutBaseline = nil
        curveBaseline = nil
        hslBaseline = nil
        localBaseline = nil
        backdropBaseline = nil
        exportedCubeURL = nil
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
        cropBaseline = nil
        overlayBaseline = nil
        lutBaseline = nil
        curveBaseline = nil
        hslBaseline = nil
        localBaseline = nil
        backdropBaseline = nil
        exportedCubeURL = nil
        rerender()
    }

    func toggleFavorite() async {
        let newValue = !isFavorite
        let box = PhotoAssetBox(asset: asset)
        do {
            try await PhotoLibraryWriter.setFavorite(newValue, assetBox: box)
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
        cropBaseline = nil
        overlayBaseline = nil
        lutBaseline = nil
        curveBaseline = nil
        hslBaseline = nil
        localBaseline = nil
        backdropBaseline = nil
        exportedCubeURL = nil
        recipe = newRecipe
        activePreset = preset
        rerender()
    }

    // MARK: - Rendering

    /// 后台渲染预览并合并高频改动：同一时间只跑一个渲染任务，滑杆连续拖动期间只保留最后一帧。
    private func rerender() {
        guard let source = sourceCIImage else {
            cancelPreviewRender()
            return
        }
        if recipe.isIdentity {
            cancelPreviewRender()
            previewImage = originalImage
            analysis = sourceAnalysis
            return
        }
        if previewTask != nil {
            previewDirty = true
            return
        }
        startPreviewRender(source: source)
    }

    private func cancelPreviewRender() {
        previewTask?.cancel()
        previewTask = nil
        previewDirty = false
        previewGeneration &+= 1
        isRenderingPreview = false
    }

    private func startPreviewRender(source: CIImage) {
        previewGeneration &+= 1
        let generation = previewGeneration
        previewDirty = false
        let recipeSnapshot = recipe
        let faces = faceGeometries
        let maskBox = (recipeSnapshot.hasBackdrop ? backdropMask : nil).map(SendableCIImage.init)
        let sourceBox = SendableCIImage(image: source)
        let needsWatermark = recipeSnapshot.watermark.isEnabled
        let watermark = recipeSnapshot.watermark
        let creationDate = asset.creationDate ?? Date()
        isRenderingPreview = true
        previewTask = Task.detached(priority: .userInitiated) { [weak self] in
            let context = CIContext()
            let output = recipeSnapshot.apply(to: sourceBox.image, faces: faces, backdropMask: maskBox?.image)
            let cgBox = context.createCGImage(output, from: output.extent).map(SendableCGImage.init)
            let stats = cgBox.flatMap { ImageStatistics.analyze($0.image) }
            await MainActor.run {
                guard let self, self.previewGeneration == generation else { return }
                self.previewTask = nil
                self.isRenderingPreview = false
                if self.previewDirty {
                    self.previewDirty = false
                    self.rerender()
                    return
                }
                guard let cgImage = cgBox?.image else { return }
                let baseImage = UIImage(cgImage: cgImage)
                self.analysis = stats ?? self.sourceAnalysis
                if needsWatermark {
                    self.previewImage = WatermarkComposer.render(
                        baseImage,
                        settings: watermark,
                        date: creationDate
                    )
                } else {
                    self.previewImage = baseImage
                }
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
        await saveStillCopy()
    }

    /// 绕过实况动态视频，按完整配方（裁剪、背景、水印、文字、局部等）另存为一张静态照片。
    func saveStillCopy() async {
        guard !isSaving else { return }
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

        let recipeSnapshot = recipe
        let faces = faceGeometries
        let fallbackMask = backdropMask.map(SendableCIImage.init)
        let baseBox = SendableCGImage(image: cgImage)
        let needsCompose = recipe.watermark.isEnabled || recipe.hasOverlays
        let creationDate = asset.creationDate ?? Date()

        // 全尺寸滤镜 / 背景虚化 / JPEG 编码放到后台执行，避免保存时卡住界面。
        let rendered = await Task.detached(priority: .userInitiated) { () -> PhotoExportRender in
            let context = CIContext()
            let source = CIImage(cgImage: baseBox.image)
            var exportMask: CIImage?
            if recipeSnapshot.hasBackdrop {
                // 导出按全尺寸重新识别，边缘更干净；失败时退回预览蒙版缩放。
                exportMask = BackdropRenderer.subjectMask(for: source) ?? fallbackMask?.image
            }
            var output = recipeSnapshot.isIdentity ? source : recipeSnapshot.apply(to: source, faces: faces, backdropMask: exportMask)
            // 将裁剪/旋转后的图像平移到原点，确保导出完整内容
            let extent = output.extent
            output = output.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if needsCompose {
                let base = context.createCGImage(output, from: output.extent, format: .RGBA8, colorSpace: colorSpace)
                    .map(SendableCGImage.init)
                return PhotoExportRender(baseImage: base, jpegData: nil)
            } else {
                let jpeg = context.jpegRepresentation(of: output, colorSpace: colorSpace, options: [:])
                return PhotoExportRender(baseImage: nil, jpegData: jpeg)
            }
        }.value

        let data: Data?
        if needsCompose {
            // 水印/画框/文字与贴纸需要按像素绘制文字：先渲染滤镜结果，再由合成器统一加框、叠加文字并编码 JPEG。
            if let baseCG = rendered.baseImage?.image {
                var composed = UIImage(cgImage: baseCG)
                if recipe.watermark.isEnabled {
                    composed = WatermarkComposer.render(
                        composed,
                        settings: recipe.watermark,
                        date: creationDate
                    )
                }
                if recipe.hasOverlays {
                    composed = OverlayComposer.render(composed, overlays: recipe.overlays)
                }
                data = composed.jpegData(compressionQuality: 0.95)
            } else {
                data = nil
            }
        } else {
            data = rendered.jpegData
        }

        guard let data else {
            errorMessage = "导出图片失败"
            return
        }

        do {
            try await PhotoLibraryWriter.addImageData(data)
            savedMessage = isLivePhoto ? "已将实况另存为静态照片，原图未修改" : "已保存为新照片，原图未修改"
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 实况照片导出：复制原始实况后，把滤镜/人像逐帧写入副本的静帧与动态视频。
    private func saveLivePhotoCopy() async {
        endOverlayEditing()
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