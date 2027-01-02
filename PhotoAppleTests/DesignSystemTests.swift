import SwiftUI
import Testing
import UIKit
@testable import PhotoApple

@MainActor
struct DesignSystemTests {
    @Test func layoutTokensMeetHIGMinimumTouchTarget() {
        #expect(AppDesign.Layout.minTap >= 44)
        #expect(AppDesign.Layout.dockHeight >= 44)
        #expect(AppDesign.Layout.editorModeBarHeight >= 44)
        #expect(AppDesign.Layout.panelTabHeight >= 44)
        #expect(AppDesign.Layout.topBarHeight >= 44)
        #expect(AppDesign.Layout.primaryButtonHeight >= 44)
        #expect(AppDesign.Layout.rowHeight >= 44)
        #expect(AppDesign.Layout.indicatorHeight > 0)
    }

    @Test func spacingScaleIsMonotonic() {
        let scale: [CGFloat] = [
            AppDesign.Spacing.xxs,
            AppDesign.Spacing.xs,
            AppDesign.Spacing.sm,
            AppDesign.Spacing.md,
            AppDesign.Spacing.lg,
            AppDesign.Spacing.xl,
            AppDesign.Spacing.xxl
        ]
        #expect(scale == scale.sorted())
        #expect(Set(scale).count == scale.count)
        #expect(scale.first == 2)
        #expect(scale.last == 24)
    }

    @Test func flatYellowIdentityAndSurfaces() {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        let accent = UIColor(AppDesign.Palette.accent)
        #expect(accent.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(abs(red - 1.0) < 0.02)
        #expect(abs(green - (214.0 / 255.0)) < 0.02)
        #expect(abs(blue - (10.0 / 255.0)) < 0.02)
        #expect(alpha > 0.99)

        let background = UIColor(AppDesign.Palette.background)
        #expect(background.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(red < 0.01 && green < 0.01 && blue < 0.01)

        let secondary = UIColor(AppDesign.Palette.textSecondary)
        #expect(secondary.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(alpha >= 0.7, "次要文字需保持足够对比度")
    }
}
