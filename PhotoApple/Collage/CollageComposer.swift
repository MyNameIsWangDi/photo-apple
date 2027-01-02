import CoreGraphics
import Foundation
import UIKit

/// 将多张图片按模板合成为固定画幅的拼图，直接输出 UIImage 供预览与保存。
/// 纯离屏绘制、不访问共享可变状态，可在后台线程执行。
nonisolated enum CollageComposer {
    /// DateFormatter 不是 Sendable，按需创建，避免成为非隔离类型的共享静态状态。
    private static func issueDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }

    static func render(
        template: CollageTemplate,
        images: [UIImage],
        targetWidth: CGFloat = 1200,
        date: Date = Date(),
        style: CollageStyle = CollageStyle()
    ) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let style = style.clamped()
        let width = max(480, targetWidth)
        let canvasSize = CGSize(width: width, height: (width / template.canvasAspect).rounded())
        let slots = template.slots(count: images.count, gapScale: CGFloat(style.gapScale)).map { normalized in
            CGRect(
                x: normalized.minX * canvasSize.width,
                y: normalized.minY * canvasSize.height,
                width: normalized.width * canvasSize.width,
                height: normalized.height * canvasSize.height
            )
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let side = min(canvasSize.width, canvasSize.height)
            style.backgroundColor(for: template).setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))

            switch template {
            case .magazine:
                drawMagazineChrome(in: cg, size: canvasSize, side: side, template: template, date: date)
            case .filmstrip:
                drawFilmChrome(in: cg, size: canvasSize, side: side, template: template)
            case .grid4, .hero, .polaroid:
                break
            }

            for (index, slot) in slots.enumerated() where index < images.count {
                // 调用方（CollageModel）已在主线程完成方向归一化，这里直接取用避免重复栅格化。
                let image = images[index]
                switch template {
                case .polaroid:
                    drawPolaroidCard(
                        image: image,
                        slot: slot,
                        index: index,
                        side: side,
                        template: template,
                        cornerScale: CGFloat(style.cornerScale),
                        cg: cg
                    )
                default:
                    drawPhoto(
                        image,
                        in: slot,
                        template: template,
                        side: side,
                        cornerScale: CGFloat(style.cornerScale),
                        cg: cg
                    )
                }
            }
        }
    }

    // MARK: - Photos

    private static func drawPhoto(
        _ image: UIImage,
        in rect: CGRect,
        template: CollageTemplate,
        side: CGFloat,
        cornerScale: CGFloat,
        cg: CGContext
    ) {
        let slot = rect.insetBy(dx: 1, dy: 1)
        let radius = min(side * template.cornerRadius * max(0, cornerScale), min(slot.width, slot.height) * 0.5)
        let path = UIBezierPath(roundedRect: slot, cornerRadius: radius)
        cg.saveGState()
        path.addClip()
        drawAspectFill(image, in: slot)
        cg.restoreGState()

        if template.showsFrameBorder {
            UIColor.black.withAlphaComponent(0.14).setStroke()
            path.lineWidth = max(1, side * 0.0025)
            path.stroke()
        }
    }

    private static func drawAspectFill(_ image: UIImage, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let imageAspect = imageSize.width / imageSize.height
        let rectAspect = rect.width / rect.height
        let drawRect: CGRect
        if imageAspect > rectAspect {
            let width = rect.height * imageAspect
            drawRect = CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: rect.height)
        } else {
            let height = rect.width / imageAspect
            drawRect = CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
        }
        image.draw(in: drawRect)
    }

    // MARK: - Polaroid

    private static func drawPolaroidCard(
        image: UIImage,
        slot: CGRect,
        index: Int,
        side: CGFloat,
        template: CollageTemplate,
        cornerScale: CGFloat,
        cg: CGContext
    ) {
        let center = CGPoint(x: slot.midX, y: slot.midY)
        let localCard = slot.offsetBy(dx: -center.x, dy: -center.y)
        let inset = slot.width * 0.068
        let captionHeight = slot.height * 0.165
        let photoRect = CGRect(
            x: localCard.minX + inset,
            y: localCard.minY + inset,
            width: localCard.width - inset * 2,
            height: localCard.height - inset * 2 - captionHeight
        )
        let tilt = CGFloat(index % 3 == 0 ? -1 : 1) * (0.014 + CGFloat(index % 4) * 0.006)

        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.rotate(by: tilt)

        let cardRadius = min(slot.width * 0.022 * max(0, cornerScale), min(slot.width, slot.height) * 0.5)
        let cardPath = UIBezierPath(roundedRect: localCard, cornerRadius: cardRadius)
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: side * 0.009),
            blur: side * 0.022,
            color: UIColor.black.withAlphaComponent(0.30).cgColor
        )
        UIColor(white: 0.992, alpha: 1).setFill()
        cardPath.fill()
        cg.restoreGState()

        let photoRadius = min(slot.width * 0.008 * max(0, cornerScale), min(photoRect.width, photoRect.height) * 0.5)
        let photoPath = UIBezierPath(roundedRect: photoRect, cornerRadius: photoRadius)
        cg.saveGState()
        photoPath.addClip()
        drawAspectFill(image, in: photoRect)
        cg.restoreGState()

        cg.setStrokeColor(UIColor.black.withAlphaComponent(0.10).cgColor)
        cg.setLineWidth(max(1, side * 0.002))
        cg.stroke(photoRect)

        let caption = "PHOTOAPPLE · \(String(format: "%02d", index + 1))"
        let font = UIFont.systemFont(ofSize: max(8, slot.width * 0.056), weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributed = NSAttributedString(string: caption, attributes: [
            .font: font,
            .foregroundColor: UIColor(red: 0.26, green: 0.24, blue: 0.22, alpha: 1),
            .kern: 1.6,
            .paragraphStyle: paragraph
        ])
        let textHeight = ceil(font.lineHeight)
        let captionY = photoRect.maxY + (localCard.maxY - photoRect.maxY - textHeight) / 2 - 1
        attributed.draw(
            with: CGRect(x: localCard.minX + inset, y: captionY, width: localCard.width - inset * 2, height: textHeight + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        cg.restoreGState()
    }

    // MARK: - Magazine chrome

    private static func drawMagazineChrome(
        in cg: CGContext,
        size: CGSize,
        side: CGFloat,
        template: CollageTemplate,
        date: Date
    ) {
        let color = template.contentColor
        let secondary = color.withAlphaComponent(0.58)
        let left = side * 0.055

        // Masthead
        let titleFont = serifFont(size: max(14, side * 0.072), weight: .heavy)
        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.alignment = .left
        let title = NSAttributedString(string: template.layoutTitle, attributes: [
            .font: titleFont,
            .foregroundColor: color,
            .kern: 2.4,
            .paragraphStyle: titleParagraph
        ])
        let titleRect = CGRect(
            x: left,
            y: side * 0.032,
            width: size.width * 0.68,
            height: ceil(titleFont.lineHeight) + 4
        )
        title.draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

        let subFont = UIFont.systemFont(ofSize: max(7, side * 0.022), weight: .semibold)
        let subParagraph = NSMutableParagraphStyle()
        subParagraph.alignment = .left
        let sub = NSAttributedString(string: "DAILY EDITION", attributes: [
            .font: subFont,
            .foregroundColor: UIColor(red: 0.70, green: 0.17, blue: 0.12, alpha: 1),
            .kern: 2.6,
            .paragraphStyle: subParagraph
        ])
        sub.draw(
            with: CGRect(x: left, y: titleRect.maxY - side * 0.004, width: size.width * 0.5, height: ceil(subFont.lineHeight) + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        // Issue date, right aligned
        let issueFont = UIFont.systemFont(ofSize: max(7, side * 0.022), weight: .semibold)
        let issueParagraph = NSMutableParagraphStyle()
        issueParagraph.alignment = .right
        let issue = NSAttributedString(string: issueDateString(date), attributes: [
            .font: issueFont,
            .foregroundColor: secondary,
            .kern: 1.8,
            .paragraphStyle: issueParagraph
        ])
        issue.draw(
            with: CGRect(x: size.width * 0.55, y: side * 0.04, width: size.width * 0.40, height: ceil(issueFont.lineHeight) + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        // Header rule
        cg.setStrokeColor(color.withAlphaComponent(0.35).cgColor)
        cg.setLineWidth(max(1, side * 0.0025))
        cg.move(to: CGPoint(x: left, y: size.height * 0.138))
        cg.addLine(to: CGPoint(x: size.width - left, y: size.height * 0.138))
        cg.strokePath()

        // Footer rule
        cg.setStrokeColor(color.withAlphaComponent(0.25).cgColor)
        cg.move(to: CGPoint(x: left, y: size.height * 0.948))
        cg.addLine(to: CGPoint(x: size.width - left, y: size.height * 0.948))
        cg.strokePath()

        let footerFont = UIFont.systemFont(ofSize: max(6, side * 0.019), weight: .medium)
        let footerParagraph = NSMutableParagraphStyle()
        footerParagraph.alignment = .left
        let footer = NSAttributedString(string: "PHOTOAPPLE  ·  LIFESTYLE & MEMORIES", attributes: [
            .font: footerFont,
            .foregroundColor: secondary,
            .kern: 2.0,
            .paragraphStyle: footerParagraph
        ])
        footer.draw(
            with: CGRect(
                x: left,
                y: size.height * 0.958,
                width: size.width * 0.68,
                height: ceil(footerFont.lineHeight) + 2
            ),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        let numberParagraph = NSMutableParagraphStyle()
        numberParagraph.alignment = .right
        let number = NSAttributedString(string: "NO. 01", attributes: [
            .font: footerFont,
            .foregroundColor: secondary,
            .kern: 2.0,
            .paragraphStyle: numberParagraph
        ])
        number.draw(
            with: CGRect(
                x: size.width * 0.70,
                y: size.height * 0.958,
                width: size.width - left - size.width * 0.70,
                height: ceil(footerFont.lineHeight) + 2
            ),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )
    }

    // MARK: - Film chrome

    private static func drawFilmChrome(in cg: CGContext, size: CGSize, side: CGFloat, template: CollageTemplate) {
        let holeHeight = side * 0.042
        let holeCount = 16
        let holeWidth = size.width / (CGFloat(holeCount) * 1.9)
        let inset = side * 0.035
        let usableWidth = size.width - inset * 2
        let step = (usableWidth - holeWidth) / CGFloat(max(1, holeCount - 1))
        let holeRadius = holeHeight * 0.24
        let holeColor = UIColor(white: 0.93, alpha: 0.88).cgColor

        cg.setFillColor(holeColor)
        for row in 0..<2 {
            let y = row == 0 ? side * 0.030 : size.height - side * 0.030 - holeHeight
            for index in 0..<holeCount {
                let x = inset + CGFloat(index) * step
                let rect = CGRect(x: x, y: y, width: holeWidth, height: holeHeight)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: holeRadius)
                cg.addPath(path.cgPath)
                cg.fillPath()
            }
        }

        let font = UIFont.monospacedSystemFont(ofSize: max(6, side * 0.027), weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let text = NSAttributedString(string: "FILM STRIP  ·  400  ·  35MM", attributes: [
            .font: font,
            .foregroundColor: template.contentColor.withAlphaComponent(0.78),
            .kern: 2.2,
            .paragraphStyle: paragraph
        ])
        let height = ceil(font.lineHeight)
        text.draw(
            with: CGRect(
                x: inset,
                y: size.height - side * 0.030 - holeHeight - height - side * 0.014,
                width: usableWidth,
                height: height + 2
            ),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )
    }

    // MARK: - Fonts

    private static func serifFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }
}