@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import PhotoApple

nonisolated final class ExportProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []

    func append(_ value: Double) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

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
        let progressBox = ExportProgressBox()
        let outputURL = try await VideoExportPipeline.export(asset: asset, recipe: recipe) { value in
            progressBox.append(value)
        }
        defer { try? FileManager.default.removeItem(at: outputURL) }

        let progressValues = progressBox.snapshot()
        #expect(progressValues.contains { abs($0 - 1.0) < 0.0001 }, "导出完成时应回调 100% 进度")
        #expect(progressValues.allSatisfy { $0 >= 0 && $0 <= 1 }, "导出进度应位于 0...1")

        #expect(FileManager.default.fileExists(atPath: outputURL.path))
        let outputDuration = CMTimeGetSeconds(try await AVURLAsset(url: outputURL).load(.duration))
        // 2 秒源范围按 2× 导出，成片应约 1 秒（允许编码帧对齐误差）。
        #expect(outputDuration > 0.7 && outputDuration < 1.3, "变速导出时长异常：\(outputDuration)")
        let videoTracks = try await AVURLAsset(url: outputURL).loadTracks(withMediaType: .video)
        #expect(videoTracks.count == 1)
    }
}
