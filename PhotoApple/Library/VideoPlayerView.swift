@preconcurrency import AVFoundation
@preconcurrency import AVKit
@preconcurrency import Photos
import SwiftUI

nonisolated struct AVAssetBox: @unchecked Sendable {
    let asset: AVAsset?
}

/// 视频播放页：AVKit 播放系统相册视频，支持收藏切换。
struct VideoPlayerView: View {
    let asset: PHAsset

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isFavorite: Bool

    init(asset: PHAsset) {
        self.asset = asset
        _isFavorite = State(initialValue: asset.isFavorite)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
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

                if player != nil {
                    VStack {
                        HStack(spacing: 8) {
                            Label(Self.durationText(asset.duration), systemImage: "clock")
                            Text("·")
                            Text("\(asset.pixelWidth)×\(asset.pixelHeight)")
                        }
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.78))
                        .overlay {
                            Rectangle().stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                        }
                        .padding(.top, 8)

                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
            .navigationTitle("视频")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        toggleFavorite()
                    } label: {
                        Image(systemName: isFavorite ? "heart.fill" : "heart")
                            .foregroundStyle(isFavorite ? Color.yellow : Color.white)
                    }
                    .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")
                }
            }
            .task { await load() }
            .onDisappear { player?.pause() }
        }
        .preferredColorScheme(.dark)
    }

    private func load() async {
        guard player == nil else { return }
        isLoading = true
        defer { isLoading = false }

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
            return
        }
        let item = AVPlayerItem(asset: avAsset)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        newPlayer.play()
    }

    private func toggleFavorite() {
        let newValue = !isFavorite
        let box = PhotoAssetBox(asset: asset)
        Task {
            do {
                try await PhotoLibraryWriter.setFavorite(newValue, assetBox: box)
                isFavorite = newValue
            } catch {
                errorMessage = "收藏操作失败：\(error.localizedDescription)"
            }
        }
    }

    private static func durationText(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}