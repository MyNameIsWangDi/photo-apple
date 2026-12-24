import CoreGraphics
import UIKit

/// 将水印与画框真正绘制到图片像素上：预览与导出复用同一套布局，保证所见即所得。
enum WatermarkComposer {
    private struct Layout {
        let canvasSize: CGSize
        let imageRect: CGRect
        let captionRect: CGRect
        let backgroundColor: UIColor
        let textColor: UIColor
        let secondaryTextColor: UIColor
        let fontSize: CGFloat
        let side: CGFloat
        let style: WatermarkFrameStyle
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter
    }()

    // MARK: - Entry

    static func render(_ image: UIImage, settings: WatermarkSettings, date: Date?) -> UIImage {
        guard settings.isEnabled else { return image }
        let normalized = image.normalizedUp()
        guard let cgImage = normalized.cgImage else { return image }

        let baseCG = limited(cgImage: cgImage)
        let pixelSize = CGSize(width: baseCG.width, height: baseCG.height)
        let layout = makeLayout(size: pixelSize, settings: settings)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: layout.canvasSize, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            layout.backgroundColor.setFill()
            cg.fill(CGRect(origin: .zero, size: layout.canvasSize))

            let photo = UIImage(cgImage: baseCG, scale: 1, orientation: .up)
            photo.draw(in: layout.imageRect.integral)

            // 照片与画框之间的极细分隔线，避免浅色照片与白边融在一起
            let separatorColor: UIColor
            switch layout.style {
            case .white, .polaroid:
                separatorColor = UIColor.black.withAlphaComponent(0.08)
            case .black, .film:
                separatorColor = UIColor.white.withAlphaComponent(0.10)
            case .none:
                separatorColor = .clear
            }
            if separatorColor.cgColor.alpha > 0 {
                cg.setStrokeColor(separatorColor.cgColor)
                cg.setLineWidth(max(1, layout.side * 0.02))
                cg.stroke(layout.imageRect)
            }

            drawCaption(in: layout, settings: settings, date: date)
        }
    }

    // MARK: - Layout

    private static func makeLayout(size: CGSize, settings: WatermarkSettings) -> Layout {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let shortSide = min(w, h)
        let border = max(1, shortSide * CGFloat(settings.borderWidth))
        let font = max(11, shortSide * CGFloat(settings.fontSize))
        let style = settings.style

        switch style {
        case .white, .black:
            let side = border
            let band = max(side * 0.95, font * 2.3)
            let canvas = CGSize(width: w + side * 2, height: h + side + band)
            let imageRect = CGRect(x: side, y: side, width: w, height: h)
            let captionRect = CGRect(x: side, y: h + side, width: w, height: band)
            let isWhite = style == .white
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                backgroundColor: isWhite ? UIColor(white: 1.0, alpha: 1) : UIColor(white: 0.03, alpha: 1),
                textColor: isWhite ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1) : UIColor(white: 0.97, alpha: 1),
                secondaryTextColor: isWhite ? UIColor(red: 0.42, green: 0.42, blue: 0.45, alpha: 1) : UIColor(white: 0.72, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .polaroid:
            let side = border * 1.05
            let band = max(side * 2.5, font * 3.4)
            let canvas = CGSize(width: w + side * 2, height: h + side + band)
            let imageRect = CGRect(x: side, y: side, width: w, height: h)
            let captionRect = CGRect(x: side, y: h + side, width: w, height: band)
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                backgroundColor: UIColor(red: 0.956, green: 0.941, blue: 0.914, alpha: 1),
                textColor: UIColor(red: 0.17, green: 0.15, blue: 0.13, alpha: 1),
                secondaryTextColor: UIColor(red: 0.50, green: 0.46, blue: 0.41, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .film:
            let side = max(1, border * 0.55)
            let band = max(side * 1.9, font * 2.0)
            let canvas = CGSize(width: w + side * 2, height: h + side + band)
            let imageRect = CGRect(x: side, y: side, width: w, height: h)
            let captionRect = CGRect(x: side, y: h + side, width: w, height: band)
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                backgroundColor: UIColor(red: 0.035, green: 0.035, blue: 0.04, alpha: 1),
                textColor: UIColor(red: 0.953, green: 0.922, blue: 0.867, alpha: 1),
                secondaryTextColor: UIColor(red: 0.72, green: 0.67, blue: 0.58, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .none:
            let rect = CGRect(origin: .zero, size: size)
            return Layout(
                canvasSize: size,
                imageRect: rect,
                captionRect: rect,
                backgroundColor: .black,
                textColor: .white,
                secondaryTextColor: .white,
                fontSize: font,
                side: border,
                style: style
            )
        }
    }

    // MARK: - Caption

    private static func drawCaption(in layout: Layout, settings: WatermarkSettings, date: Date?) {
        let brand = settings.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let dateText = settings.showDate ? formattedDate(date) : nil
        guard !brand.isEmpty || dateText != nil else { return }

        let horizontalInset = max(8, layout.side * 0.55)
        let textRect = layout.captionRect.insetBy(dx: horizontalInset, dy: 0)
        guard textRect.width > 4 else { return }

        if layout.style == .polaroid {
            drawPolaroidCaption(in: layout, textRect: textRect, brand: brand, dateText: dateText, settings: settings)
            return
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = textAlignment(settings.alignment)
        paragraph.lineBreakMode = .byTruncatingTail

        let isFilm = layout.style == .film
        let brandFont = watermarkFont(size: layout.fontSize, weight: .semibold, style: layout.style)
        let dateFont = watermarkFont(size: layout.fontSize * (isFilm ? 0.86 : 0.80), weight: .medium, style: layout.style)
        let brandKern: CGFloat = isFilm ? 1.0 : 0.7
        let dateKern: CGFloat = isFilm ? 0.8 : 0.5

        let combined = NSMutableAttributedString(string: "")
        if !brand.isEmpty {
            combined.append(NSAttributedString(string: brand, attributes: [
                .font: brandFont,
                .foregroundColor: layout.textColor,
                .kern: brandKern,
                .paragraphStyle: paragraph
            ]))
        }
        if let dateText, !dateText.isEmpty {
            if combined.length > 0 {
                combined.append(NSAttributedString(string: "   ·   ", attributes: [
                    .font: dateFont,
                    .foregroundColor: layout.secondaryTextColor.withAlphaComponent(0.8),
                    .paragraphStyle: paragraph
                ]))
            }
            combined.append(NSAttributedString(string: dateText, attributes: [
                .font: dateFont,
                .foregroundColor: layout.secondaryTextColor,
                .kern: dateKern,
                .paragraphStyle: paragraph
            ]))
        }

        let lineHeight = ceil(max(brandFont.lineHeight, dateFont.lineHeight))
        let drawRect = CGRect(
            x: textRect.minX,
            y: layout.captionRect.midY - lineHeight / 2,
            width: textRect.width,
            height: lineHeight + 2
        )
        combined.draw(with: drawRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    private static func drawPolaroidCaption(
        in layout: Layout,
        textRect: CGRect,
        brand: String,
        dateText: String?,
        settings: WatermarkSettings
    ) {
        let alignment = textAlignment(settings.alignment)
        let brandFont = watermarkFont(size: layout.fontSize * 0.94, weight: .semibold, style: layout.style)
        let dateFont = watermarkFont(size: layout.fontSize * 0.62, weight: .medium, style: layout.style)
        let showsTwoLines = !brand.isEmpty && !(dateText?.isEmpty ?? true)

        if showsTwoLines, let dateText {
            let brandParagraph = NSMutableParagraphStyle()
            brandParagraph.alignment = alignment
            brandParagraph.lineBreakMode = .byTruncatingTail
            let brandString = NSAttributedString(string: brand, attributes: [
                .font: brandFont,
                .foregroundColor: layout.textColor,
                .kern: 1.1,
                .paragraphStyle: brandParagraph
            ])
            let brandHeight = ceil(brandFont.lineHeight)
            let brandRect = CGRect(
                x: textRect.minX,
                y: layout.captionRect.minY + layout.captionRect.height * 0.17,
                width: textRect.width,
                height: brandHeight + 2
            )
            brandString.draw(with: brandRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

            let dateParagraph = NSMutableParagraphStyle()
            dateParagraph.alignment = alignment
            dateParagraph.lineBreakMode = .byTruncatingTail
            let dateString = NSAttributedString(string: dateText, attributes: [
                .font: dateFont,
                .foregroundColor: layout.secondaryTextColor,
                .kern: 1.8,
                .paragraphStyle: dateParagraph
            ])
            let dateRect = CGRect(
                x: textRect.minX,
                y: brandRect.maxY + layout.fontSize * 0.12,
                width: textRect.width,
                height: ceil(dateFont.lineHeight) + 2
            )
            dateString.draw(with: dateRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            return
        }

        let font = brand.isEmpty ? dateFont : brandFont
        let text = brand.isEmpty ? (dateText ?? "") : brand
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let string = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: brand.isEmpty ? layout.secondaryTextColor : layout.textColor,
            .kern: brand.isEmpty ? 1.2 : 1.0,
            .paragraphStyle: paragraph
        ])
        let height = ceil(font.lineHeight)
        let rect = CGRect(
            x: textRect.minX,
            y: layout.captionRect.midY - height / 2,
            width: textRect.width,
            height: height + 2
        )
        string.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    // MARK: - Helpers

    private static func watermarkFont(size: CGFloat, weight: UIFont.Weight, style: WatermarkFrameStyle) -> UIFont {
        if style == .film {
            return .monospacedSystemFont(ofSize: size, weight: weight)
        }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    private static func textAlignment(_ alignment: WatermarkAlignment) -> NSTextAlignment {
        switch alignment {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }

    private static func formattedDate(_ date: Date?) -> String {
        guard let date else { return "" }
        return dateFormatter.string(from: date)
    }

    /// 超大照片（全景 / 高像素）导出水印时限制像素总量，避免离屏位图占用过多内存。
    private static func limited(cgImage: CGImage) -> CGImage {
        let pixels = Int64(cgImage.width) * Int64(cgImage.height)
        let maxPixels: Int64 = 48_000_000
        guard pixels > maxPixels else { return cgImage }

        let factor = sqrt(Double(maxPixels) / Double(pixels))
        let width = max(1, Int((Double(cgImage.width) * factor).rounded(.down)))
        let height = max(1, Int((Double(cgImage.height) * factor).rounded(.down)))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return cgImage
        }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? cgImage
    }
}