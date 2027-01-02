@preconcurrency import AVFoundation
@preconcurrency import AVKit
@preconcurrency import Photos
@preconcurrency import PhotosUI
import SwiftUI
import UIKit

nonisolated struct LivePhotoPayload: @unchecked Sendable {
    let photo: PHLivePhoto?
}

/// 图库点击后的全屏预览：照片支持双指/双击缩放，实况照片支持长按或按钮播放，视频使用自绘内联播放控制。
/// 信息、删除确认、错误提示都在同一页面内联展示，不使用 sheet / confirmationDialog / alert。
struct AssetPreviewView: View {
    let asset: PHAsset

    @Environment(\.dismiss) private var dismiss
    @State private var isFavorite: Bool
    @State private var showEditor = false
    @State private var showVideoEditor = false
    @State private var showInfo: Bool
    @State private var showDeleteConfirm = false
    @State private var chromeVisible = true
    @State private var livePlayToken = 0
    @State private var errorMessage: String?
    @State private var isDeleting = false
    @State private var isPreparingShare = false
    @State private var sharePayload: SharePayload?
    @State private var shareTempURL: URL?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    init(asset: PHAsset, showsInfoInitially: Bool = false) {
        self.asset = asset
        _isFavorite = State(initialValue: asset.isFavorite)
        _showInfo = State(initialValue: showsInfoInitially)
    }

    private var isVideo: Bool { asset.mediaType == .video }
    private var isLivePhoto: Bool {
        asset.mediaType == .image && asset.mediaSubtypes.contains(.photoLive)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            mediaLayer

            if chromeVisible {
                chromeLayer
                    .transition(.opacity)
            }

            if showInfo {
                infoOverlay
            }

            if showDeleteConfirm {
                deleteConfirmOverlay
            }

            if let errorMessage {
                errorOverlay(errorMessage)
            }
        }
        .preferredColorScheme(.dark)
        .animation(.snappy(duration: 0.25), value: showInfo)
        .animation(.snappy(duration: 0.25), value: showDeleteConfirm)
        .animation(.snappy(duration: 0.22), value: errorMessage)
        .fullScreenCover(isPresented: $showEditor) {
            PhotoEditorView(asset: asset)
        }
        .fullScreenCover(isPresented: $showVideoEditor) {
            VideoEditorView(asset: asset)
        }
        .sheet(item: $sharePayload, onDismiss: { cleanupShareFile() }) { payload in
            ActivityShareSheet(activityItems: [payload.url])
        }
        .task(id: asset.localIdentifier) {
            refreshFavorite()
        }
        .onChange(of: showEditor) { _, editing in
            if !editing {
                refreshFavorite()
            }
        }
        .onChange(of: showVideoEditor) { _, editing in
            if !editing {
                refreshFavorite()
            }
        }
        .onDisappear {
            if sharePayload == nil {
                cleanupShareFile()
            }
        }
    }

    // MARK: - Media

    @ViewBuilder
    private var mediaLayer: some View {
        if isVideo {
            VideoPreviewContent(asset: asset)
        } else if isLivePhoto {
            LivePhotoPreviewContent(asset: asset, playToken: livePlayToken)
        } else {
            ZoomablePhotoContent(asset: asset) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    chromeVisible.toggle()
                }
            }
        }
    }

    // MARK: - Chrome

    private var chromeLayer: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            if !showInfo, !showDeleteConfirm {
                bottomBar
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 2) {
            flatButton(systemName: "xmark", accessibilityLabel: "关闭") {
                dismiss()
            }
            .accessibilityIdentifier("preview-close")

            Spacer(minLength: 2)

            Text(headerSubtitle)
                .appFont(size: 12.5, weight: .medium, relativeTo: .footnote)
                .foregroundStyle(AppDesign.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .layoutPriority(1)

            Spacer(minLength: 2)

            Button {
                Task { await toggleFavorite() }
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isFavorite ? AppDesign.Palette.accent : AppDesign.Palette.textPrimary.opacity(0.92))
                    .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                    .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle())
            .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")

            Button {
                prepareShare()
            } label: {
                Group {
                    if isPreparingShare {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle())
            .disabled(isPreparingShare || isDeleting)
            .accessibilityLabel(isPreparingShare ? "正在准备分享" : "分享")
            .accessibilityIdentifier("preview-share")

            flatButton(systemName: "info.circle", accessibilityLabel: "查看信息") {
                withAnimation(.snappy(duration: 0.22)) {
                    showDeleteConfirm = false
                    showInfo = true
                    chromeVisible = true
                }
            }
            .accessibilityIdentifier("preview-info")

            flatButton(systemName: "trash", accessibilityLabel: "删除") {
                withAnimation(.snappy(duration: 0.22)) {
                    showInfo = false
                    showDeleteConfirm = true
                    chromeVisible = true
                }
            }
            .accessibilityIdentifier("preview-delete")
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .frame(height: AppDesign.Layout.topBarHeight)
        .background {
            Color.black.opacity(0.92).ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isVideo {
            HStack(spacing: 8) {
                Button {
                    openInfo()
                } label: {
                    Label("信息", systemImage: "info.circle")
                        .appFont(size: 13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.9))
                        .padding(.horizontal, 10)
                        .frame(height: AppDesign.Layout.minTap)
                        .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel("查看信息")
                .accessibilityIdentifier("preview-video-info")

                Button {
                    showInfo = false
                    showDeleteConfirm = false
                    showVideoEditor = true
                } label: {
                    Label("编辑视频", systemImage: "waveform.path.ecg.rectangle")
                        .appFont(size: 15, weight: .bold, relativeTo: .subheadline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: AppDesign.Layout.primaryButtonHeight)
                        .background(AppDesign.Palette.accent)
                        .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle(pressedOpacity: 0.78))
                .accessibilityLabel("编辑视频")
                .accessibilityIdentifier("preview-edit-video")

                flatButton(systemName: "trash", accessibilityLabel: "删除") {
                    requestDelete()
                }
                .accessibilityIdentifier("preview-video-delete")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                EditorPalette.dock.opacity(0.96).ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
            }
        } else {
            HStack(spacing: 8) {
                if isLivePhoto {
                    Button {
                        Haptics.selection()
                        livePlayToken += 1
                    } label: {
                        Label("播放实况", systemImage: "livephoto")
                            .appFont(size: 13.5, weight: .semibold, relativeTo: .footnote)
                            .foregroundStyle(AppDesign.Palette.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: AppDesign.Layout.minTap)
                            .overlay {
                                Rectangle().stroke(AppDesign.Palette.hairlineStrong, lineWidth: 0.7)
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(FlatPressButtonStyle())
                    .accessibilityLabel("播放实况照片")
                }

                Button {
                    showInfo = false
                    showDeleteConfirm = false
                    showEditor = true
                } label: {
                    Label("编辑", systemImage: "slider.horizontal.3")
                        .appFont(size: 15, weight: .bold, relativeTo: .subheadline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: AppDesign.Layout.primaryButtonHeight)
                        .background(AppDesign.Palette.accent)
                        .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle(pressedOpacity: 0.78))
                .accessibilityLabel(isLivePhoto ? "编辑实况照片" : "编辑照片")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background {
                EditorPalette.dock.opacity(0.96).ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
            }
        }
    }

    private func flatButton(
        systemName: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.92))
                .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                .contentShape(.rect)
        }
        .buttonStyle(FlatPressButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }

    private var headerSubtitle: String {
        if let date = asset.creationDate ?? asset.modificationDate {
            return Self.dateFormatter.string(from: date)
        }
        if isLivePhoto { return "实况照片" }
        return isVideo ? "视频" : "照片"
    }

    // MARK: - Inline overlays

    private var infoOverlay: some View {
        VStack {
            Spacer(minLength: 0)
            AssetInfoView(asset: asset) {
                withAnimation(.snappy(duration: 0.25)) {
                    showInfo = false
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .zIndex(3)
    }

    private var deleteConfirmOverlay: some View {
        VStack {
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Image(systemName: "trash")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.red)
                    Text("删除这\(isVideo ? "段视频" : (isLivePhoto ? "张实况照片" : "张照片"))？")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text("将从系统相册中永久删除，无法撤销。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 18)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

                Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)

                HStack(spacing: 0) {
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            showDeleteConfirm = false
                        }
                    } label: {
                        Text("取消")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.86))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("取消删除")

                    Rectangle().fill(EditorPalette.hairline).frame(width: 0.5, height: 48)

                    Button {
                        deleteAsset()
                    } label: {
                        Text("删除\(isVideo ? "视频" : "照片")")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeleting)
                    .accessibilityLabel("确认删除")
                }
            }
            .background(EditorPalette.panel)
            .overlay {
                Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .zIndex(4)
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack {
            EditorNoticeBanner(
                text: message,
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                actionTitle: "知道了"
            ) {
                errorMessage = nil
            }
            .padding(.horizontal, 14)
            .padding(.top, 62)
            Spacer(minLength: 0)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .zIndex(5)
    }

    // MARK: - Actions

    private func openInfo() {
        withAnimation(.snappy(duration: 0.25)) {
            showDeleteConfirm = false
            showInfo = true
            chromeVisible = true
        }
    }

    private func requestDelete() {
        withAnimation(.snappy(duration: 0.25)) {
            showInfo = false
            showDeleteConfirm = true
            chromeVisible = true
        }
    }

    private func prepareShare() {
        guard !isPreparingShare, !isDeleting else { return }
        isPreparingShare = true
        errorMessage = nil
        withAnimation(.snappy(duration: 0.22)) {
            showInfo = false
            showDeleteConfirm = false
            chromeVisible = true
        }
        let box = PhotoAssetBox(asset: asset)
        Task {
            defer { isPreparingShare = false }
            do {
                let url = try await AssetSharePreparer.prepare(assetBox: box)
                cleanupShareFile()
                shareTempURL = url
                sharePayload = SharePayload(url: url)
            } catch {
                if let localized = error as? LocalizedError, let description = localized.errorDescription {
                    errorMessage = "分享失败：\(description)"
                } else {
                    errorMessage = "分享失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func cleanupShareFile() {
        if let url = shareTempURL {
            try? FileManager.default.removeItem(at: url)
        }
        shareTempURL = nil
        if sharePayload != nil {
            sharePayload = nil
        }
    }

    private func refreshFavorite() {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: [asset.localIdentifier], options: nil)
        if let fresh = result.firstObject {
            isFavorite = fresh.isFavorite
        }
    }

    private func toggleFavorite() async {
        let newValue = !isFavorite
        let box = PhotoAssetBox(asset: asset)
        do {
            try await PhotoLibraryWriter.setFavorite(newValue, assetBox: box)
            isFavorite = newValue
            Haptics.selection()
        } catch {
            errorMessage = "收藏操作失败：\(error.localizedDescription)"
        }
    }

    private func deleteAsset() {
        guard !isDeleting else { return }
        isDeleting = true
        let box = PhotoAssetBox(asset: asset)
        Task {
            defer { isDeleting = false }
            do {
                try await PhotoLibraryWriter.delete(assetBox: box)
                dismiss()
            } catch {
                showDeleteConfirm = false
                errorMessage = "删除失败：\(error.localizedDescription)"
            }
        }
    }
}

private struct SharePayload: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Zoomable still photo

private struct ZoomablePhotoContent: View {
    let asset: PHAsset
    let onSingleTap: () -> Void

    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var didFail = false
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .highPriorityGesture(
                            TapGesture(count: 2).onEnded {
                                toggleZoom()
                            }
                        )
                        .onTapGesture {
                            onSingleTap()
                        }
                        .simultaneousGesture(magnificationGesture(containerSize: proxy.size))
                        .simultaneousGesture(dragGesture(containerSize: proxy.size))
                } else if isLoading {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                } else if didFail {
                    ContentUnavailableView(
                        "无法载入照片",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("请检查相册访问权限后重试")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .ignoresSafeArea()
        .task(id: asset.localIdentifier) {
            await loadImage()
        }
    }

    private func toggleZoom() {
        Haptics.selection()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            if scale > 1.04 {
                scale = 1
                baseScale = 1
                offset = .zero
                baseOffset = .zero
            } else {
                scale = 2.5
                baseScale = 2.5
                offset = .zero
                baseOffset = .zero
            }
        }
    }

    private func magnificationGesture(containerSize: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(baseScale * value, 1), 6)
                offset = clamped(offset, containerSize: containerSize, scale: scale)
            }
            .onEnded { _ in
                if scale <= 1.02 {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        scale = 1
                        baseScale = 1
                        offset = .zero
                        baseOffset = .zero
                    }
                } else {
                    baseScale = scale
                    offset = clamped(offset, containerSize: containerSize, scale: scale)
                    baseOffset = offset
                }
            }
    }

    private func dragGesture(containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard scale > 1.01 else { return }
                let proposed = CGSize(
                    width: baseOffset.width + value.translation.width,
                    height: baseOffset.height + value.translation.height
                )
                offset = clamped(proposed, containerSize: containerSize, scale: scale)
            }
            .onEnded { _ in
                guard scale > 1.01 else {
                    offset = .zero
                    baseOffset = .zero
                    return
                }
                baseOffset = offset
            }
    }

    private func clamped(_ proposed: CGSize, containerSize: CGSize, scale: CGFloat) -> CGSize {
        let maxX = max(0, containerSize.width * (scale - 1) / 2)
        let maxY = max(0, containerSize.height * (scale - 1) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func loadImage() async {
        guard image == nil else { return }
        isLoading = true
        didFail = false

        let target = CGSize(width: 2400, height: 2400)
        let payload: ImagePayload = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .exact
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.isSynchronous = false
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: target,
                contentMode: .aspectFit,
                options: options
            ) { loaded, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    continuation.resume(returning: ImagePayload(image: nil))
                    return
                }
                if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
                    return
                }
                continuation.resume(returning: ImagePayload(image: loaded))
            }
        }

        if let loaded = payload.image {
            image = loaded.normalizedUp()
        } else {
            didFail = true
        }
        isLoading = false
    }
}

// MARK: - Live photo

private struct LivePhotoPreviewContent: View {
    let asset: PHAsset
    let playToken: Int

    @State private var livePhoto: PHLivePhoto?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color.black
            if let livePhoto {
                LivePhotoRepresentable(livePhoto: livePhoto, playToken: playToken)
                    .ignoresSafeArea()
            } else if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else {
                ContentUnavailableView(
                    "无法载入实况照片",
                    systemImage: "livephoto",
                    description: Text("请在系统相册中确认该实况照片资源完整后重试")
                )
            }
        }
        .task(id: asset.localIdentifier) {
            await loadLivePhoto()
        }
    }

    private func loadLivePhoto() async {
        guard livePhoto == nil else { return }
        isLoading = true

        let target = CGSize(width: 1800, height: 1800)
        let payload: LivePhotoPayload = await withCheckedContinuation { continuation in
            let options = PHLivePhotoRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.version = .current
            PHImageManager.default().requestLivePhoto(
                for: asset,
                targetSize: target,
                contentMode: .aspectFit,
                options: options
            ) { photo, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    continuation.resume(returning: LivePhotoPayload(photo: nil))
                    return
                }
                if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
                    return
                }
                continuation.resume(returning: LivePhotoPayload(photo: photo))
            }
        }

        livePhoto = payload.photo
        isLoading = false
    }
}

private struct LivePhotoRepresentable: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    let playToken: Int

    final class Coordinator {
        var lastPlayToken: Int = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.isMuted = false
        view.livePhoto = livePhoto
        view.addGestureRecognizer(view.playbackGestureRecognizer)
        context.coordinator.lastPlayToken = playToken
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        if uiView.livePhoto !== livePhoto {
            uiView.livePhoto = livePhoto
        }
        if context.coordinator.lastPlayToken != playToken {
            context.coordinator.lastPlayToken = playToken
            if playToken > 0 {
                uiView.startPlayback(with: .full)
            }
        }
    }
}

// MARK: - Video

private struct VideoPreviewContent: View {
    let asset: PHAsset

    @State private var player: AVPlayer?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var duration: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                PlayerLayerView(player: player)
                    .ignoresSafeArea()

                // 轻触画面任意空白处即可暂停 / 继续，不依赖系统播放器控制层。
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { togglePlayback() }

                if !isPlaying {
                    Button(action: togglePlayback) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(Color.black.opacity(0.56), in: Circle())
                            .overlay {
                                Circle().stroke(Color.white.opacity(0.16), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放视频")
                }

                playbackBar(player: player)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 72)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else {
                ContentUnavailableView(
                    "无法播放视频",
                    systemImage: "video.slash",
                    description: Text(errorMessage ?? "无法读取视频资源")
                )
            }
        }
        .task(id: asset.localIdentifier) {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { break }
                tick()
            }
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func playbackBar(player: AVPlayer) -> some View {
        HStack(spacing: 8) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.10))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "暂停视频" : "播放视频")
            .accessibilityIdentifier("preview-video-toggle")

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let progress = duration > 0 ? min(max(currentTime / duration, 0), 1) : 0
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.24))
                        .frame(height: 2)
                    Rectangle()
                        .fill(EditorPalette.yellow)
                        .frame(width: width * progress, height: 2)
                    Rectangle()
                        .fill(EditorPalette.yellow)
                        .frame(width: 8, height: 8)
                        .offset(x: max(0, min(width * progress - 4, width - 8)))
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isScrubbing = true
                            let ratio = min(max(value.location.x / width, 0), 1)
                            let target = ratio * max(duration, 0.01)
                            currentTime = target
                            player.seek(
                                to: CMTime(seconds: target, preferredTimescale: 600),
                                toleranceBefore: .zero,
                                toleranceAfter: .zero
                            )
                        }
                        .onEnded { _ in
                            isScrubbing = false
                            if isPlaying { player.play() }
                        }
                )
            }
            .frame(height: 32)

            Text("\(Self.timeText(currentTime)) / \(Self.timeText(duration))")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.78))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.74))
        .overlay {
            Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 0.5)
        }
    }

    private func togglePlayback() {
        guard let player else { return }
        Haptics.selection()
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            guard duration > 0.05 else { return }
            if currentTime >= duration - 0.08 {
                currentTime = 0
                player.seek(
                    to: .zero,
                    toleranceBefore: .zero,
                    toleranceAfter: .zero
                )
            }
            player.play()
            isPlaying = true
        }
    }

    private func tick() {
        // 只在播放中推进进度：播放结束后保持停在片尾，避免暂停后回读播放器时间把进度拨回 0。
        guard let player, !isScrubbing, isPlaying else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        if duration > 0.05, seconds >= duration - 0.04 {
            player.pause()
            isPlaying = false
            currentTime = duration
        } else {
            currentTime = min(max(seconds, 0), max(duration, 0.01))
        }
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func load() async {
        guard player == nil else { return }
        isLoading = true
        errorMessage = nil
        duration = max(asset.duration, 0.01)

        let box: AVAssetBox = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: avAsset))
            }
        }

        guard let avAsset = box.asset else {
            errorMessage = "无法读取视频资源"
            isLoading = false
            return
        }

        // PHAsset.duration 在刚写入相册的视频上可能为 0，直接使用会立刻判定“播放结束”。
        // 从实际 AVAsset 读取时长，拿不到时才回退到相册元数据。
        let loadedDuration = try? await avAsset.load(.duration)
        let loadedSeconds = loadedDuration?.seconds ?? 0
        if loadedSeconds.isFinite, loadedSeconds > 0.05 {
            duration = loadedSeconds
        } else {
            duration = max(asset.duration, 0.01)
        }

        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: avAsset))
        player = newPlayer
        isLoading = false
        newPlayer.play()
        isPlaying = true
    }
}