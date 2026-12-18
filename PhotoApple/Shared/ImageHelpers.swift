@preconcurrency import Photos
import UIKit

/// 用于在并发回调之间传递 UIImage 的容器。
nonisolated struct ImagePayload: @unchecked Sendable {
    let image: UIImage?
}

/// 用于跨并发边界传递 PHAsset（只读引用）。
nonisolated struct PhotoAssetBox: @unchecked Sendable {
    let asset: PHAsset
}

extension UIImage {
    /// 将任意方向的图片归一化为 `.up`，保证 Core Image 处理时像素方向正确。
    func normalizedUp() -> UIImage {
        if imageOrientation == .up, cgImage != nil {
            return self
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}