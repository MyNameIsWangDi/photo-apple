import CoreImage
import CoreGraphics
import Foundation

/// 透视校正参数：垂直 / 水平两个方向独立校正，取负值时校正相反方向。
nonisolated struct PerspectiveSettings: Codable, Equatable, Sendable {
    /// 垂直透视，-1...1；正值校正「上窄下宽」，负值校正「上宽下窄」。
    var vertical: Double = 0
    /// 水平透视，-1...1；正值校正「左窄右宽」，负值校正「左宽右窄」。
    var horizontal: Double = 0

    var isEnabled: Bool {
        abs(vertical) > 0.001 || abs(horizontal) > 0.001
    }

    var isIdentity: Bool { !isEnabled }

    func sanitized() -> PerspectiveSettings {
        PerspectiveSettings(
            vertical: min(max(vertical, -1), 1),
            horizontal: min(max(horizontal, -1), 1)
        )
    }
}

/// 把透视参数换算成 Core Image 四角坐标，并把校正结果尺寸对齐回输入画幅。
nonisolated enum PerspectiveGeometry {
    /// 最大内缩比例（相对短边），避免极端参数把四角拉到一点。
    static let maxInset = 0.18

    /// 返回 Core Image 坐标系（原点左下）中的四角点。
    static func corners(
        settings: PerspectiveSettings,
        in extent: CGRect
    ) -> (topLeft: CGPoint, topRight: CGPoint, bottomLeft: CGPoint, bottomRight: CGPoint) {
        let clean = settings.sanitized()
        let vertical = clean.vertical
        let horizontal = clean.horizontal

        let topInset = max(vertical, 0) * maxInset
        let bottomInset = max(-vertical, 0) * maxInset
        let leftInset = max(horizontal, 0) * maxInset
        let rightInset = max(-horizontal, 0) * maxInset

        func point(nx: Double, nyFromTop: Double) -> CGPoint {
            CGPoint(
                x: extent.minX + CGFloat(nx) * extent.width,
                y: extent.maxY - CGFloat(nyFromTop) * extent.height
            )
        }

        return (
            topLeft: point(nx: topInset, nyFromTop: leftInset),
            topRight: point(nx: 1 - topInset, nyFromTop: rightInset),
            bottomLeft: point(nx: bottomInset, nyFromTop: 1 - leftInset),
            bottomRight: point(nx: 1 - bottomInset, nyFromTop: 1 - rightInset)
        )
    }

    /// 应用透视校正，输出与输入同尺寸、同原点的图像。
    static func corrected(_ image: CIImage, settings: PerspectiveSettings) -> CIImage {
        guard settings.isEnabled else { return image }
        let extent = image.extent
        guard extent.width > 1, extent.height > 1 else { return image }
        let corners = corners(settings: settings, in: extent)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgPoint: corners.topLeft), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: corners.topRight), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: corners.bottomLeft), forKey: "inputBottomLeft")
        filter.setValue(CIVector(cgPoint: corners.bottomRight), forKey: "inputBottomRight")
        guard let output = filter.outputImage else { return image }
        let outputExtent = output.extent
        guard outputExtent.width > 1, outputExtent.height > 1 else { return image }

        let scaleX = extent.width / outputExtent.width
        let scaleY = extent.height / outputExtent.height
        let scaled = output
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .transformed(by: CGAffineTransform(
                translationX: extent.minX - outputExtent.minX * scaleX,
                y: extent.minY - outputExtent.minY * scaleY
            ))
        return scaled.cropped(to: extent)
    }
}
