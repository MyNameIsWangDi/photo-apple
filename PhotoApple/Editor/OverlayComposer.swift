import CoreGraphics
import Foundation
import UIKit

/// 把文字/贴纸叠加层绘制到导出图像上；预览层由 SwiftUI 按同一归一化坐标实时绘制。
enum OverlayComposer {
    static func render(_ image: UIImage, overlays: [TextOverlay]) -> UIImage {
        let visible = overlays.filter { !$0.isBlank }
        guard !visible.isEmpty else { return image }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        return UIGraphicsImageRenderer(size: image.size, format: format).image { rendererContext in
            let cg = rendererContext.cgContext
            image.draw(in: CGRect(origin: .zero, size: image.size))
            for overlay in visible {
                draw(overlay, in: cg, canvasSize: image.size)
            }
        }
    }

    static func draw(_ overlay: TextOverlay, in cg: CGContext, canvasSize: CGSize) {
        let clamped = overlay.clamped()
        let shortSide = min(canvasSize.width, canvasSize.height)
        guard shortSide > 1 else { return }
        let fontSize = max(11, shortSide * CGFloat(clamped.fontSize) * (clamped.isSticker ? 1.12 : 1.0))
        let font = clamped.fontStyle.font(size: fontSize, weight: clamped.isSticker ? .regular : .bold)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = fontSize * 0.12

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: clamped.color.uiColor,
            .paragraphStyle: paragraph
        ]
        if !clamped.hasBackground {
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.42)
            shadow.shadowBlurRadius = fontSize * 0.14
            shadow.shadowOffset = CGSize(width: 0, height: fontSize * 0.04)
            attributes[.shadow] = shadow
        }

        let attributed = NSAttributedString(string: clamped.text, attributes: attributes)
        let maxWidth = max(24, canvasSize.width * 0.86)
        let textOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let bounds = attributed.boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: textOptions,
            context: nil
        )
        let padding = fontSize * 0.42
        let contentWidth = min(maxWidth, ceil(bounds.width))
        let contentHeight = ceil(bounds.height) + 2
        let boxSize: CGSize
        if clamped.hasBackground {
            boxSize = CGSize(
                width: min(canvasSize.width * 0.94, contentWidth + padding * 2),
                height: contentHeight + padding * 1.3
            )
        } else {
            boxSize = CGSize(width: contentWidth + padding, height: contentHeight + padding * 0.6)
        }

        let center = CGPoint(
            x: CGFloat(clamped.position.x) * canvasSize.width,
            y: CGFloat(clamped.position.y) * canvasSize.height
        )

        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.rotate(by: CGFloat(clamped.rotationDegrees * .pi / 180))

        let boxRect = CGRect(
            x: -boxSize.width / 2,
            y: -boxSize.height / 2,
            width: boxSize.width,
            height: boxSize.height
        )
        if clamped.hasBackground {
            let radius = min(boxRect.height / 2, fontSize * 0.44)
            let path = UIBezierPath(roundedRect: boxRect, cornerRadius: radius)
            UIColor.black.withAlphaComponent(0.60).setFill()
            path.fill()
        }

        let drawRect = CGRect(
            x: -contentWidth / 2,
            y: -contentHeight / 2,
            width: contentWidth,
            height: contentHeight
        )
        attributed.draw(with: drawRect, options: textOptions, context: nil)
        cg.restoreGState()
    }
}