@preconcurrency import AVFoundation
import CoreImage
import UIKit

nonisolated enum VideoEditError: LocalizedError, Equatable, Sendable {
    case missingVideoTrack
    case loadFailed
    case exportFailed(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "视频缺少可用的画面轨道"
        case .loadFailed:
            return "无法读取视频资源"
        case .exportFailed(let reason):
            return "视频导出失败：\(reason)"
        case .saveFailed(let reason):
            return "保存到相册失败：\(reason)"
        }
    }
}

/// 跨并发边界传递导出会话，用于在导出期间定期读取进度（AVAssetExportSession 本身非 Sendable）。
nonisolated final class ExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(_ session: AVAssetExportSession) { self.session = session }
}

/// 线程安全配方盒：AVFoundation 逐帧回调在后台线程读取最新调色参数，实现实时预览与导出复用。
nonisolated final class VideoRecipeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var recipe: VideoEditRecipe

    init(_ recipe: VideoEditRecipe = VideoEditRecipe()) {
        self.recipe = recipe
    }

    func update(_ recipe: VideoEditRecipe) {
        lock.lock()
        self.recipe = recipe
        lock.unlock()
    }

    func current() -> VideoEditRecipe {
        lock.lock()
        defer { lock.unlock() }
        return recipe
    }
}

/// 视频逐帧 Core Image 渲染与 AVAssetExportSession 导出管线。
nonisolated enum VideoExportPipeline {
    static func makeVideoComposition(for asset: AVAsset, recipeBox: VideoRecipeBox) -> AVVideoComposition {
        AVVideoComposition(asset: asset) { request in
            autoreleasepool {
                let recipe = recipeBox.current()
                let extent = request.sourceImage.extent
                let output = recipe.apply(to: request.sourceImage).cropped(to: extent)
                request.finish(with: output, context: nil)
            }
        }
    }

    /// 生成带裁剪范围、变速与静音设置的视频合成。
    static func makeComposition(
        asset: AVAsset,
        start: Double,
        end: Double,
        isMuted: Bool,
        speed: Double = 1
    ) async throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        let assetDuration = try await asset.load(.duration)
        let total = CMTimeGetSeconds(assetDuration)
        guard total.isFinite, total > 0 else { throw VideoEditError.loadFailed }

        let clampedStart = max(0, min(start, max(total - 0.1, 0)))
        let clampedEnd = max(clampedStart + 0.1, min(end, total))
        let range = CMTimeRange(
            start: CMTime(seconds: clampedStart, preferredTimescale: 600),
            end: CMTime(seconds: clampedEnd, preferredTimescale: 600)
        )

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideo = videoTracks.first else { throw VideoEditError.missingVideoTrack }
        guard let compositionVideo = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw VideoEditError.missingVideoTrack
        }
        try compositionVideo.insertTimeRange(range, of: sourceVideo, at: .zero)
        let transform = try await sourceVideo.load(.preferredTransform)
        compositionVideo.preferredTransform = transform

        if !isMuted {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let sourceAudio = audioTracks.first,
               let compositionAudio = composition.addMutableTrack(
                   withMediaType: .audio,
                   preferredTrackID: kCMPersistentTrackID_Invalid
               ) {
                try? compositionAudio.insertTimeRange(range, of: sourceAudio, at: .zero)
            }
        }

        // 变速：压缩或拉伸整条合成的时间轴，视频与音频保持同步。
        let clampedSpeed = min(max(speed, VideoEditRecipe.speedRange.lowerBound), VideoEditRecipe.speedRange.upperBound)
        if abs(clampedSpeed - 1) > 0.001 {
            let fullRange = CMTimeRange(start: .zero, duration: composition.duration)
            let scaledDuration = CMTimeMultiplyByFloat64(composition.duration, multiplier: 1.0 / clampedSpeed)
            composition.scaleTimeRange(fullRange, toDuration: scaledDuration)
        }
        return composition
    }

    /// 导出调色、LOG 还原、LUT、裁剪与静音后的 MP4 到临时目录，并以 0...1 回调导出进度。
    static func export(
        asset: AVAsset,
        recipe: VideoEditRecipe,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        let trimmed = recipe.clamped(duration: duration)
        let range = trimmed.resolvedTrimRange(duration: duration)
        let composition = try await makeComposition(
            asset: asset,
            start: range.start,
            end: range.end,
            isMuted: trimmed.isMuted,
            speed: trimmed.speed
        )
        let box = VideoRecipeBox(trimmed)
        let videoComposition = makeVideoComposition(for: composition, recipeBox: box)

        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw VideoEditError.exportFailed("无法创建导出会话")
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoApple-Video-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outputURL)
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = false

        // 变速后仍保持人声音高，避免快进时变成尖细的“磁带声”。
        if abs(trimmed.speed - 1) > 0.001,
           let audioTrack = composition.tracks(withMediaType: .audio).first {
            let inputParameters = AVMutableAudioMixInputParameters(track: audioTrack)
            inputParameters.audioTimePitchAlgorithm = .timeDomain
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = [inputParameters]
            session.audioMix = audioMix
        }

        let sessionBox = ExportSessionBox(session)
        let progressTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                let value = Double(sessionBox.session.progress)
                onProgress?(min(max(value, 0), 1))
                try? await Task.sleep(for: .milliseconds(180))
            }
        }
        defer { progressTask.cancel() }

        do {
            try await session.export(to: outputURL, as: .mp4)
            onProgress?(1)
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw VideoEditError.exportFailed(error.localizedDescription)
        }
        return outputURL
    }

    /// 抽取指定时间点的预览帧（应用视频方向），用于 LUT 缩略图与静态画面。
    static func frameImage(
        from asset: AVAsset,
        at seconds: Double,
        maxDimension: CGFloat = 720
    ) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        let time = CMTime(seconds: max(seconds, 0), preferredTimescale: 600)
        do {
            let result = try await generator.image(at: time)
            return UIImage(cgImage: result.image)
        } catch {
            return nil
        }
    }
}