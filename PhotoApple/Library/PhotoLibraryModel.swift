@preconcurrency import Photos
@preconcurrency import PhotosUI
import Observation
import UIKit

nonisolated enum LibraryFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case photos
    case videos
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .photos: return "照片"
        case .videos: return "视频"
        case .favorites: return "收藏"
        }
    }
}

@Observable
final class PhotoLibraryModel {
    enum AccessState: Equatable {
        case unknown
        case authorized
        case limited
        case denied
    }

    var accessState: AccessState = .unknown
    var assets: [PHAsset] = []
    var filter: LibraryFilter = .all
    var isLoading = false
    var errorMessage: String?

    let imageManager = PHCachingImageManager()

    var filteredAssets: [PHAsset] {
        switch filter {
        case .all:
            return assets
        case .photos:
            return assets.filter { $0.mediaType == .image }
        case .videos:
            return assets.filter { $0.mediaType == .video }
        case .favorites:
            return assets.filter { $0.isFavorite }
        }
    }

    func refresh() async {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }

        switch status {
        case .authorized:
            accessState = .authorized
        case .limited:
            accessState = .limited
        case .denied, .restricted:
            accessState = .denied
        default:
            accessState = .unknown
        }

        guard accessState == .authorized || accessState == .limited else {
            assets = []
            return
        }
        loadAssets()
    }

    func loadAssets() {
        isLoading = true
        defer { isLoading = false }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false

        let result = PHAsset.fetchAssets(with: options)
        var items: [PHAsset] = []
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image || asset.mediaType == .video {
                items.append(asset)
            }
        }
        assets = items
    }

    func toggleFavorite(for asset: PHAsset) async {
        let target = !asset.isFavorite
        let box = PhotoAssetBox(asset: asset)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: box.asset).isFavorite = target
            }
            loadAssets()
        } catch {
            errorMessage = "收藏操作失败：\(error.localizedDescription)"
        }
    }

    func delete(_ asset: PHAsset) async {
        let box = PhotoAssetBox(asset: asset)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([box.asset] as NSArray)
            }
            loadAssets()
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    func presentLimitedPicker() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            let root = windowScene.windows.first(where: \.isKeyWindow)?.rootViewController else {
            return
        }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
    }
}

extension PhotoLibraryModel {
    /// 异步请求指定尺寸的图片。回调只返回最终结果，避免多次 resume。
    func loadImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit,
        resizeMode: PHImageRequestOptionsResizeMode = .fast,
        network: Bool = true
    ) async -> UIImage? {
        let payload: ImagePayload = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = resizeMode
            options.isNetworkAccessAllowed = network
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