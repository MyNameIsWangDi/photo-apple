@preconcurrency import Photos
import Foundation

/// PhotoKit 写入统一入口。
/// 在 Swift 6 默认 MainActor 隔离下，直接写在 @MainActor 方法里的 `performChanges` 闭包
/// 会继承 MainActor 隔离，而 PhotoKit 会在后台队列执行该闭包，从而触发 dispatch_assert_queue 崩溃。
/// 因此所有写入闭包都放在 nonisolated 上下文中构造。
nonisolated enum PhotoLibraryWriter {
    static func addImageData(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
    }

    static func addVideo(at url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    static func setFavorite(_ favorite: Bool, assetBoxes: [PhotoAssetBox]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            for box in assetBoxes {
                PHAssetChangeRequest(for: box.asset).isFavorite = favorite
            }
        }
    }

    static func setFavorite(_ favorite: Bool, assetBox: PhotoAssetBox) async throws {
        try await setFavorite(favorite, assetBoxes: [assetBox])
    }

    static func delete(assetBoxes: [PhotoAssetBox]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assetBoxes.map(\.asset) as NSArray)
        }
    }

    static func delete(assetBox: PhotoAssetBox) async throws {
        try await delete(assetBoxes: [assetBox])
    }

    /// 调试素材写入：按指定创建时间加入渐变卡片与最后的人像样张，并记录人像资源 ID。
    static func addDebugSeed(
        portraitData: Data,
        gradientData: [Data],
        createdPortraitID: CreatedAssetBox
    ) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let now = Date()
            for (index, data) in gradientData.enumerated() {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
                request.creationDate = now.addingTimeInterval(Double(index - 10) * 60)
            }
            let portraitRequest = PHAssetCreationRequest.forAsset()
            portraitRequest.addResource(with: .photo, data: portraitData, options: nil)
            portraitRequest.creationDate = now
            createdPortraitID.localIdentifier = portraitRequest.placeholderForCreatedAsset?.localIdentifier
        }
    }

    /// 调试视频写入：把本地生成的样片加入相册并回传资源 ID。
    static func addDebugVideo(at url: URL, createdID: CreatedAssetBox) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            if let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) {
                createdID.localIdentifier = request.placeholderForCreatedAsset?.localIdentifier
            }
        }
    }
}