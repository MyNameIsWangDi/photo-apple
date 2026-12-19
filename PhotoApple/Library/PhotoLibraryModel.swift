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

nonisolated struct AssetDayGroup: Identifiable {
    let id: Date
    let title: String
    let assets: [PHAsset]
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

    // MARK: - 多选

    var isSelecting = false
    var selectedIDs: Set<String> = []

    let imageManager = PHCachingImageManager()

    var selectionCount: Int { selectedIDs.count }

    var allSelected: Bool {
        let visible = filteredAssets
        return !visible.isEmpty && visible.allSatisfy { selectedIDs.contains($0.localIdentifier) }
    }

    func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting {
            selectedIDs.removeAll()
        }
    }

    func toggleSelection(_ asset: PHAsset) {
        let id = asset.localIdentifier
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func toggleSelectAll() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(filteredAssets.map(\.localIdentifier))
        }
    }

    func selectedAssets() -> [PHAsset] {
        assets.filter { selectedIDs.contains($0.localIdentifier) }
    }

    // MARK: - 按日期分组

    /// 将当前筛选结果按拍摄日期分组（新到旧），用于时间线标题。
    var groupedAssets: [AssetDayGroup] {
        let calendar = Calendar.current
        let now = Date()
        var order: [Date] = []
        var buckets: [Date: [PHAsset]] = [:]
        for asset in filteredAssets {
            let date = asset.creationDate ?? Date.distantPast
            let day = calendar.startOfDay(for: date)
            if buckets[day] == nil {
                order.append(day)
                buckets[day] = [asset]
            } else {
                buckets[day]?.append(asset)
            }
        }
        return order.map { day in
            AssetDayGroup(
                id: day,
                title: Self.dayTitle(for: day, relativeTo: now, calendar: calendar),
                assets: buckets[day] ?? []
            )
        }
    }

    static func dayTitle(for day: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) {
            return "今天"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
           calendar.isDate(day, inSameDayAs: yesterday) {
            return "昨天"
        }
        let year = calendar.component(.year, from: day)
        let currentYear = calendar.component(.year, from: now)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = year == currentYear ? "M月d日 EEEE" : "yyyy年M月d日"
        return formatter.string(from: day)
    }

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
        selectedIDs.formIntersection(Set(items.map(\.localIdentifier)))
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
        await deleteAssets([asset])
    }

    func deleteSelected() async {
        await deleteAssets(selectedAssets())
    }

    /// 批量设置收藏状态（供多选操作使用）。
    func setFavorite(_ favorite: Bool, for assets: [PHAsset]) async {
        guard !assets.isEmpty else { return }
        let boxes = assets.map { PhotoAssetBox(asset: $0) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for box in boxes {
                    PHAssetChangeRequest(for: box.asset).isFavorite = favorite
                }
            }
            exitSelection()
            loadAssets()
        } catch {
            errorMessage = (favorite ? "收藏失败：" : "取消收藏失败：") + error.localizedDescription
        }
    }

    private func deleteAssets(_ targets: [PHAsset]) async {
        guard !targets.isEmpty else { return }
        let boxes = targets.map { PhotoAssetBox(asset: $0) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(boxes.map(\.asset) as NSArray)
            }
            exitSelection()
            loadAssets()
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    private func exitSelection() {
        selectedIDs.removeAll()
        isSelecting = false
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