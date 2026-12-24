@preconcurrency import AVFoundation
@preconcurrency import AVKit
@preconcurrency import Photos
@preconcurrency import PhotosUI
import SwiftUI
import UIKit

nonisolated struct LivePhotoPayload: @unchecked Sendable {
    let photo: PHLivePhoto?
}

/// 图库点击后的全屏预览：照片支持双指/双击缩放，实况照片支持长按或按钮播放，视频使用 AVKit 预览。
struct AssetPreviewView: View {
    let asset: PHAsset

    @Environment(\.dismiss) private var dismiss
    @State private var isFavorite: Bool
    @State private var showEditor = false
    @State private var showInfo = false
    @State private var showDeleteConfirm = false
    @State private var chromeVisible = true
    @State private var livePlayToken = 0
    @State private var errorMessage: String?
    @State private var isDeleting = false

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    init(asset: PHAsset) {
        self.asset = asset
        _isFavorite = State(initialValue: asset.isFavorite)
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
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showEditor) {
            PhotoEditorView(asset: asset)
        }
        .sheet(isPresented: $showInfo) {
            AssetInfoView(asset: asset)
        }
        .confirmationDialog("删除", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除\(isVideo ? "视频" : "照片")", role: .destructive) {
                deleteAsset()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将从系统相册中永久删除，无法撤销。")
        }
        .alert("提示", isPresented: errorBinding) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .task(id: asset.localIdentifier) {
            refreshFavorite()
        }
        .onChange(of: showEditor) { _, editing in
            if !editing {
                refreshFavorite()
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
            if !isVideo {
                bottomBar
                    .padding(.bottom, 14)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleButton(systemName: "xmark", accessibilityLabel: "关闭") {
                dismiss()
            }

            Spacer(minLength: 4)

            Text(headerSubtitle)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .glassEffect(.regular, in: .capsule)

            Spacer(minLength: 4)

            Button {
                Task { await toggleFavorite() }
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isFavorite ? Color.yellow : Color.white)
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")

            Menu {
                Button {
                    showInfo = true
                } label: {
                    Label("查看信息", systemImage: "info.circle")
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .contentShape(Circle())
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("更多操作")
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if isLivePhoto {
                Button {
                    Haptics.selection()
                    livePlayToken += 1
                } label: {
                    Label("播放实况", systemImage: "livephoto")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("播放实况照片")
            }

            Button {
                showEditor = true
            } label: {
                Label("编辑", systemImage: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .frame(height: 48)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(.yellow).interactive(), in: .capsule)
            .accessibilityLabel(isLivePhoto ? "编辑实况照片" : "编辑照片")
        }
    }

    private func circleButton(
        systemName: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(accessibilityLabel)
    }

    private var headerSubtitle: String {
        if let date = asset.creationDate ?? asset.modificationDate {
            return Self.dateFormatter.string(from: date)
        }
        if isLivePhoto { return "实况照片" }
        return isVideo ? "视频" : "照片"
    }

    // MARK: - Actions

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { newValue in
                if !newValue { errorMessage = nil }
            }
        )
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
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: box.asset).isFavorite = newValue
            }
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
                try await PHPhotoLibrary.shared().performChanges {
                    let targets: [PHAsset] = [box.asset]
                    PHAssetChangeRequest.deleteAssets(targets as NSArray)
                }
                dismiss()
            } catch {
                errorMessage = "删除失败：\(error.localizedDescription)"
            }
        }
    }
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

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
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
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func load() async {
        guard player == nil else { return }
        isLoading = true
        errorMessage = nil

        let box: AVAssetBox = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: avAsset))
            }
        }

        guard let avAsset = box.asset else {
            errorMessage = "无法读取视频资源"
            isLoading = false
            return
        }

        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: avAsset))
        player = newPlayer
        isLoading = false
        newPlayer.play()
    }
}