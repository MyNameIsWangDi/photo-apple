@preconcurrency import AVFoundation
@preconcurrency import Photos
import CoreImage
import Observation
import UIKit

/// 视频调色工作台的四个内联分区。
nonisolated enum VideoEditorTab: String, CaseIterable, Identifiable, Sendable {
    case log
    case lut
    case grade
    case trim

    var id: String { rawValue }

    var title: String {
        switch self {
        case .log: return "LOG"
        case .lut: return "LUT"
        case .grade: return "调色"
        case .trim: return "裁剪"
        }
    }

    var symbol: String {
        switch self {
        case .log: return "waveform.path.ecg.rectangle"
        case .lut: return "cube.transparent"
        case .grade: return "slider.horizontal.3"
        case .trim: return "scissors"
        }
    }
}

@Observable
final class VideoEditorModel {
    let asset: PHAsset

    var recipe = VideoEditRecipe()
    var activeTab: VideoEditorTab = .log
    var selectedGradeTool: VideoGradeTool = .exposure
    var selectedLOGTool: LOGTool = .exposure

    var duration: Double = 0
    var currentTime: Double = 0
    var isPlaying = false
    var isLoading = true
    var isExporting = false
    var exportProgress: Double?
    var showsOriginal = false
    var errorMessage: String?
    var savedMessage: String?
    var statusMessage: String?

    var importedLUTs: [ImportedLUT] = []
    var lutThumbnails: [String: UIImage] = [:]
    var sourceImage: UIImage?
    /// 已导出的 .cube 文件地址；任何配方改动都会清空，避免分享过期文件。
    var exportedCubeURL: URL?

    var player: AVPlayer?
    var playerItem: AVPlayerItem?
    let recipeBox = VideoRecipeBox()

    private var avAsset: AVAsset?
    private let ciContext = CIContext()
    private var isLoaded = false
    private var undoStack: [VideoEditRecipe] = []
    private var redoStack: [VideoEditRecipe] = []
    private var interactiveBaseline: VideoEditRecipe?
    private var refreshTask: Task<Void, Never>?

    init(asset: PHAsset) {
        self.asset = asset
        self.duration = max(asset.duration, 0)
    }

    // MARK: - Derived state

    var lutItems: [LUTItem] {
        LUTItem.builtInItems + importedLUTs.map(LUTItem.imported)
    }

    var selectedLogProfile: LogProfile? { recipe.logProfile }
    var selectedLUTItem: LUTItem? {
        guard let id = recipe.lutID else { return nil }
        return lutItems.first(where: { $0.id == id })
    }
    var selectedLOGValue: Double { selectedLOGTool.value(in: recipe) }
    var selectedGradeValue: Double { selectedGradeTool.value(in: recipe) }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var trimEnd: Double { recipe.trimEnd ?? duration }
    /// 成片时长（秒）：源时间轴跨度按倍率折算。
    var trimmedDuration: Double { max(trimEnd - recipe.trimStart, 0) / max(recipe.speed, 0.01) }
    var isTrimmed: Bool {
        recipe.trimStart > 0.05 || abs(trimEnd - duration) > 0.05 || recipe.isMuted
    }
    var hasTrimEdits: Bool { isTrimmed || recipe.hasSpeedChange }
    var speedLabel: String { recipe.speedLabel }
    var previewTime: Double {
        guard let player else { return recipe.trimStart }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : recipe.trimStart
    }

    // MARK: - Loading

    func load() async {
        guard !isLoaded else { return }
        isLoading = true
        defer { isLoading = false }

        let box: AVAssetBox = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { @Sendable asset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: asset))
            }
        }
        guard let loadedAsset = box.asset else {
            errorMessage = "无法读取视频资源"
            return
        }
        avAsset = loadedAsset

        if let cmDuration = try? await loadedAsset.load(.duration) {
            let seconds = CMTimeGetSeconds(cmDuration)
            if seconds.isFinite, seconds > 0 {
                duration = seconds
            }
        }
        recipe.trimEnd = duration
        recipeBox.update(recipe)

        let item = AVPlayerItem(asset: loadedAsset)
        item.videoComposition = VideoExportPipeline.makeVideoComposition(for: loadedAsset, recipeBox: recipeBox)
        item.audioTimePitchAlgorithm = .timeDomain
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.pause()
        newPlayer.isMuted = recipe.isMuted
        player = newPlayer
        playerItem = item

        refreshLUTLibrary()

        let frameTime = min(max(0.3, 0.1), max(duration - 0.1, 0.1))
        sourceImage = await VideoExportPipeline.frameImage(from: loadedAsset, at: frameTime, maxDimension: 720)
        rebuildLUTThumbnails()

        seek(to: recipe.trimStart)
        isLoaded = true
    }

    // MARK: - Playback

    func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            currentTime = previewTime
        } else {
            if previewTime >= trimEnd - 0.1 {
                seek(to: recipe.trimStart)
            }
            player.isMuted = recipe.isMuted
            player.playImmediately(atRate: Float(recipe.speed))
            isPlaying = true
        }
    }

    /// 由界面定时器驱动：同步时间显示，并在到达裁剪终点时自动回到起点。
    func tick() {
        guard let player, isPlaying else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        currentTime = seconds
        if seconds >= trimEnd - 0.03 {
            player.pause()
            isPlaying = false
            seek(to: recipe.trimStart)
        }
    }

    func pausePlayback() {
        player?.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) {
        guard let player else {
            currentTime = max(0, seconds)
            return
        }
        let upper = max(trimEnd - 0.03, recipe.trimStart)
        let target = max(recipe.trimStart, min(seconds, upper))
        currentTime = target
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    // MARK: - Recipe mutation

    func beginInteractiveEdit() {
        if interactiveBaseline == nil {
            interactiveBaseline = recipe
        }
    }

    func endInteractiveEdit() {
        guard let baseline = interactiveBaseline else { return }
        interactiveBaseline = nil
        guard baseline != recipe else { return }
        undoStack.append(baseline)
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    func commitChange(_ newRecipe: VideoEditRecipe) {
        let clamped = newRecipe.clamped(duration: duration)
        guard clamped != recipe else { return }
        undoStack.append(recipe)
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        applyRecipe(clamped)
    }

    private func updateWithoutHistory(_ newRecipe: VideoEditRecipe) {
        let clamped = newRecipe.clamped(duration: duration)
        guard clamped != recipe else { return }
        // 连续拖动滑杆或时间轴时如果仍处于“原片对比”，预览会看起来毫无变化；
        // 任何新的编辑动作都自动退出对比并回到编辑结果。
        showsOriginal = false
        invalidateExportedCube()
        recipe = clamped
        refreshFilterBox()
    }

    private func applyRecipe(_ newRecipe: VideoEditRecipe) {
        let clamped = newRecipe.clamped(duration: duration)
        guard clamped != recipe else { return }
        let speedChanged = abs(clamped.speed - recipe.speed) > 0.001
        recipe = clamped
        invalidateExportedCube()
        showsOriginal = false
        refreshFilterBox()
        if speedChanged, isPlaying, let player {
            player.rate = Float(recipe.speed)
        }
        if currentTime < recipe.trimStart || currentTime > trimEnd + 0.05 {
            seek(to: recipe.trimStart)
        }
    }

    /// 把最新配方写入逐帧回调盒，并在暂停状态轻推播放头以强制重绘当前帧。
    private func refreshFilterBox() {
        if showsOriginal {
            var neutral = VideoEditRecipe()
            neutral.trimStart = recipe.trimStart
            neutral.trimEnd = recipe.trimEnd
            neutral.isMuted = recipe.isMuted
            neutral.speed = recipe.speed
            recipeBox.update(neutral)
        } else {
            recipeBox.update(recipe)
        }
        player?.isMuted = recipe.isMuted

        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled, let self else { return }
            guard !self.isPlaying, let player = self.player else { return }
            let current = player.currentTime().seconds
            let upper = max(self.trimEnd - 0.06, self.recipe.trimStart)
            let clamped = max(self.recipe.trimStart, min(current, upper))
            let nudged = CMTime(seconds: clamped + 0.004, preferredTimescale: 600)
            _ = await player.seek(to: nudged, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func toggleCompare() {
        showsOriginal.toggle()
        refreshFilterBox()
    }

    // MARK: - LOG

    func selectLogProfile(_ profile: LogProfile?) {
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
        commitChange(updated)
    }

    func setLOGTool(_ value: Double) {
        setLOGValue(selectedLOGTool, value)
    }

    func setLOGValue(_ tool: LOGTool, _ value: Double) {
        guard recipe.logProfile != nil else { return }
        var updated = recipe
        tool.set(value, in: &updated)
        updateWithoutHistory(updated)
    }

    func resetLOGTool() {
        setLOGValue(selectedLOGTool, selectedLOGTool.neutralValue)
    }

    func resetLUTAndLog() {
        var updated = recipe
        updated.lutID = nil
        updated.lutIntensity = 1
        updated.logProfile = nil
        updated.logExposure = 0
        updated.logTemperature = 6500
        updated.logTint = 0
        updated.logStrength = 1
        commitChange(updated)
    }

    // MARK: - Creative LUT

    func selectLUT(_ id: String?) {
        var updated = recipe
        updated.lutID = id
        if id == nil {
            updated.lutIntensity = 1
        } else if recipe.lutIntensity <= 0.001 {
            updated.lutIntensity = 1
        }
        commitChange(updated)
    }

    func setLUTIntensity(_ value: Double) {
        guard recipe.lutID != nil else { return }
        var updated = recipe
        updated.lutIntensity = min(max(value, 0), 1)
        updateWithoutHistory(updated)
    }

    func refreshLUTLibrary() {
        importedLUTs = LUTStore.shared.importedLUTs()
        rebuildLUTThumbnails()
    }

    func rebuildLUTThumbnails() {
        guard let sourceImage else { return }
        let side: CGFloat = 132
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = max(side / max(sourceImage.size.width, 1), side / max(sourceImage.size.height, 1))
            let drawSize = CGSize(width: sourceImage.size.width * scale, height: sourceImage.size.height * scale)
            let origin = CGPoint(x: (side - drawSize.width) / 2, y: (side - drawSize.height) / 2)
            sourceImage.draw(in: CGRect(origin: origin, size: drawSize))
        }
        guard let cg = square.cgImage else { return }
        let squareCI = CIImage(cgImage: cg)
        var results: [String: UIImage] = [:]
        for item in lutItems {
            var sample = EditRecipe()
            sample.lutID = item.id
            sample.lutIntensity = 1
            let output = sample.apply(to: squareCI, faces: [])
            if let outCG = ciContext.createCGImage(output, from: output.extent) {
                results[item.id] = UIImage(cgImage: outCG)
            }
        }
        lutThumbnails = results
    }

    func importLUT(from url: URL) {
        do {
            let item = try LUTStore.shared.importCube(from: url)
            importedLUTs = LUTStore.shared.importedLUTs()
            rebuildLUTThumbnails()
            selectLUT(item.listID)
            statusMessage = "已导入 LUT「\(item.name)」"
        } catch {
            errorMessage = "导入 LUT 失败：\(error.localizedDescription)"
        }
    }

    /// 导出当前 LOG 还原 + LUT + 主调色的 3D LUT（.cube），裁剪 / 变速 / 静音不参与导出。
    func exportLookCube() {
        guard recipe.hasColorEdits else {
            statusMessage = "当前没有 LOG 还原或调色可导出"
            return
        }
        do {
            let url = try LUTCubeExporter.exportCube(recipe: recipe.colorRecipe())
            exportedCubeURL = url
            statusMessage = "已导出 \(url.lastPathComponent)，点「分享」保存到文件"
        } catch {
            errorMessage = "导出 LUT 失败：\(error.localizedDescription)"
        }
    }

    func clearExportedCube() {
        invalidateExportedCube()
    }

    /// 配方改动或手动清除后，同时移除已导出的 .cube 与提示，避免分享到过期文件。
    private func invalidateExportedCube() {
        exportedCubeURL = nil
        if let message = statusMessage, message.hasPrefix("已导出") {
            statusMessage = nil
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
            commitChange(updated)
        }
        rebuildLUTThumbnails()
        statusMessage = "已移除导入的 LUT"
    }

    // MARK: - Primary grade

    func setGradeValue(_ tool: VideoGradeTool, _ value: Double) {
        var updated = recipe
        tool.set(value, in: &updated)
        updateWithoutHistory(updated)
    }

    func resetGradeTool() {
        setGradeValue(selectedGradeTool, selectedGradeTool.neutralValue)
    }

    // MARK: - Trim & mute

    func setTrimStart(_ value: Double) {
        var updated = recipe
        let maxStart = max(trimEnd - 0.3, 0)
        updated.trimStart = min(max(value, 0), maxStart)
        guard updated != recipe else { return }
        updateWithoutHistory(updated)
        if currentTime < recipe.trimStart {
            seek(to: recipe.trimStart)
        }
    }

    func setTrimEnd(_ value: Double) {
        var updated = recipe
        updated.trimEnd = max(min(value, duration), recipe.trimStart + 0.3)
        updateWithoutHistory(updated)
        if currentTime > trimEnd {
            seek(to: recipe.trimStart)
        }
    }

    func toggleMute() {
        var updated = recipe
        updated.isMuted.toggle()
        commitChange(updated)
    }

    func setSpeed(_ value: Double) {
        var updated = recipe
        updated.speed = min(max(value, VideoEditRecipe.speedRange.lowerBound), VideoEditRecipe.speedRange.upperBound)
        commitChange(updated)
    }

    func resetTrim() {
        var updated = recipe
        updated.trimStart = 0
        updated.trimEnd = duration
        updated.isMuted = false
        updated.speed = 1
        commitChange(updated)
    }

    func resetAll() {
        var fresh = VideoEditRecipe()
        fresh.trimEnd = duration
        commitChange(fresh)
    }

    // MARK: - Undo / redo

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(recipe)
        interactiveBaseline = nil
        applyRecipe(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe)
        interactiveBaseline = nil
        applyRecipe(next)
    }

    // MARK: - Export

    func exportAndSave() async {
        guard !isExporting, let avAsset else { return }
        isExporting = true
        exportProgress = 0
        errorMessage = nil
        savedMessage = nil
        pausePlayback()
        statusMessage = "正在导出视频…"
        defer {
            isExporting = false
            exportProgress = nil
            statusMessage = nil
            refreshFilterBox()
        }

        do {
            let url = try await VideoExportPipeline.export(asset: avAsset, recipe: recipe) { progress in
                Task { @MainActor [weak self] in
                    guard let self, self.isExporting, self.exportProgress != nil else { return }
                    self.exportProgress = min(max(progress, 0), 1)
                }
            }
            exportProgress = nil
            statusMessage = "正在保存到相册…"
            do {
                try await PhotoLibraryWriter.addVideo(at: url)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw VideoEditError.saveFailed(error.localizedDescription)
            }
            try? FileManager.default.removeItem(at: url)
            savedMessage = "已保存到相册，原视频未修改"
        } catch {
            if let localized = error as? LocalizedError, let description = localized.errorDescription {
                errorMessage = description
            } else {
                errorMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    func dismissNotices() {
        errorMessage = nil
        savedMessage = nil
    }
}