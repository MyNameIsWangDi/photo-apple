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

    var systemImage: String {
        switch self {
        case .all: return "circle.grid.2x2"
        case .photos: return "photo"
        case .videos: return "video"
        case .favorites: return "heart"
        }
    }
}

/// 图库浏览维度，对应苹果原生照片 App 的「年 / 月 / 全部照片」切换。
nonisolated enum LibraryScope: String, CaseIterable, Identifiable, Sendable {
    case years
    case months
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .years: return "年"
        case .months: return "月"
        case .all: return "全部照片"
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

    // MARK: - 按年 / 月 / 日分组

    /// 兼容旧调用：默认按日分组（全部照片时间线）。
    var groupedAssets: [AssetDayGroup] {
        groupedAssets(for: .all)
    }

    /// 将当前筛选结果按浏览维度分组（新到旧），用于图库时间线标题。
    func groupedAssets(for scope: LibraryScope) -> [AssetDayGroup] {
        let calendar = Calendar.current
        let now = Date()
        var order: [Date] = []
        var buckets: [Date: [PHAsset]] = [:]
        for asset in filteredAssets {
            let date = asset.creationDate ?? Date.distantPast
            let key = Self.groupingKey(for: date, scope: scope, calendar: calendar)
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = [asset]
            } else {
                buckets[key]?.append(asset)
            }
        }
        return order.map { key in
            AssetDayGroup(
                id: key,
                title: Self.sectionTitle(for: key, scope: scope, relativeTo: now, calendar: calendar),
                assets: buckets[key] ?? []
            )
        }
    }

    /// 计算资源所属分组的起始时间：日 / 月 / 年。
    nonisolated static func groupingKey(for date: Date, scope: LibraryScope, calendar: Calendar = .current) -> Date {
        switch scope {
        case .all:
            return calendar.startOfDay(for: date)
        case .months:
            let components = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: date)
        case .years:
            let components = calendar.dateComponents([.year], from: date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: date)
        }
    }

    /// 分组标题：全部照片使用「今天 / 昨天 / M月d日 EEEE」；月视图「M月」或「yyyy年M月」；年视图「yyyy年」。
    nonisolated static func sectionTitle(
        for key: Date,
        scope: LibraryScope,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        switch scope {
        case .all:
            return dayTitle(for: key, relativeTo: now, calendar: calendar)
        case .months:
            let year = calendar.component(.year, from: key)
            let currentYear = calendar.component(.year, from: now)
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = year == currentYear ? "M月" : "yyyy年M月"
            return formatter.string(from: key)
        case .years:
            return "\(calendar.component(.year, from: key))年"
        }
    }

    nonisolated static func dayTitle(for day: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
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
        #if DEBUG
        // 截图 / UI 测试期间把带人脸的样张固定在图库首位，保证点按第一张即可走通人像流程。
        if ProcessInfo.processInfo.environment["PHOTOAPPLE_SCREENSHOT_MODE"] == "1",
           let portraitID = UserDefaults.standard.string(forKey: DebugMediaSeeder.portraitDefaultsKey),
           let index = items.firstIndex(where: { $0.localIdentifier == portraitID }),
           index > 0 {
            let portrait = items.remove(at: index)
            items.insert(portrait, at: 0)
        }
        #endif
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

    func exitSelection() {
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
