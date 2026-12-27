import CoreGraphics
import Foundation
import UIKit

/// 拼图背景色板：`original` 表示沿用模板自带底色。
nonisolated enum CollagePalette: String, CaseIterable, Identifiable, Sendable {
    case original
    case white
    case cream
    case night
    case blush
    case sage
    case sky

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原色"
        case .white: return "纯白"
        case .cream: return "奶油"
        case .night: return "墨黑"
        case .blush: return "雾粉"
        case .sage: return "鼠尾草"
        case .sky: return "雾蓝"
        }
    }

    var color: UIColor? {
        switch self {
        case .original: return nil
        case .white: return UIColor(white: 0.985, alpha: 1)
        case .cream: return UIColor(red: 0.965, green: 0.94, blue: 0.895, alpha: 1)
        case .night: return UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        case .blush: return UIColor(red: 0.965, green: 0.89, blue: 0.90, alpha: 1)
        case .sage: return UIColor(red: 0.855, green: 0.895, blue: 0.855, alpha: 1)
        case .sky: return UIColor(red: 0.865, green: 0.91, blue: 0.955, alpha: 1)
        }
    }
}

/// 拼图样式微调：间距倍率、圆角倍率与背景色板。
nonisolated struct CollageStyle: Equatable, Sendable {
    /// 槽位间距倍率（0.3...2.0）。
    var gapScale: Double = 1.0
    /// 圆角倍率（0...3.0）。
    var cornerScale: Double = 1.0
    var palette: CollagePalette = .original

    func clamped() -> CollageStyle {
        CollageStyle(
            gapScale: min(max(gapScale, 0.3), 2.0),
            cornerScale: min(max(cornerScale, 0), 3.0),
            palette: palette
        )
    }

    func backgroundColor(for template: CollageTemplate) -> UIColor {
        palette.color ?? template.backgroundColor
    }
}

/// 拼图模板：每个模板给出固定画幅、背景色与 1～9 个槽位的归一化布局。
nonisolated enum CollageTemplate: String, CaseIterable, Identifiable, Hashable, Sendable {
    case grid4
    case hero
    case magazine
    case filmstrip
    case polaroid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid4: return "四宫格"
        case .hero: return "主图拼贴"
        case .magazine: return "杂志封面"
        case .filmstrip: return "胶片条"
        case .polaroid: return "拍立得"
        }
    }

    var subtitle: String {
        switch self {
        case .grid4: return "2–4 张 · 1:1"
        case .hero: return "2–9 张 · 4:5"
        case .magazine: return "3–5 张 · 4:5"
        case .filmstrip: return "3–6 张 · 3:2"
        case .polaroid: return "1–6 张 · 1:1"
        }
    }

    /// 模板支持的图片数量范围。
    var imageCountRange: ClosedRange<Int> {
        switch self {
        case .grid4: return 2...4
        case .hero: return 2...9
        case .magazine: return 3...5
        case .filmstrip: return 3...6
        case .polaroid: return 1...6
        }
    }

    var maxImages: Int { imageCountRange.upperBound }

    func supports(count: Int) -> Bool {
        imageCountRange.contains(count)
    }

    var canvasAspect: CGFloat {
        switch self {
        case .grid4: return 1
        case .hero: return 4.0 / 5.0
        case .magazine: return 4.0 / 5.0
        case .filmstrip: return 3.0 / 2.0
        case .polaroid: return 1
        }
    }

    var padding: CGFloat {
        switch self {
        case .grid4: return 0.03
        case .hero: return 0.035
        case .magazine: return 0.055
        case .filmstrip: return 0.028
        case .polaroid: return 0.06
        }
    }

    var gap: CGFloat {
        switch self {
        case .grid4: return 0.014
        case .hero: return 0.016
        case .magazine: return 0.015
        case .filmstrip: return 0.012
        case .polaroid: return 0.02
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .grid4: return 0.014
        case .hero: return 0.016
        case .magazine: return 0.006
        case .filmstrip: return 0.008
        case .polaroid: return 0.016
        }
    }

    var backgroundColor: UIColor {
        switch self {
        case .grid4:
            return UIColor(red: 0.961, green: 0.949, blue: 0.929, alpha: 1)
        case .hero:
            return UIColor(red: 0.973, green: 0.965, blue: 0.949, alpha: 1)
        case .magazine:
            return UIColor(red: 0.955, green: 0.943, blue: 0.922, alpha: 1)
        case .filmstrip:
            return UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1)
        case .polaroid:
            return UIColor(red: 0.933, green: 0.914, blue: 0.882, alpha: 1)
        }
    }

    var contentColor: UIColor {
        switch self {
        case .filmstrip:
            return UIColor(red: 0.953, green: 0.922, blue: 0.867, alpha: 1)
        case .magazine, .polaroid, .grid4, .hero:
            return UIColor(red: 0.108, green: 0.108, blue: 0.114, alpha: 1)
        }
    }

    var layoutTitle: String {
        switch self {
        case .grid4: return "GRID"
        case .hero: return "COLLAGE"
        case .magazine: return "PHOTO DAILY"
        case .filmstrip: return "FILM STRIP"
        case .polaroid: return "MEMORIES"
        }
    }

    var showsFrameBorder: Bool {
        self == .magazine
    }

    /// 每个槽位的归一化矩形（0～1，原点左上角，y 向下）。
    /// `gapScale` 用于拼图面板里的间距滑杆：1 为模板默认间距。
    func slots(count rawCount: Int, gapScale: CGFloat = 1) -> [CGRect] {
        let count = min(max(rawCount, imageCountRange.lowerBound), imageCountRange.upperBound)
        let pad = padding
        let gap = self.gap * max(0.3, min(gapScale, 2.0))
        var available = CGRect(
            x: pad,
            y: pad,
            width: 1 - pad * 2,
            height: 1 - pad * 2
        )

        switch self {
        case .magazine:
            available.origin.y = 0.145
            available.size.height = 0.795
            return Self.rows(count: count, in: available, gap: gap)
        case .filmstrip:
            return Self.filmSlots(count: count, in: available, gap: gap)
        case .polaroid:
            return Self.polaroidSlots(count: count, in: available, gap: gap)
        case .grid4, .hero:
            break
        }

        switch count {
        case 1:
            return [available]
        case 2:
            return Self.columns(count: 2, in: available, gap: gap)
        case 3:
            let split = Self.splitHorizontal(available, ratio: 0.52, gap: gap)
            let right = Self.splitVertical(split.second, ratio: 0.5, gap: gap)
            return [split.first, right.first, right.second]
        case 4:
            if self == .grid4 {
                return Self.columns(count: 2, in: available, gap: gap)
                    .flatMap { Self.rows(count: 2, in: $0, gap: gap) }
            }
            let split = Self.splitHorizontal(available, ratio: 0.58, gap: gap)
            let right = Self.rows(count: 3, in: split.second, gap: gap)
            return [split.first] + right
        case 5:
            let split = Self.splitHorizontal(available, ratio: 0.56, gap: gap)
            let right = Self.columns(count: 2, in: split.second, gap: gap)
                .flatMap { Self.rows(count: 2, in: $0, gap: gap) }
            return [split.first] + right
        case 6:
            return Self.rows(count: 3, in: available, gap: gap)
                .flatMap { Self.columns(count: 2, in: $0, gap: gap) }
        case 7:
            let split = Self.splitVertical(available, ratio: 0.32, gap: gap)
            let topRow = Self.columns(count: 3, in: split.first, gap: gap)
            let bottomGrid = Self.rows(count: 2, in: split.second, gap: gap)
                .flatMap { Self.columns(count: 2, in: $0, gap: gap) }
            return topRow + bottomGrid
        case 8:
            return Self.rows(count: 4, in: available, gap: gap)
                .flatMap { Self.columns(count: 2, in: $0, gap: gap) }
        default:
            return Self.columns(count: 3, in: available, gap: gap)
                .flatMap { Self.rows(count: 3, in: $0, gap: gap) }
        }
    }

    // MARK: - Slot builders

    private static func splitHorizontal(_ rect: CGRect, ratio: CGFloat, gap: CGFloat) -> (first: CGRect, second: CGRect) {
        let usable = rect.width - gap
        let firstWidth = usable * ratio
        return (
            CGRect(x: rect.minX, y: rect.minY, width: firstWidth, height: rect.height),
            CGRect(x: rect.minX + firstWidth + gap, y: rect.minY, width: usable - firstWidth, height: rect.height)
        )
    }

    private static func splitVertical(_ rect: CGRect, ratio: CGFloat, gap: CGFloat) -> (first: CGRect, second: CGRect) {
        let usable = rect.height - gap
        let firstHeight = usable * ratio
        return (
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: firstHeight),
            CGRect(x: rect.minX, y: rect.minY + firstHeight + gap, width: rect.width, height: usable - firstHeight)
        )
    }

    private static func columns(count: Int, in rect: CGRect, gap: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let totalGap = gap * CGFloat(count - 1)
        let width = (rect.width - totalGap) / CGFloat(count)
        return (0..<count).map { index in
            CGRect(
                x: rect.minX + CGFloat(index) * (width + gap),
                y: rect.minY,
                width: width,
                height: rect.height
            )
        }
    }

    private static func rows(count: Int, in rect: CGRect, gap: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let totalGap = gap * CGFloat(count - 1)
        let height = (rect.height - totalGap) / CGFloat(count)
        return (0..<count).map { index in
            CGRect(
                x: rect.minX,
                y: rect.minY + CGFloat(index) * (height + gap),
                width: rect.width,
                height: height
            )
        }
    }

    private static func filmSlots(count: Int, in rect: CGRect, gap: CGFloat) -> [CGRect] {
        // 胶片条：上下留出齿孔与文字带，中间横向排布画格。
        let frameRect = CGRect(
            x: rect.minX,
            y: rect.minY + rect.height * 0.125,
            width: rect.width,
            height: rect.height * 0.70
        )
        return columns(count: count, in: frameRect, gap: gap)
    }

    private static func polaroidSlots(count: Int, in rect: CGRect, gap: CGFloat) -> [CGRect] {
        let cardGap = gap * 0.45
        let count = max(1, count)
        switch count {
        case 1:
            let width = rect.width * 0.78
            let height = width * 1.18
            let card = CGRect(
                x: rect.midX - width / 2,
                y: rect.midY - height / 2,
                width: width,
                height: height
            )
            return [card]
        case 2:
            let width = (rect.width - cardGap) / 2
            let height = min(rect.height / 1.06, width * 1.24)
            // 两张卡片上下错落 6%，整体高度按 1.06 倍预留并垂直居中，避免下缘越界。
            let y = rect.midY - height * 1.06 / 2
            return [
                CGRect(x: rect.minX, y: y, width: width, height: height),
                CGRect(x: rect.minX + width + cardGap, y: y + height * 0.06, width: width, height: height)
            ]
        case 3:
            let width = (rect.width - cardGap) / 2
            // 两行卡片必须整体落在可用矩形内：上排略微倾斜的余量按 2.04 倍高度预留。
            let height = min(width * 1.22, (rect.height - cardGap) / 2.04)
            let topY = rect.midY - (height * 2 + cardGap) / 2
            let bottomY = topY + height + cardGap
            let topOffset = (rect.width - (width * 2 + cardGap)) / 2
            let bottomOffset = topOffset
            return [
                CGRect(x: rect.minX + topOffset, y: topY, width: width, height: height),
                CGRect(x: rect.minX + topOffset + width + cardGap, y: topY + height * 0.02, width: width, height: height),
                CGRect(x: rect.minX + bottomOffset + width * 0.55, y: bottomY, width: width, height: height)
            ]
        case 4:
            let width = (rect.width - cardGap) / 2
            let height = min((rect.height - cardGap) / 2, width * 1.12)
            let totalHeight = height * 2 + cardGap
            let startY = rect.midY - totalHeight / 2
            var slots: [CGRect] = []
            for row in 0..<2 {
                for column in 0..<2 {
                    slots.append(CGRect(
                        x: rect.minX + CGFloat(column) * (width + cardGap),
                        y: startY + CGFloat(row) * (height + cardGap),
                        width: width,
                        height: height
                    ))
                }
            }
            return slots
        default:
            let width = (rect.width - cardGap) / 2
            let height = min((rect.height - cardGap * 2) / 3, width * 1.12)
            let totalHeight = height * 3 + cardGap * 2
            let startY = max(rect.minY, rect.midY - totalHeight / 2)
            var slots: [CGRect] = []
            for index in 0..<count {
                let row = index / 2
                let column = index % 2
                slots.append(CGRect(
                    x: rect.minX + CGFloat(column) * (width + cardGap),
                    y: startY + CGFloat(row) * (height + cardGap),
                    width: width,
                    height: height
                ))
            }
            return slots
        }
    }
}