@preconcurrency import Photos
import SwiftUI
import UIKit

nonisolated struct SelectedAsset: Identifiable {
    let asset: PHAsset
    var opensInfo: Bool = false
    var id: String { asset.localIdentifier }
}

nonisolated struct CollageRequest: Identifiable {
    let assets: [PHAsset]
    let id = UUID()

    init(assets: [PHAsset]) {
        self.assets = assets
    }
}

struct LibraryView: View {
    var isActive: Bool = true
    @State private var model = PhotoLibraryModel()
    @State private var editingAsset: SelectedAsset?
    @State private var previewAsset: SelectedAsset?
    @State private var videoEditingAsset: SelectedAsset?
    @State private var pendingDelete: SelectedAsset?
    @State private var collageRequest: CollageRequest?
    @State private var pendingBatchDelete = false
    @State private var debugSeedReady = false
    @State private var showsFilterPanel = false

    // 苹果原生照片 App 风格的浏览状态
    @State private var scope: LibraryScope = .all
    @State private var pinchBaseColumns: Int?
    @State private var lastHapticColumn: Int?
    @AppStorage("library.gridColumns") private var columnCount: Int = 5

    private let gridSpacing: CGFloat = 1
    private let minColumns = 3
    private let maxColumns = 20
    private let dateSubtitleMaxColumns = 4

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomInlineArea
            }
        .preferredColorScheme(.dark)
        .task(id: isActive) {
            // TabView 会预先实例化所有 Tab；仅在切到图库时才访问相册，避免启动即弹权限框
            guard isActive else { return }
            #if DEBUG
            applyScreenshotScopeIfNeeded()
            #endif
            await model.refresh()
            #if DEBUG
            if await DebugMediaSeeder.seedIfNeeded() {
                await model.refresh()
            }
            debugSeedReady = true
            await openPreviewForScreenshotIfNeeded()
            await openEditorForScreenshotIfNeeded()
            await openCollageForScreenshotIfNeeded()
            await openVideoEditorForScreenshotIfNeeded()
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
        .onChange(of: previewAsset?.id) { _, newValue in
            if newValue == nil {
                Task { await model.refresh() }
            }
        }
        .fullScreenCover(item: $editingAsset) { selection in
            PhotoEditorView(asset: selection.asset)
        }
        .fullScreenCover(item: $previewAsset) { selection in
            AssetPreviewView(asset: selection.asset, showsInfoInitially: selection.opensInfo)
        }
        .fullScreenCover(item: $collageRequest) { request in
            CollageSheet(assets: request.assets)
        }
        .fullScreenCover(item: $videoEditingAsset) { selection in
            VideoEditorView(asset: selection.asset)
        }
        .onChange(of: videoEditingAsset?.id) { _, newValue in
            if newValue == nil {
                Task { await model.refresh() }
            }
        }
        .onChange(of: collageRequest?.id) { _, newValue in
            if newValue == nil {
                model.exitSelection()
                Task { await model.refresh() }
            }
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
        if let raw = ProcessInfo.processInfo.environment["PHOTOAPPLE_LIBRARY_COLUMNS"],
           let value = Int(raw) {
            columnCount = min(maxColumns, max(minColumns, value))
        }
        if ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_FILTER"] == "1" {
            showsFilterPanel = true
        }
    }

    /// CI 截图优先使用带人脸的样张，让人像精修、滤镜与水印截图更真实。
    @MainActor
    private func preferredScreenshotAsset() -> PHAsset? {
        if let portrait = DebugMediaSeeder.portraitAsset() {
            return portrait
        }
        return model.filteredAssets.first(where: { $0.mediaType == .image })
    }

    /// CI 截图场景：自动打开一张照片的编辑页。
    @MainActor
    private func openEditorForScreenshotIfNeeded() async {
        guard ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_EDITOR"] == "1" else { return }
        // 图库首次刷新、相册授权与缩略图加载存在异步延迟，轮询等待第一张图片出现
        for _ in 0..<25 {
            if editingAsset != nil { return }
            if let asset = preferredScreenshotAsset() {
                editingAsset = SelectedAsset(asset: asset)
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    /// CI 截图场景：自动打开一张照片的预览页，验证「点击即预览」流程。
    @MainActor
    private func openPreviewForScreenshotIfNeeded() async {
        let env = ProcessInfo.processInfo.environment
        let wantsVideo = env["PHOTOAPPLE_AUTO_OPEN_PREVIEW_VIDEO"] == "1"
        let opensInfo = env["PHOTOAPPLE_PREVIEW_INFO"] == "1"
        guard env["PHOTOAPPLE_AUTO_OPEN_PREVIEW"] == "1" || wantsVideo else { return }
        for _ in 0..<25 {
            if previewAsset != nil { return }
            if wantsVideo {
                if let video = DebugMediaSeeder.videoAsset() ?? model.assets.first(where: { $0.mediaType == .video }) {
                    previewAsset = SelectedAsset(asset: video, opensInfo: opensInfo)
                    return
                }
            } else if let asset = preferredScreenshotAsset() {
                previewAsset = SelectedAsset(asset: asset, opensInfo: opensInfo)
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
    /// CI 截图场景：自动选取前 3 张照片（优先后人像样张）并打开拼图面板。
    @MainActor
    private func openCollageForScreenshotIfNeeded() async {
        guard ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_COLLAGE"] == "1" else { return }
        for _ in 0..<25 {
            if collageRequest != nil { return }
            let images = model.filteredAssets.filter { $0.mediaType == .image }
            if let portrait = DebugMediaSeeder.portraitAsset(),
               let portraitInLibrary = images.first(where: { $0.localIdentifier == portrait.localIdentifier }) {
                let rest = images.filter { $0.localIdentifier != portrait.localIdentifier }
                if rest.count >= 2 {
                    collageRequest = CollageRequest(assets: [portraitInLibrary] + Array(rest.prefix(2)))
                    return
                }
            }
            if images.count >= 3 {
                collageRequest = CollageRequest(assets: Array(images.prefix(3)))
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    /// CI 截图场景：自动打开视频调色工作台（LOG / LUT / 裁剪）。
    @MainActor
    private func openVideoEditorForScreenshotIfNeeded() async {
        guard ProcessInfo.processInfo.environment["PHOTOAPPLE_AUTO_OPEN_VIDEO_EDITOR"] == "1" else { return }
        for _ in 0..<25 {
            if videoEditingAsset != nil { return }
            if let video = DebugMediaSeeder.videoAsset() ?? model.assets.first(where: { $0.mediaType == .video }) {
                videoEditingAsset = SelectedAsset(asset: video)
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    #endif

    private var headerExtraHeight: CGFloat {
        showsFilterPanel && !model.isSelecting ? 72 : 0
    }

    @ViewBuilder
    private var bottomInlineArea: some View {
        if pendingBatchDelete || pendingDelete != nil {
            deleteConfirmBar
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if model.isSelecting {
            selectionBar
        }
    }

    private var deleteConfirmBar: some View {
        let isBatch = pendingBatchDelete
        let title: String = {
            if isBatch { return "删除所选 \(model.selectionCount) 项？" }
            guard let pendingDelete else { return "删除项目？" }
            if pendingDelete.asset.mediaType == .video { return "删除这段视频？" }
            if pendingDelete.asset.mediaSubtypes.contains(.photoLive) { return "删除这张实况照片？" }
            return "删除这张照片？"
        }()
        return VStack(spacing: 0) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("将从系统相册中永久删除，无法撤销")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("取消") {
                    withAnimation(.snappy(duration: 0.22)) {
                        pendingBatchDelete = false
                        pendingDelete = nil
                    }
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(height: 38)
                .padding(.horizontal, 8)
                .buttonStyle(.plain)
                .accessibilityLabel("取消删除")

                Button("确认删除", role: .destructive) {
                    confirmPendingDelete()
                }
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(.red)
                .frame(height: 38)
                .padding(.horizontal, 8)
                .buttonStyle(.plain)
                .accessibilityLabel("确认删除")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(EditorPalette.panel)
    }

    private func confirmPendingDelete() {
        if pendingBatchDelete {
            pendingBatchDelete = false
            Task { await model.deleteSelected() }
            return
        }
        guard let target = pendingDelete else { return }
        pendingDelete = nil
        Task { await model.delete(target.asset) }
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
            if isWaitingForDebugSeed {
                ProgressView("正在准备样张…")
                    .tint(.yellow)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.assets.isEmpty {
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

    private var isWaitingForDebugSeed: Bool {
        #if DEBUG
        DebugMediaSeeder.isEnabled && !debugSeedReady
        #else
        false
        #endif
    }

    private var scopeBinding: Binding<LibraryScope> {
        Binding(
            get: { scope },
            set: { newValue in
                guard scope != newValue else { return }
                Haptics.selection()
                withAnimation(.snappy(duration: 0.25)) {
                    scope = newValue
                }
            }
        )
    }

    private var effectiveColumnCount: Int {
        min(maxColumns, max(minColumns, columnCount))
    }

    private var showsDateSubtitle: Bool {
        effectiveColumnCount <= dateSubtitleMaxColumns
            && model.filteredAssets.first?.creationDate != nil
    }

    private var headerSubtitle: String {
        if showsDateSubtitle,
           let date = model.filteredAssets.first?.creationDate {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy年M月d日"
            return formatter.string(from: date)
        }
        return "\(model.filteredAssets.count) 个项目"
    }

    private var libraryBody: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(spacing: 0) {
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
                            .padding(.top, 120)
                        } else {
                            gridContent(width: proxy.size.width)
                        }
                    }
                    .padding(.top, 160 + headerExtraHeight)
                    .padding(.bottom, 24)
                }
                .ignoresSafeArea(edges: .top)
                .simultaneousGesture(magnifyGesture)

                libraryHeader

                if let error = model.errorMessage {
                    EditorNoticeBanner(
                        text: error,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        actionTitle: "知道了"
                    ) {
                        model.errorMessage = nil
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 156 + headerExtraHeight)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(3)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.snappy(duration: 0.24), value: model.errorMessage)
    }

    // MARK: - 顶部平面标题栏（图库 / 项目数或日期 / 筛选 / 选择）

    private var libraryHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("图库")
                        .appFont(size: 32, weight: .bold, relativeTo: .largeTitle)
                        .foregroundStyle(AppDesign.Palette.textPrimary)
                    Text(headerSubtitle)
                        .appFont(size: 14, weight: .medium, relativeTo: .subheadline)
                        .foregroundStyle(AppDesign.Palette.textTertiary)
                        .contentTransition(showsDateSubtitle ? .opacity : .numericText())
                        .animation(.easeInOut(duration: 0.18), value: headerSubtitle)
                }

                Spacer(minLength: 6)

                HStack(spacing: 2) {
                    if model.isSelecting {
                        headerPill(model.allSelected ? "取消全选" : "全选", isActive: model.allSelected) {
                            withAnimation(.snappy(duration: 0.22)) {
                                model.toggleSelectAll()
                            }
                        }
                    } else {
                        filterToggleButton
                    }

                    headerPill(model.isSelecting ? "完成" : "选择", isActive: model.isSelecting) {
                        withAnimation(.snappy(duration: 0.22)) {
                            model.toggleSelecting()
                            if model.isSelecting {
                                showsFilterPanel = false
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, AppDesign.Spacing.lg)
            .padding(.top, AppDesign.Spacing.xs)
            .padding(.bottom, showsFilterPanel && !model.isSelecting ? AppDesign.Spacing.sm : AppDesign.Spacing.md)

            if showsFilterPanel && !model.isSelecting {
                inlineFilterPanel
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditorPalette.dock.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(EditorPalette.hairline)
                .frame(height: 0.5)
        }
        .animation(.snappy(duration: 0.22), value: showsFilterPanel)
    }

    private var filterToggleButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                showsFilterPanel.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: showsFilterPanel ? "xmark" : "line.3.horizontal.decrease")
                    .font(.system(size: 13, weight: .bold))
                Text(showsFilterPanel ? "收起" : "筛选")
                    .appFont(size: 14, weight: .semibold, relativeTo: .subheadline)
            }
            .foregroundStyle(showsFilterPanel ? AppDesign.Palette.accent : AppDesign.Palette.textPrimary.opacity(0.9))
            .padding(.horizontal, 10)
            .frame(height: AppDesign.Layout.minTap)
            .overlay(alignment: .bottom) {
                if showsFilterPanel {
                    Rectangle().fill(AppDesign.Palette.accent).frame(width: 22, height: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
        .accessibilityLabel("浏览与筛选")
        .accessibilityAddTraits(showsFilterPanel ? .isSelected : [])
    }

    /// 内联浏览 / 筛选面板：直角深色条 + 文字下划线选中态，不使用胶囊与毛玻璃。
    private var inlineFilterPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("浏览")
                    .appFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundStyle(AppDesign.Palette.textSecondary)
                    .frame(width: 36, alignment: .leading)
                ForEach(LibraryScope.allCases) { item in
                    filterTabLabel(item.title, isSelected: scope == item) {
                        scopeBinding.wrappedValue = item
                    }
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(scope == item ? .isSelected : [])
                }
                Spacer(minLength: 0)
                Button {
                    Task { await model.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppDesign.Palette.textSecondary)
                        .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel("刷新图库")
            }
            .frame(height: AppDesign.Layout.panelTabHeight)

            Rectangle()
                .fill(EditorPalette.softHairline)
                .frame(height: 0.5)

            HStack(spacing: 0) {
                Text("筛选")
                    .appFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundStyle(AppDesign.Palette.textSecondary)
                    .frame(width: 36, alignment: .leading)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(LibraryFilter.allCases) { filter in
                            filterTabLabel(filter.title, isSelected: model.filter == filter) {
                                filterBinding.wrappedValue = filter
                            }
                            .accessibilityLabel(filter.title)
                            .accessibilityAddTraits(model.filter == filter ? .isSelected : [])
                        }
                    }
                }
            }
            .frame(height: AppDesign.Layout.panelTabHeight)
        }
        .padding(.horizontal, AppDesign.Spacing.lg)
        .background(EditorPalette.panel)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(EditorPalette.hairline)
                .frame(height: 0.5)
        }
    }

    private func filterTabLabel(
        _ title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .appFont(size: 13, weight: isSelected ? .bold : .medium, relativeTo: .subheadline)
                .foregroundStyle(isSelected ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                .padding(.horizontal, 10)
                .frame(height: AppDesign.Layout.panelTabHeight)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Rectangle()
                            .fill(AppDesign.Palette.accent)
                            .frame(width: 18, height: 2)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
    }

    private func headerPill(_ title: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .appFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                .foregroundStyle(isActive ? AppDesign.Palette.accent : AppDesign.Palette.textPrimary.opacity(0.9))
                .padding(.horizontal, 10)
                .frame(height: AppDesign.Layout.minTap)
                .overlay(alignment: .bottom) {
                    if isActive {
                        Rectangle().fill(AppDesign.Palette.accent).frame(width: 22, height: 2)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
    }

    private var gridColumns: [GridItem] {
        let count = effectiveColumnCount
        return Array(repeating: GridItem(.flexible(minimum: 8), spacing: gridSpacing), count: count)
    }

    private func cellSide(width: CGFloat) -> CGFloat {
        let count = CGFloat(effectiveColumnCount)
        return (width - gridSpacing * (count - 1)) / count
    }

    private func cellCornerRadius(width: CGFloat) -> CGFloat {
        // 原生照片 App 的缩略图几乎是直角：仅 1–2pt 的微圆角
        min(2.0, max(1.0, cellSide(width: width) * 0.018))
    }

    private func cellAccessibilityLabel(for asset: PHAsset) -> String {
        if asset.mediaType == .video { return "视频缩略图" }
        if asset.mediaSubtypes.contains(.photoLive) { return "实况照片缩略图" }
        return "照片缩略图"
    }

    private func assetCell(_ asset: PHAsset, cellSide: CGFloat, cornerRadius: CGFloat, showsBadges: Bool) -> some View {
        let isSelected = model.selectedIDs.contains(asset.localIdentifier)
        let checkSize = min(22.0, max(12.0, cellSide * 0.28))
        let checkPadding = min(6.0, max(3.0, cellSide * 0.08))
        return Button {
            if model.isSelecting {
                withAnimation(.snappy(duration: 0.2)) {
                    model.toggleSelection(asset)
                }
                Haptics.selection()
            } else {
                // 点击任意照片、实况照片或视频都先进入预览，需要修改时再从预览页进入编辑
                previewAsset = SelectedAsset(asset: asset)
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                AssetThumbnailView(
                    asset: asset,
                    manager: model.imageManager,
                    showsMediaBadge: !model.isSelecting && showsBadges
                )
                if model.isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: checkSize, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.yellow : Color.white)
                        .shadow(color: .black.opacity(0.55), radius: 3)
                        .padding(checkPadding)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cellAccessibilityLabel(for: asset))
    }

    @ViewBuilder
    private func gridContent(width: CGFloat) -> some View {
        let side = cellSide(width: width)
        let radius = cellCornerRadius(width: width)
        let showsBadges = side >= 62

        if scope == .all {
            LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                ForEach(model.filteredAssets, id: \.localIdentifier) { asset in
                    assetCell(asset, cellSide: side, cornerRadius: radius, showsBadges: showsBadges)
                }
            }
            .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.85), value: effectiveColumnCount)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(model.groupedAssets(for: scope)) { group in
                    Section {
                        LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                            ForEach(group.assets, id: \.localIdentifier) { asset in
                                assetCell(asset, cellSide: side, cornerRadius: radius, showsBadges: showsBadges)
                            }
                        }
                        .padding(.bottom, 14)
                        .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.85), value: effectiveColumnCount)
                    } header: {
                        sectionHeader(group)
                    }
                }
            }
        }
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
            Rectangle().fill(EditorPalette.panel)
        }
    }

    /// 双指捏合连续缩放网格（3–20 列）；缩到 5 列以内时副标题像原生一样切换为日期。
    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchBaseColumns == nil {
                    pinchBaseColumns = effectiveColumnCount
                    lastHapticColumn = effectiveColumnCount
                }
                let base = CGFloat(pinchBaseColumns ?? effectiveColumnCount)
                let scale = max(CGFloat(value.magnification), 0.05)
                let target = Int((base / scale).rounded())
                let clamped = min(maxColumns, max(minColumns, target))
                if clamped != effectiveColumnCount {
                    withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.85)) {
                        columnCount = clamped
                    }
                    if clamped != lastHapticColumn {
                        lastHapticColumn = clamped
                        Haptics.selection()
                    }
                }
            }
            .onEnded { _ in
                pinchBaseColumns = nil
                lastHapticColumn = nil
            }
    }

    private var collageImageAssets: [PHAsset] {
        model.selectedAssets().filter { $0.mediaType == .image }
    }

    private var canCollage: Bool {
        let count = collageImageAssets.count
        return (1...9).contains(count) && CollageTemplate.allCases.contains(where: { $0.supports(count: count) })
    }

    private var selectionBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
            HStack(spacing: 2) {
                Text(model.selectionCount == 0 ? "点按选择项目" : "已选 \(model.selectionCount) 项")
                    .appFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(AppDesign.Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.leading, 16)

                Spacer(minLength: 2)

                Button {
                    let images = collageImageAssets
                    guard !images.isEmpty else { return }
                    Haptics.impact(.light)
                    collageRequest = CollageRequest(assets: images)
                } label: {
                    Label("拼图", systemImage: "square.grid.2x2")
                        .appFont(size: 13, weight: .semibold, relativeTo: .footnote)
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 8)
                        .frame(height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .foregroundStyle(canCollage ? AppDesign.Palette.accent : AppDesign.Palette.textDisabled)
                .disabled(!canCollage)
                .buttonStyle(FlatPressButtonStyle())

                Button {
                    Task { await model.setFavorite(true, for: model.selectedAssets()) }
                } label: {
                    Image(systemName: "heart")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .foregroundStyle(model.selectionCount == 0 ? Color.white.opacity(0.24) : Color.white.opacity(0.85))
                .disabled(model.selectionCount == 0)
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel("收藏")

                Button {
                    Task { await model.setFavorite(false, for: model.selectedAssets()) }
                } label: {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .foregroundStyle(model.selectionCount == 0 ? Color.white.opacity(0.24) : Color.white.opacity(0.85))
                .disabled(model.selectionCount == 0)
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel("取消收藏")

                Button(role: .destructive) {
                    pendingBatchDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .foregroundStyle(model.selectionCount == 0 ? Color.white.opacity(0.24) : Color.red.opacity(0.92))
                .disabled(model.selectionCount == 0)
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel("删除")
                .padding(.trailing, 8)
            }
            .frame(height: 48)
        }
        .background(EditorPalette.dock)
    }

    private var limitedBanner: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(EditorPalette.yellow)
                .frame(width: 2, height: 16)
            Image(systemName: "photo.badge.checkmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(EditorPalette.yellow)
            Text("当前仅可访问你授权的照片")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            Spacer(minLength: 4)
            Button("管理") {
                model.presentLimitedPicker()
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(EditorPalette.yellow)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(EditorPalette.panel)
    }

    private var permissionDenied: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .thin))
                .foregroundStyle(EditorPalette.yellow.opacity(0.85))
            Text("需要相册权限")
                .font(.system(size: 18, weight: .bold))
            Text("请允许 PhotoApple 访问相册，以便浏览和编辑你的照片与视频。")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button("前往系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 190, height: 44)
            .background(EditorPalette.yellow)
            .buttonStyle(.plain)
            .padding(.top, 4)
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
