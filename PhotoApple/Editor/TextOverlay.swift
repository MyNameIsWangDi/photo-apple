import CoreGraphics
import Foundation
import UIKit

/// 文字/贴纸叠加层的字体风格。
nonisolated enum OverlayFontStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case sans
    case serif
    case rounded
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sans: return "黑体"
        case .serif: return "衬线"
        case .rounded: return "圆体"
        case .mono: return "等宽"
        }
    }

    var symbol: String {
        switch self {
        case .sans: return "textformat"
        case .serif: return "textformat.alt"
        case .rounded: return "textformat.size.larger"
        case .mono: return "character.cursor.ibeam"
        }
    }

    func font(size: CGFloat, weight: UIFont.Weight = .bold) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let design: UIFontDescriptor.SystemDesign
        switch self {
        case .sans: return base
        case .serif: design = .serif
        case .rounded: design = .rounded
        case .mono: design = .monospaced
        }
        guard let descriptor = base.fontDescriptor.withDesign(design) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// 文字/贴纸可选配色。
nonisolated enum OverlayColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case white
    case black
    case cream
    case yellow
    case coral
    case pink
    case sky
    case mint

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "白色"
        case .black: return "黑色"
        case .cream: return "奶油"
        case .yellow: return "明黄"
        case .coral: return "珊瑚"
        case .pink: return "樱粉"
        case .sky: return "天蓝"
        case .mint: return "薄荷"
        }
    }

    var uiColor: UIColor {
        switch self {
        case .white: return UIColor(white: 0.98, alpha: 1)
        case .black: return UIColor(white: 0.06, alpha: 1)
        case .cream: return UIColor(red: 0.98, green: 0.93, blue: 0.82, alpha: 1)
        case .yellow: return UIColor(red: 1.0, green: 0.82, blue: 0.18, alpha: 1)
        case .coral: return UIColor(red: 1.0, green: 0.42, blue: 0.34, alpha: 1)
        case .pink: return UIColor(red: 1.0, green: 0.58, blue: 0.70, alpha: 1)
        case .sky: return UIColor(red: 0.46, green: 0.78, blue: 0.98, alpha: 1)
        case .mint: return UIColor(red: 0.50, green: 0.86, blue: 0.72, alpha: 1)
        }
    }
}

/// 归一化坐标（0...1，原点左上角），与画布尺寸无关，预览与导出共用。
nonisolated struct OverlayPosition: Codable, Equatable, Sendable {
    var x: Double
    var y: Double

    init(x: Double = 0.5, y: Double = 0.5) {
        self.x = min(max(x, 0.04), 0.96)
        self.y = min(max(y, 0.04), 0.96)
    }

    func clamped() -> OverlayPosition {
        OverlayPosition(x: x, y: y)
    }
}

/// 叠加在照片上的一层文字或 emoji 贴纸。
nonisolated struct TextOverlay: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var text: String
    var fontStyle: OverlayFontStyle = .sans
    var color: OverlayColor = .white
    /// 字号：相对照片短边的比例（0.035...0.20）。
    var fontSize: Double = 0.085
    var position: OverlayPosition = OverlayPosition()
    var rotationDegrees: Double = 0
    var hasBackground: Bool = false
    var isSticker: Bool = false

    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func clamped() -> TextOverlay {
        var copy = self
        copy.text = String(text.prefix(60))
        copy.fontSize = min(max(fontSize, 0.035), 0.20)
        copy.rotationDegrees = min(max(rotationDegrees, -45), 45)
        copy.position = position.clamped()
        return copy
    }
}

/// 快捷贴纸：用 emoji 作为可拖动、缩放、旋转的叠加层。
nonisolated struct StickerPreset: Identifiable, Sendable {
    let id: String
    let title: String
    let emoji: String

    static let all: [StickerPreset] = [
        StickerPreset(id: "sparkle", title: "星光", emoji: "✨"),
        StickerPreset(id: "heart", title: "爱心", emoji: "❤️"),
        StickerPreset(id: "fire", title: "火焰", emoji: "🔥"),
        StickerPreset(id: "leaf", title: "绿叶", emoji: "🌿"),
        StickerPreset(id: "sun", title: "太阳", emoji: "☀️"),
        StickerPreset(id: "moon", title: "月亮", emoji: "🌙"),
        StickerPreset(id: "camera", title: "相机", emoji: "📷"),
        StickerPreset(id: "coffee", title: "咖啡", emoji: "☕️"),
        StickerPreset(id: "flower", title: "花朵", emoji: "🌷"),
        StickerPreset(id: "star", title: "星星", emoji: "⭐️")
    ]
}