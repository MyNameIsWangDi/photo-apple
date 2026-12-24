@preconcurrency import Photos
import SwiftUI
import UIKit

nonisolated struct SelectedAsset: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

struct LibraryView: View {
    var isActive: Bool = true
    @State private var model = PhotoLibraryModel()
    @State private var editingAsset: SelectedAsset?
    @State private var videoAsset: SelectedAsset?
    @State private var pendingDelete: SelectedAsset?
    @State private var infoAsset: SelectedAsset?
    @State private var pendingBatchDelete = false

    // 苹果原生照片 App 风格的浏览状态
    @State private var scope: LibraryScope = .all
    @State private var pinchBaseColumns: Int?
    @AppStorage("library.gridColumns") private var columnCount: Int = 3
    @Namespace private var scopeNamespace

    private let gridSpacing: CGFloat = 3
    private let minColumns = 3
    private let maxColumns = 6

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if model.isSelecting {
                        selectionBar
                    }
                }
                .navigationTitle("图库")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if model.accessState == .authorized || model.accessState == .limited {
                            Button(model.isSelecting ? "完成" : "选择") {
                                withAnimation(.snappy(duration: 0.25)) {
                                    model.toggleSelecting()
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if model.isSelecting {
                            Button(model.allSelected ? "取消全选" : "全选") {
                                withAnimation(.snappy(duration: 0.25)) {
                                    model.toggleSelectAll()
                                }
                            }
                        } else {
                            Menu {
                                Picker("筛选", selection: filterBinding) {
                                    ForEach(LibraryFilter.allCases) { filter in
                                        Label(filter.title, systemImage: filter.systemImage).tag(filter)
                                    }
                                }
                                Divider()
                                Button {
                                    Task { await model.refresh() }
                                } label: {
                                    Label("刷新图库", systemImage: "arrow.clockwise")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .accessibilityLabel("筛选与刷新")
                        }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .task(id: isActive) {
            // TabView 会预先实例化所有 Tab；仅在切到图库时才访问相册，避免启动即弹权限框
            guard isActive else { return }
            #if DEBUG
            await applyScreenshotScopeIfNeeded()
            #endif
            await model.refresh()
            #if DEBUG
            await openEditorForScreenshotIfNeeded()
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            guard isActive else { return }
            Task { await model.refresh() }
        }
        .onChange(of: editingAsset?.id) { _, newValue in
            if newValue == nil {
                Task { await model.refresh() }
            }
        }
        .onChange(of: videoAsset?.id) { _, newValue in
            if newValue == nil {
                Task { await model.refresh() }
            }
        }
        .fullScreenCover(item: $editingAsset) { selection in
            PhotoEditorView(asset: selection.asset)
        }
        .fullScreenCover(item: $videoAsset) { selection in
            VideoPlayerView(asset: selection.asset)
        }
        .sheet(item: $infoAsset) { selection in
            AssetInfoView(asset: selection.asset)
        }
        .confirmationDialog(
            "删除",
            isPresented: deleteDialogBinding,
            titleVisibility: .visible
        ) {
            Button(deleteButtonTitle, role: .destructive) {
                guard let target = pendingDelete else { return }
                pendingDelete = nil
                Task { await model.delete(target.asset) }
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text("将从系统相册中永久删除，无法撤销。")
        }
        .alert("提示", isPresented: errorBinding) {
            Button("好", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var filterBinding: Binding<LibraryFilter> {
        Binding(
            get: { model.filter },
            set: { newValue in
                withAnimation(.snappy(duration: 0.25)) {
                    model.filter = newValue
                }
            }
        )
    }

    #if DEBUG
    /// CI 截图场景：设置初始浏览维度（年 / 月），默认为全部照片。
    @MainActor
    private func applyScreenshotScopeIfNeeded() {
        switch ProcessInfo.processInfo.environment["PHOTOAPPLE_LIBRARY_SCOPE"] ?? "" {
        case "years":
            scope = .years
        case "months":
            scope = .months
        default:
            break
        }
    }

    /// CI 截图场景：自动打开第一张照片的编辑页。
    @MainActor
    private func openEditorForScreenshotIfNeeded() async {
        guard ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_EDITOR"] == "1" else { return }
        // 图库首次刷新、相册授权与缩略图加载存在异步延迟，轮询等待第一张图片出现
        for _ in 0..<25 {
            if editingAsset != nil { return }
            if let asset = model.filteredAssets.first(where: { $0.mediaType == .image }) {
                editingAsset = SelectedAsset(asset: asset)
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
    #endif

    private var deleteButtonTitle: String {
        pendingDelete?.asset.mediaType == .video ? "删除视频" : "删除照片"
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { newValue in
                if !newValue { pendingDelete = nil }
            }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { newValue in
                if !newValue { model.errorMessage = nil }
            }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch model.accessState {
        case .unknown:
            ProgressView("正在请求相册访问…")
                .tint(.yellow)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .denied:
            permissionDenied

        case .authorized, .limited:
            if model.assets.isEmpty {
                ContentUnavailableView(
                    "暂无照片",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("用相机拍摄，或在系统相册中添加照片后会显示在这里")
                )
            } else {
                libraryBody
            }
        }
    }

    private var libraryBody: some View {
        VStack(spacing: 0) {
            scopePicker
                .padding(.top, 2)
                .padding(.bottom, 10)

            if model.accessState == .limited {
                limitedBanner
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            if model.filteredAssets.isEmpty {
                ContentUnavailableView(
                    "该分类下暂无内容",
                    systemImage: "photo.on.rectangle",
                    description: Text("换个分类看看，或用相机拍摄新内容")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid
            }
        }
    }

    // MARK: - 年 / 月 / 全部照片

    private var scopePicker: some View {
        HStack(spacing: 2) {
            ForEach(LibraryScope.allCases) { item in
                let isSelected = scope == item
                Button {
                    guard scope != item else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.28)) {
                        scope = item
                    }
                } label: {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.9))
                        .padding(.horizontal, item == .all ? 14 : 16)
                        .frame(height: 34)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.yellow)
                                    .matchedGeometryEffect(id: "library-scope", in: scopeNamespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }

    private var gridColumns: [GridItem] {
        let count = min(maxColumns, max(minColumns, columnCount))
        return Array(repeating: GridItem(.flexible(minimum: 30), spacing: gridSpacing), count: count)
    }

    private var grid: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(model.groupedAssets(for: scope)) { group in
                    Section {
                        LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                            ForEach(group.assets, id: \.localIdentifier) { asset in
                                assetCell(asset)
                            }
                        }
                        .padding(.horizontal, 3)
                        .padding(.bottom, 18)
                    } header: {
                        sectionHeader(group)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .simultaneousGesture(magnifyGesture)
    }

    private func sectionHeader(_ group: AssetDayGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(group.title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text("\(group.assets.count) 项")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(Color.black.opacity(0.3))
            }
        }
    }

    /// 双指捏合改变网格密度（3–6 列），与系统照片 App 的网格缩放一致。
    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchBaseColumns == nil {
                    pinchBaseColumns = columnCount
                }
                let base = Double(pinchBaseColumns ?? columnCount)
                let scale = max(Double(value.magnification), 0.05)
                let target = Int((base / scale).rounded())
                let clamped = min(maxColumns, max(minColumns, target))
                if clamped != columnCount {
                    withAnimation(.snappy(duration: 0.2)) {
                        columnCount = clamped
                    }
                    Haptics.selection()
                }
            }
            .onEnded { _ in
                pinchBaseColumns = nil
            }
    }

    private func assetCell(_ asset: PHAsset) -> some View {
        let isSelected = model.selectedIDs.contains(asset.localIdentifier)
        return Button {
            if model.isSelecting {
                withAnimation(.snappy(duration: 0.2)) {
                    model.toggleSelection(asset)
                }
                Haptics.selection()
            } else if asset.mediaType == .image {
                editingAsset = SelectedAsset(asset: asset)
            } else {
                videoAsset = SelectedAsset(asset: asset)
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                AssetThumbnailView(
                    asset: asset,
                    manager: model.imageManager,
                    showsMediaBadge: !model.isSelecting
                )
                if model.isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.yellow : Color.white)
                        .shadow(color: .black.opacity(0.55), radius: 3)
                        .padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                if !model.isSelecting {
                    model.toggleSelecting()
                }
                if !model.selectedIDs.contains(asset.localIdentifier) {
                    model.toggleSelection(asset)
                }
            } label: {
                Label("选择", systemImage: "checkmark.circle")
            }
            Button {
                infoAsset = SelectedAsset(asset: asset)
            } label: {
                Label("查看信息", systemImage: "info.circle")
            }
            Button {
                Task { await model.toggleFavorite(for: asset) }
            } label: {
                Label(asset.isFavorite ? "取消收藏" : "收藏", systemImage: asset.isFavorite ? "heart.slash" : "heart")
            }
            Button(role: .destructive) {
                pendingDelete = SelectedAsset(asset: asset)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text(model.selectionCount == 0 ? "点按选择项目" : "已选 \(model.selectionCount) 项")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.leading, 6)

            Spacer(minLength: 4)

            Button {
                Task { await model.setFavorite(true, for: model.selectedAssets()) }
            } label: {
                Label("收藏", systemImage: "heart")
            }
            .disabled(model.selectionCount == 0)

            Button {
                Task { await model.setFavorite(false, for: model.selectedAssets()) }
            } label: {
                Label("取消收藏", systemImage: "heart.slash")
            }
            .disabled(model.selectionCount == 0)

            Button(role: .destructive) {
                pendingBatchDelete = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(model.selectionCount == 0)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.glass)
        .tint(.yellow)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .confirmationDialog("删除所选项目", isPresented: $pendingBatchDelete, titleVisibility: .visible) {
            Button("删除 \(model.selectionCount) 项", role: .destructive) {
                Task { await model.deleteSelected() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将从系统相册中永久删除所选项目，无法撤销。")
        }
    }

    private var limitedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.badge.checkmark")
                .foregroundStyle(.yellow)
            Text("当前仅可访问你授权的照片")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
            Spacer()
            Button("管理") {
                model.presentLimitedPicker()
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.glass)
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private var permissionDenied: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 46, weight: .thin))
                .foregroundStyle(.yellow.opacity(0.8))
            Text("需要相册权限")
                .font(.headline)
            Text("请允许 PhotoApple 访问相册，以便浏览和编辑你的照片与视频。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button("前往系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.glassProminent)
            .tint(.yellow)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Thumbnail

struct AssetThumbnailView: View {
    let asset: PHAsset
    let manager: PHCachingImageManager
    var showsMediaBadge: Bool = true

    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ZStack {
                    Color.white.opacity(0.06)

                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.white.opacity(0.25))
                    }

                    if showsMediaBadge {
                        if asset.mediaType == .video {
                            VStack {
                                Spacer()
                                HStack {
                                    Spacer()
                                    Label(durationText, systemImage: "video.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(.black.opacity(0.55), in: .capsule)
                                }
                            }
                            .padding(6)
                        }

                        if asset.isFavorite {
                            VStack {
                                HStack {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.yellow)
                                        .padding(5)
                                        .background(.black.opacity(0.45), in: .circle)
                                    Spacer()
                                }
                                Spacer()
                            }
                            .padding(6)
                        }
                    }
                }
            }
            .clipped()
            .task(id: asset.localIdentifier) {
                let size = CGSize(width: 600, height: 600)
                image = await loadThumbnail(size: size)
            }
    }

    private var durationText: String {
        let total = Int(asset.duration.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func loadThumbnail(size: CGSize) async -> UIImage? {
        let payload: ImagePayload = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            manager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFill,
                options: options
            ) { result, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    continuation.resume(returning: ImagePayload(image: nil))
                    return
                }
                if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
                    return
                }
                continuation.resume(returning: ImagePayload(image: result))
            }
        }
        return payload.image
    }
}
