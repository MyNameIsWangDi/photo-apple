import CoreGraphics
import UIKit

/// 将水印与画框真正绘制到图片像素上：预览与导出复用同一套布局，保证所见即所得。
enum WatermarkComposer {
    private struct Layout {
        let canvasSize: CGSize
        let imageRect: CGRect
        let captionRect: CGRect
        let headerRect: CGRect?
        let backgroundColor: UIColor
        let textColor: UIColor
        let secondaryTextColor: UIColor
        let accentColor: UIColor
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

            switch layout.style {
            case .magazine:
                drawMagazineHeader(in: layout, settings: settings, date: date, cg: cg)
            case .ticket:
                drawTicketHeader(in: layout, settings: settings, date: date, cg: cg)
            default:
                break
            }

            let photo = UIImage(cgImage: baseCG, scale: 1, orientation: .up)
            photo.draw(in: layout.imageRect.integral)

            // 照片与画框之间的极细分隔线，避免浅色照片与白边融在一起
            let separatorColor: UIColor
            let separatorWidth: CGFloat
            switch layout.style {
            case .white, .polaroid, .magazine, .ticket:
                separatorColor = UIColor.black.withAlphaComponent(0.08)
                separatorWidth = max(1, layout.side * 0.02)
            case .black, .film:
                separatorColor = UIColor.white.withAlphaComponent(0.10)
                separatorWidth = max(1, layout.side * 0.02)
            case .festival:
                separatorColor = layout.accentColor.withAlphaComponent(0.85)
                separatorWidth = max(1, layout.side * 0.032)
            case .none:
                separatorColor = .clear
                separatorWidth = 1
            }
            if separatorColor.cgColor.alpha > 0 {
                cg.setStrokeColor(separatorColor.cgColor)
                cg.setLineWidth(separatorWidth)
                cg.stroke(layout.imageRect)
            }

            drawCaption(in: layout, settings: settings, date: date)

            switch layout.style {
            case .ticket:
                drawTicketPerforation(in: layout, cg: cg)
            case .festival:
                drawFestivalOrnament(in: layout, cg: cg)
            default:
                break
            }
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
                headerRect: nil,
                backgroundColor: isWhite ? UIColor(white: 1.0, alpha: 1) : UIColor(white: 0.03, alpha: 1),
                textColor: isWhite ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1) : UIColor(white: 0.97, alpha: 1),
                secondaryTextColor: isWhite ? UIColor(red: 0.42, green: 0.42, blue: 0.45, alpha: 1) : UIColor(white: 0.72, alpha: 1),
                accentColor: isWhite ? UIColor(red: 0.65, green: 0.16, blue: 0.12, alpha: 1) : UIColor(red: 0.85, green: 0.72, blue: 0.42, alpha: 1),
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
                headerRect: nil,
                backgroundColor: UIColor(red: 0.956, green: 0.941, blue: 0.914, alpha: 1),
                textColor: UIColor(red: 0.17, green: 0.15, blue: 0.13, alpha: 1),
                secondaryTextColor: UIColor(red: 0.50, green: 0.46, blue: 0.41, alpha: 1),
                accentColor: UIColor(red: 0.50, green: 0.46, blue: 0.41, alpha: 1),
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
                headerRect: nil,
                backgroundColor: UIColor(red: 0.035, green: 0.035, blue: 0.04, alpha: 1),
                textColor: UIColor(red: 0.953, green: 0.922, blue: 0.867, alpha: 1),
                secondaryTextColor: UIColor(red: 0.72, green: 0.67, blue: 0.58, alpha: 1),
                accentColor: UIColor(red: 0.93, green: 0.56, blue: 0.26, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .magazine:
            let side = max(1, border * 0.75)
            let header = max(side * 1.9, font * 3.2)
            let band = max(side * 1.15, font * 2.3)
            let canvas = CGSize(width: w + side * 2, height: h + header + band)
            let imageRect = CGRect(x: side, y: header, width: w, height: h)
            let captionRect = CGRect(x: side, y: header + h, width: w, height: band)
            let headerRect = CGRect(x: side, y: 0, width: w, height: header)
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                headerRect: headerRect,
                backgroundColor: UIColor(red: 0.957, green: 0.945, blue: 0.925, alpha: 1),
                textColor: UIColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1),
                secondaryTextColor: UIColor(red: 0.38, green: 0.37, blue: 0.36, alpha: 1),
                accentColor: UIColor(red: 0.76, green: 0.17, blue: 0.12, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .ticket:
            let side = max(1, border * 0.75)
            let top = max(side * 1.5, font * 2.3)
            let band = max(side * 2.0, font * 3.0)
            let canvas = CGSize(width: w + side * 2, height: h + top + band)
            let imageRect = CGRect(x: side, y: top, width: w, height: h)
            let captionRect = CGRect(
                x: side,
                y: top + h + side * 0.58,
                width: w,
                height: max(font * 1.6, band - side * 0.58)
            )
            let headerRect = CGRect(x: side, y: 0, width: w, height: top)
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                headerRect: headerRect,
                backgroundColor: UIColor(red: 0.933, green: 0.894, blue: 0.816, alpha: 1),
                textColor: UIColor(red: 0.18, green: 0.13, blue: 0.09, alpha: 1),
                secondaryTextColor: UIColor(red: 0.42, green: 0.33, blue: 0.25, alpha: 1),
                accentColor: UIColor(red: 0.63, green: 0.17, blue: 0.12, alpha: 1),
                fontSize: font,
                side: side,
                style: style
            )

        case .festival:
            let side = max(1, border * 1.15)
            let band = max(side * 1.75, font * 3.0)
            let canvas = CGSize(width: w + side * 2, height: h + side + band)
            let imageRect = CGRect(x: side, y: side, width: w, height: h)
            let captionRect = CGRect(x: side, y: h + side, width: w, height: band)
            return Layout(
                canvasSize: canvas,
                imageRect: imageRect,
                captionRect: captionRect,
                headerRect: nil,
                backgroundColor: UIColor(red: 0.46, green: 0.07, blue: 0.10, alpha: 1),
                textColor: UIColor(red: 0.96, green: 0.84, blue: 0.56, alpha: 1),
                secondaryTextColor: UIColor(red: 0.90, green: 0.73, blue: 0.45, alpha: 1),
                accentColor: UIColor(red: 0.95, green: 0.80, blue: 0.46, alpha: 1),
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
                headerRect: nil,
                backgroundColor: .black,
                textColor: .white,
                secondaryTextColor: .white,
                accentColor: .white,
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
        let subtitle = settings.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !brand.isEmpty || dateText != nil || !subtitle.isEmpty else { return }

        let horizontalInset = max(8, layout.side * 0.55)
        let textRect = layout.captionRect.insetBy(dx: horizontalInset, dy: 0)
        guard textRect.width > 4 else { return }

        if layout.style == .polaroid {
            let detail = [dateText, subtitle.isEmpty ? nil : subtitle].compactMap { $0 }.joined(separator: "  ·  ")
            drawPolaroidCaption(in: layout, textRect: textRect, brand: brand, dateText: detail.isEmpty ? nil : detail, settings: settings)
            return
        }
        if layout.style == .magazine {
            drawMagazineCaption(in: layout, textRect: textRect, brand: brand, dateText: dateText, subtitle: subtitle, settings: settings)
            return
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = textAlignment(settings.alignment)
        paragraph.lineBreakMode = .byTruncatingTail

        let isMonospaced = layout.style == .film || layout.style == .ticket
        let displayBrand = layout.style == .ticket ? brand.uppercased() : brand
        let brandFont = watermarkFont(size: layout.fontSize, weight: .semibold, style: layout.style)
        let dateFont = watermarkFont(size: layout.fontSize * (isMonospaced ? 0.86 : 0.80), weight: .medium, style: layout.style)
        let brandKern: CGFloat = isMonospaced ? 1.0 : 0.7
        let dateKern: CGFloat = isMonospaced ? 0.8 : 0.5

        let combined = NSMutableAttributedString(string: "")
        if !displayBrand.isEmpty {
            combined.append(NSAttributedString(string: displayBrand, attributes: [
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

        if !subtitle.isEmpty {
            if combined.length > 0 {
                combined.append(NSAttributedString(string: "   ·   ", attributes: [
                    .font: dateFont,
                    .foregroundColor: layout.secondaryTextColor.withAlphaComponent(0.8),
                    .paragraphStyle: paragraph
                ]))
            }
            combined.append(NSAttributedString(string: subtitle, attributes: [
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

    private static func drawMagazineCaption(
        in layout: Layout,
        textRect: CGRect,
        brand: String,
        dateText: String?,
        subtitle: String,
        settings: WatermarkSettings
    ) {
        guard !brand.isEmpty || dateText != nil || !subtitle.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = textAlignment(settings.alignment)
        paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: max(8, layout.fontSize * 0.58), weight: .semibold)
        let combined = NSMutableAttributedString(string: "")
        if !brand.isEmpty {
            combined.append(NSAttributedString(string: brand.uppercased(), attributes: [
                .font: font,
                .foregroundColor: layout.textColor,
                .kern: 2.2,
                .paragraphStyle: paragraph
            ]))
        }
        if let dateText, !dateText.isEmpty {
            if combined.length > 0 {
                combined.append(NSAttributedString(string: "  ·  ", attributes: [
                    .font: font,
                    .foregroundColor: layout.secondaryTextColor.withAlphaComponent(0.7),
                    .paragraphStyle: paragraph
                ]))
            }
            combined.append(NSAttributedString(string: dateText.uppercased(), attributes: [
                .font: font,
                .foregroundColor: layout.secondaryTextColor,
                .kern: 2.0,
                .paragraphStyle: paragraph
            ]))
        }
        if !subtitle.isEmpty {
            if combined.length > 0 {
                combined.append(NSAttributedString(string: "  ·  ", attributes: [
                    .font: font,
                    .foregroundColor: layout.secondaryTextColor.withAlphaComponent(0.7),
                    .paragraphStyle: paragraph
                ]))
            }
            combined.append(NSAttributedString(string: subtitle.uppercased(), attributes: [
                .font: font,
                .foregroundColor: layout.secondaryTextColor,
                .kern: 1.8,
                .paragraphStyle: paragraph
            ]))
        }
        let height = ceil(font.lineHeight)
        let drawRect = CGRect(
            x: textRect.minX,
            y: layout.captionRect.midY - height / 2 + layout.side * 0.10,
            width: textRect.width,
            height: height + 2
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

    // MARK: - Magazine

    private static func drawMagazineHeader(in layout: Layout, settings: WatermarkSettings, date: Date?, cg: CGContext) {
        guard let box = layout.headerRect else { return }
        let brand = settings.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let masthead = brand.isEmpty ? "PHOTOAPPLE" : brand.uppercased()
        let inset = max(8, layout.side * 0.65)
        let mastheadFont = serifFont(size: max(14, layout.fontSize * 1.5), weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byTruncatingTail
        let attributed = NSAttributedString(string: masthead, attributes: [
            .font: mastheadFont,
            .foregroundColor: layout.textColor,
            .kern: 1.6,
            .paragraphStyle: paragraph
        ])
        let mastheadRect = CGRect(
            x: box.minX + inset,
            y: box.minY + box.height * 0.07,
            width: max(10, box.width - inset * 2),
            height: ceil(mastheadFont.lineHeight) + 2
        )
        attributed.draw(with: mastheadRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

        let subtitle = settings.showDate ? formattedDate(date) : "THE PHOTO ISSUE"
        let subFont = UIFont.systemFont(ofSize: max(8, layout.fontSize * 0.46), weight: .semibold)
        let subParagraph = NSMutableParagraphStyle()
        subParagraph.alignment = .left
        let subAttributed = NSAttributedString(string: subtitle.uppercased(), attributes: [
            .font: subFont,
            .foregroundColor: layout.accentColor,
            .kern: 2.6,
            .paragraphStyle: subParagraph
        ])
        let subRect = CGRect(
            x: box.minX + inset,
            y: mastheadRect.maxY + layout.side * 0.08,
            width: max(10, box.width - inset * 2),
            height: ceil(subFont.lineHeight) + 2
        )
        subAttributed.draw(with: subRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

        cg.setStrokeColor(layout.accentColor.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(max(1, layout.side * 0.035))
        cg.move(to: CGPoint(x: box.minX + inset, y: box.maxY - layout.side * 0.22))
        cg.addLine(to: CGPoint(x: box.maxX - inset, y: box.maxY - layout.side * 0.22))
        cg.strokePath()
    }

    // MARK: - Ticket

    private static func drawTicketHeader(in layout: Layout, settings: WatermarkSettings, date: Date?, cg: CGContext) {
        guard let box = layout.headerRect else { return }
        let inset = max(8, layout.side * 0.75)
        let font = UIFont.monospacedSystemFont(ofSize: max(8, layout.fontSize * 0.56), weight: .semibold)
        let leftParagraph = NSMutableParagraphStyle()
        leftParagraph.alignment = .left
        let rightParagraph = NSMutableParagraphStyle()
        rightParagraph.alignment = .right
        let y = box.midY - ceil(font.lineHeight) / 2 - layout.side * 0.12

        let left = NSAttributedString(string: "ADMIT ONE", attributes: [
            .font: font,
            .foregroundColor: layout.accentColor,
            .kern: 2.2,
            .paragraphStyle: leftParagraph
        ])
        left.draw(
            with: CGRect(x: box.minX + inset, y: y, width: box.width * 0.45, height: ceil(font.lineHeight) + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        let brand = settings.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let rightText = settings.showDate ? formattedDate(date) : (brand.isEmpty ? "PHOTOAPPLE" : brand.uppercased())
        let right = NSAttributedString(string: rightText.uppercased(), attributes: [
            .font: font,
            .foregroundColor: layout.secondaryTextColor,
            .kern: 1.6,
            .paragraphStyle: rightParagraph
        ])
        right.draw(
            with: CGRect(x: box.minX + box.width * 0.45, y: y, width: max(10, box.width - box.width * 0.45 - inset), height: ceil(font.lineHeight) + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )

        drawDashedLine(
            cg: cg,
            from: CGPoint(x: box.minX + inset, y: box.maxY - layout.side * 0.18),
            to: CGPoint(x: box.maxX - inset, y: box.maxY - layout.side * 0.18),
            color: layout.secondaryTextColor.withAlphaComponent(0.45),
            lineWidth: max(1, layout.side * 0.035),
            dash: [layout.side * 0.26, layout.side * 0.20]
        )
    }

    private static func drawTicketPerforation(in layout: Layout, cg: CGContext) {
        let side = layout.side
        let lineY = layout.imageRect.maxY + side * 0.25
        let inset = max(8, side * 0.85)
        drawDashedLine(
            cg: cg,
            from: CGPoint(x: inset, y: lineY),
            to: CGPoint(x: layout.canvasSize.width - inset, y: lineY),
            color: layout.secondaryTextColor.withAlphaComponent(0.55),
            lineWidth: max(1, side * 0.045),
            dash: [side * 0.30, side * 0.22]
        )

        let notchRadius = max(2, side * 0.52)
        let notchColor = UIColor(white: 0.03, alpha: 1).cgColor
        cg.setFillColor(notchColor)
        cg.fillEllipse(in: CGRect(x: -notchRadius, y: lineY - notchRadius, width: notchRadius * 2, height: notchRadius * 2))
        cg.fillEllipse(in: CGRect(
            x: layout.canvasSize.width - notchRadius,
            y: lineY - notchRadius,
            width: notchRadius * 2,
            height: notchRadius * 2
        ))
    }

    // MARK: - Festival

    private static func drawFestivalOrnament(in layout: Layout, cg: CGContext) {
        let side = layout.side
        let canvasRect = CGRect(origin: .zero, size: layout.canvasSize)
        cg.setStrokeColor(layout.accentColor.withAlphaComponent(0.85).cgColor)
        cg.setLineWidth(max(1, side * 0.06))
        cg.stroke(canvasRect.insetBy(dx: side * 0.18, dy: side * 0.18))

        cg.setStrokeColor(layout.accentColor.withAlphaComponent(0.45).cgColor)
        cg.setLineWidth(max(1, side * 0.022))
        cg.stroke(canvasRect.insetBy(dx: side * 0.42, dy: side * 0.42))

        let radius = max(2, side * 0.22)
        let corners = [
            CGPoint(x: side * 0.45, y: side * 0.45),
            CGPoint(x: layout.canvasSize.width - side * 0.45, y: side * 0.45),
            CGPoint(x: side * 0.45, y: layout.canvasSize.height - side * 0.52),
            CGPoint(x: layout.canvasSize.width - side * 0.45, y: layout.canvasSize.height - side * 0.52)
        ]
        cg.setFillColor(layout.accentColor.cgColor)
        for point in corners {
            let path = sparklePath(center: point, radius: radius)
            cg.addPath(path)
            cg.fillPath()
        }
        // 顶部中央的小星点，增加节日气氛。
        let topCenter = CGPoint(x: layout.canvasSize.width / 2, y: side * 0.35)
        cg.setFillColor(layout.accentColor.withAlphaComponent(0.75).cgColor)
        for offset in [-side * 0.5, side * 0.5] {
            cg.fillEllipse(in: CGRect(
                x: topCenter.x + offset - radius * 0.28,
                y: topCenter.y - radius * 0.28,
                width: radius * 0.56,
                height: radius * 0.56
            ))
        }
    }

    private static func sparklePath(center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let inner = radius * 0.30
        for index in 0..<8 {
            let angle = -CGFloat.pi / 2 + CGFloat(index) * CGFloat.pi / 4
            let currentRadius = index % 2 == 0 ? radius : inner
            let point = CGPoint(
                x: center.x + cos(angle) * currentRadius,
                y: center.y + sin(angle) * currentRadius
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }

    private static func drawDashedLine(
        cg: CGContext,
        from start: CGPoint,
        to end: CGPoint,
        color: UIColor,
        lineWidth: CGFloat,
        dash: [CGFloat]
    ) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(lineWidth)
        cg.setLineDash(phase: 0, lengths: dash)
        cg.move(to: start)
        cg.addLine(to: end)
        cg.strokePath()
        cg.restoreGState()
    }

    // MARK: - Helpers

    private static func watermarkFont(size: CGFloat, weight: UIFont.Weight, style: WatermarkFrameStyle) -> UIFont {
        switch style {
        case .film, .ticket:
            return .monospacedSystemFont(ofSize: size, weight: weight)
        case .festival:
            return serifFont(size: size, weight: weight)
        default:
            break
        }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    private static func serifFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.serif) {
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