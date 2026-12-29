@preconcurrency import AVFoundation
import Foundation
@preconcurrency import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated enum AssetShareError: LocalizedError, Equatable, Sendable {
    case loadFailed
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .loadFailed:
            return "无法读取相册资源"
        case .exportFailed(let reason):
            return "无法准备分享文件：\(reason)"
        }
    }
}

/// 只在回调首次到达时恢复 continuation，避免 Photos 的 degraded / cancel 多次回调触发重复 resume。
nonisolated final class ContinuationOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

private nonisolated struct PhotoSharePayload: Sendable {
    let data: Data?
    let uti: String?
}

/// 把相册里的照片 / 实况照片 / 视频准备成可交给系统分享面板的本地临时文件。
/// 优先原样拷贝原始编码与画质，不经过二次压缩；视频无法直接读取时再重新封装或导出。
enum AssetSharePreparer {
    static func prepare(assetBox: PhotoAssetBox) async throws -> URL {
        let asset = assetBox.asset
        if asset.mediaType == .video {
            return try await prepareVideo(asset: asset)
        }
        return try await preparePhoto(asset: asset)
    }

    // MARK: - Photo / Live Photo

    private static func preparePhoto(asset: PHAsset) async throws -> URL {
        let payload: PhotoSharePayload = await withCheckedContinuation { continuation in
            let once = ContinuationOnce(continuation)
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { @Sendable data, uti, _, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if isDegraded { return }
                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                if cancelled || data == nil {
                    once.resume(PhotoSharePayload(data: nil, uti: nil))
                } else {
                    once.resume(PhotoSharePayload(data: data, uti: uti))
                }
            }
        }

        guard let data = payload.data, !data.isEmpty else {
            throw AssetShareError.loadFailed
        }
        let ext = payload.uti.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
        let url = tempURL(ext: ext)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Video

    private static func prepareVideo(asset: PHAsset) async throws -> URL {
        let box: AVAssetBox = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: avAsset))
            }
        }
        guard let avAsset = box.asset else {
            throw AssetShareError.loadFailed
        }

        // 系统已把当前版本渲染成可读文件时，直接拷贝原文件，速度最快也最保真。
        if let urlAsset = avAsset as? AVURLAsset {
            let source = urlAsset.url
            if FileManager.default.isReadableFile(atPath: source.path) {
                let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
                let destination = tempURL(ext: ext)
                try? FileManager.default.removeItem(at: destination)
                if (try? FileManager.default.copyItem(at: source, to: destination)) != nil {
                    return destination
                }
            }
        }

        // 慢动作、已剪辑或 iCloud 组合资源：先尝试无损 passthrough 封装成 mov。
        if let passthrough = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetPassthrough) {
            let destination = tempURL(ext: "mov")
            try? FileManager.default.removeItem(at: destination)
            do {
                try await passthrough.export(to: destination, as: .mov)
                return destination
            } catch {
                try? FileManager.default.removeItem(at: destination)
            }
        }

        // 最后的兜底：以最高质量重编码为 mp4。
        guard let fallback = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetHighestQuality) else {
            throw AssetShareError.exportFailed("无法创建导出会话")
        }
        let destination = tempURL(ext: "mp4")
        try? FileManager.default.removeItem(at: destination)
        do {
            try await fallback.export(to: destination, as: .mp4)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw AssetShareError.exportFailed(error.localizedDescription)
        }
    }

    private static func tempURL(ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoApple-Share-\(UUID().uuidString).\(ext)")
    }
}

/// 系统分享面板容器：仅承载 iOS 原生活动列表，不自定义应用内弹窗。
struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}