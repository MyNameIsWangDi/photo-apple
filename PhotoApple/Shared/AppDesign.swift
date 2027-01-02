import SwiftUI
import UIKit

/// 全局设计令牌：在保持黑底、直角、亮黄强调的平面视觉基础上，
/// 对齐 Apple HIG 的 44pt 最小触控区域、动态字体、清晰层级与一致间距。
enum AppDesign {
    enum Palette {
        static let background = Color.black
        static let surface = Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0)
        static let dock = Color(red: 8.0 / 255.0, green: 8.0 / 255.0, blue: 10.0 / 255.0)
        /// 系统深色模式黄（与 HIG 强调色一致）。
        static let accent = Color(red: 1.0, green: 214.0 / 255.0, blue: 10.0 / 255.0)
        /// 相机页橙色强调，与修图工作台区分。
        static let cameraAccent = Color(red: 1.0, green: 0.58, blue: 0.0)
        static let textPrimary = Color.white
        static let textSecondary = Color.white.opacity(0.72)
        static let textTertiary = Color.white.opacity(0.58)
        static let textDisabled = Color.white.opacity(0.28)
        static let hairline = Color.white.opacity(0.10)
        static let hairlineStrong = Color.white.opacity(0.16)
        static let softHairline = Color.white.opacity(0.065)
        static let danger = Color(red: 1.0, green: 0.27, blue: 0.23)
        static let scrim = Color.black.opacity(0.72)
    }

    /// 4pt 基准间距阶梯。
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
    }

    enum Layout {
        /// HIG 建议的最小触控目标。
        static let minTap: CGFloat = 44
        static let dockHeight: CGFloat = 56
        static let editorModeBarHeight: CGFloat = 58
        static let panelTabHeight: CGFloat = 44
        static let topBarHeight: CGFloat = 52
        static let primaryButtonHeight: CGFloat = 50
        static let rowHeight: CGFloat = 56
        static let hairlineWidth: CGFloat = 0.5
        static let indicatorHeight: CGFloat = 2.5
    }
}

// MARK: - Dynamic Type

/// 自定义字号仍随系统动态字体缩放，避免密集控制区在大字号下被裁切（配合 lineLimit + minimumScaleFactor）。
private struct AppScaledFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, relativeTo style: Font.TextStyle, design: Font.Design) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    /// 按 HIG Dynamic Type 缩放的自定义字号；默认相对于正文样式。
    func appFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo style: Font.TextStyle = .body,
        design: Font.Design = .default
    ) -> some View {
        modifier(AppScaledFontModifier(size: size, weight: weight, relativeTo: style, design: design))
    }
}

// MARK: - Flat press feedback

/// 直角平面按钮的按压反馈：仅降低透明度，不用缩放、阴影或圆角。
struct FlatPressButtonStyle: ButtonStyle {
    var pressedOpacity: Double = 0.58

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
