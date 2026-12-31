@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import PhotoApple

struct VideoExportTests {
    @Test func videoExportAppliesTrimAndSpeed() async throws {
        guard let sourceURL = DebugVideoFactory.writeSampleVideo() else {
            Issue.record("无法生成测试视频")
            return
        }
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        var recipe = VideoEditRecipe()
        recipe.trimStart = 0.5
        recipe.trimEnd = 2.5
        recipe.speed = 2.0
        recipe.lutID = BuiltInLUT.tealOrange.id
        recipe.lutIntensity = 0.8

        let asset = AVURLAsset(url: sourceURL)
        let sourceDuration = CMTimeGetSeconds(try await asset.load(.duration))
        #expect(sourceDuration > 2.8, "测试样张应为完整 3 秒，当前：\(sourceDuration)")
        let outputURL = try await VideoExportPipeline.export(asset: asset, recipe: recipe)
        defer { try? FileManager.default.removeItem(at: outputURL) }

        #expect(FileManager.default.fileExists(atPath: outputURL.path))
        let outputDuration = CMTimeGetSeconds(try await AVURLAsset(url: outputURL).load(.duration))
        // 2 秒源范围按 2× 导出，成片应约 1 秒（允许编码帧对齐误差）。
        #expect(outputDuration > 0.7 && outputDuration < 1.3, "变速导出时长异常：\(outputDuration)")
        let videoTracks = try await AVURLAsset(url: outputURL).loadTracks(withMediaType: .video)
        #expect(videoTracks.count == 1)
    }
}
