import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@MainActor
struct EditRecipeTests {
    @Test func defaultRecipeIsIdentity() {
        #expect(EditRecipe().isIdentity)
    }

    @Test func settingValueClampsToRange() {
        var recipe = EditRecipe()
        recipe.set(99, for: .exposure)
        #expect(recipe.exposure == 2.0)
        recipe.set(-99, for: .contrast)
        #expect(recipe.contrast == 0.5)
        recipe.set(12000, for: .temperature)
        #expect(recipe.temperature == 9000)
        #expect(!recipe.isIdentity)
    }

    @Test func neutralValuesRestoreIdentity() {
        var recipe = EditRecipe()
        for tool in EditTool.allCases {
            recipe.set(tool.range.upperBound, for: tool)
        }
        #expect(!recipe.isIdentity)
        for tool in EditTool.allCases {
            recipe.set(recipe.neutralValue(for: tool), for: tool)
        }
        #expect(recipe.isIdentity)
    }

    @Test func codableRoundTrip() throws {
        var recipe = EditRecipe()
        recipe.exposure = 0.7
        recipe.contrast = 1.2
        recipe.temperature = 7200
        recipe.vignette = 0.3

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
    }

    @Test func applyPreservesExtent() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        var recipe = EditRecipe()
        recipe.exposure = 1.2
        recipe.contrast = 1.1
        recipe.shadows = 0.4
        recipe.sharpness = 0.3
        recipe.vignette = 0.5

        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
    }

    // MARK: - Presets

    @Test func presetCountAndIdentity() {
        #expect(EditPreset.allCases.count == 7)
        #expect(EditPreset.original.recipe.isIdentity)
        #expect(EditPreset.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func nonOriginalPresetsChangeImage() {
        for preset in EditPreset.allCases where preset != .original {
            #expect(!preset.recipe.isIdentity, "预设 \(preset.title) 不应为空配方")
        }
    }

    @Test func monoPresetRemovesSaturation() {
        #expect(EditPreset.mono.recipe.saturation == 0)
        #expect(EditPreset.mono.recipe.contrast > 1)
    }

    @Test func allPresetsApplyAndPreserveExtent() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        for preset in EditPreset.allCases {
            let output = preset.recipe.apply(to: input)
            #expect(output.extent == input.extent, "预设 \(preset.title) 改变了输出尺寸")
        }
    }
}