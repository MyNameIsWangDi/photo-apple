import CoreImage
import CoreGraphics
import Foundation
import Testing
@testable import PhotoApple

@Suite("透视校正")
struct PerspectiveTests {
    @Test func identityCornersMatchImageBounds() {
        let extent = CGRect(x: 0, y: 0, width: 200, height: 100)
        let corners = PerspectiveGeometry.corners(settings: PerspectiveSettings(), in: extent)
        #expect(corners.topLeft == CGPoint(x: 0, y: 100))
        #expect(corners.topRight == CGPoint(x: 200, y: 100))
        #expect(corners.bottomLeft == CGPoint(x: 0, y: 0))
        #expect(corners.bottomRight == CGPoint(x: 200, y: 0))
    }

    @Test func verticalPositiveInsetsTopCornersOnly() {
        let extent = CGRect(x: 0, y: 0, width: 100, height: 100)
        let corners = PerspectiveGeometry.corners(
            settings: PerspectiveSettings(vertical: 1, horizontal: 0),
            in: extent
        )
        #expect(abs(corners.topLeft.x - 18) < 0.001)
        #expect(abs(corners.topRight.x - 82) < 0.001)
        #expect(abs(corners.topLeft.y - 100) < 0.001)
        #expect(abs(corners.bottomLeft.x) < 0.001)
        #expect(abs(corners.bottomRight.x - 100) < 0.001)
    }

    @Test func verticalNegativeInsetsBottomCorners() {
        let extent = CGRect(x: 0, y: 0, width: 100, height: 100)
        let corners = PerspectiveGeometry.corners(
            settings: PerspectiveSettings(vertical: -0.5, horizontal: 0),
            in: extent
        )
        #expect(abs(corners.topLeft.x) < 0.001)
        #expect(abs(corners.topRight.x - 100) < 0.001)
        #expect(abs(corners.bottomLeft.x - 9) < 0.001)
        #expect(abs(corners.bottomRight.x - 91) < 0.001)
    }

    @Test func horizontalPositiveInsetsLeftCornersVertically() {
        let extent = CGRect(x: 0, y: 0, width: 100, height: 100)
        let corners = PerspectiveGeometry.corners(
            settings: PerspectiveSettings(vertical: 0, horizontal: 1),
            in: extent
        )
        // 左边缘变短：上左向下收 18，下左向上收 18；右边缘保持满高。
        #expect(abs(corners.topLeft.y - 82) < 0.001)
        #expect(abs(corners.bottomLeft.y - 18) < 0.001)
        #expect(abs(corners.topRight.y - 100) < 0.001)
        #expect(abs(corners.bottomRight.y) < 0.001)
    }

    @Test func settingsClampExtremeValues() {
        let clamped = PerspectiveSettings(vertical: 99, horizontal: -99).sanitized()
        #expect(clamped.vertical == 1)
        #expect(clamped.horizontal == -1)
        #expect(clamped.isEnabled)
        #expect(!PerspectiveSettings().isEnabled)
    }

    @Test func correctedOutputKeepsInputExtent() {
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 96, height: 64))
        let settings = PerspectiveSettings(vertical: 0.6, horizontal: -0.3)
        let output = PerspectiveGeometry.corrected(input, settings: settings)
        #expect(output.extent == input.extent)

        let identical = PerspectiveGeometry.corrected(input, settings: PerspectiveSettings())
        #expect(identical.extent == input.extent)
    }

    @Test func recipeAppliesPerspectiveAndColorOnlyStripsIt() throws {
        var recipe = EditRecipe()
        #expect(!recipe.hasPerspective)
        #expect(!recipe.hasCropOrRotation)
        recipe.perspective = PerspectiveSettings(vertical: 0.7, horizontal: 0.2)
        #expect(recipe.hasPerspective)
        #expect(recipe.hasCropOrRotation)
        #expect(!recipe.isIdentity)

        let input = CIImage(color: CIColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 80, height: 60))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)

        let colorOnly = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(!colorOnly.hasPerspective)
        #expect(colorOnly.perspective == PerspectiveSettings())
    }

    @Test func recipeCodableRoundTripAndLegacyDecodeWithoutPerspective() throws {
        var recipe = EditRecipe()
        recipe.straighten = 4
        recipe.perspective = PerspectiveSettings(vertical: -0.4, horizontal: 0.6)
        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.hasPerspective)

        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "perspective")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(EditRecipe.self, from: legacyData)
        #expect(!legacy.hasPerspective)
        #expect(abs(legacy.straighten - 4) < 0.001)
    }
}
