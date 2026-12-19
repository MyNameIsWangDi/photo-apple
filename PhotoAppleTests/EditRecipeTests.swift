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

    // MARK: - Clarity & tool metadata

    @Test func clarityContributesToIdentityAndExtent() {
        var recipe = EditRecipe()
        recipe.clarity = 0.5
        #expect(!recipe.isIdentity)
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
        recipe.clarity = 0
        #expect(recipe.isIdentity)
    }

    @Test func toolMetadataIsComplete() {
        #expect(EditTool.allCases.count == 11)
        let neutralRecipe = EditRecipe()
        for tool in EditTool.allCases {
            #expect(!tool.title.isEmpty)
            #expect(!tool.symbol.isEmpty)
            #expect(tool.range.lowerBound < tool.range.upperBound)
            let neutral = neutralRecipe.neutralValue(for: tool)
            #expect(tool.range.contains(neutral))
            #expect(!tool.displayValue(neutral).isEmpty)
        }
    }

    @Test func clarityClampsToRange() {
        var recipe = EditRecipe()
        recipe.set(99, for: .clarity)
        #expect(recipe.clarity == 1.0)
        recipe.set(-5, for: .clarity)
        #expect(recipe.clarity == 0.0)
    }

    // MARK: - Crop, rotation & flip

    @Test func cropAspectProducesExpectedDimensions() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        var recipe = EditRecipe()
        recipe.cropAspect = .square
        let square = recipe.apply(to: input)
        #expect(square.extent.width == 80)
        #expect(square.extent.height == 80)

        recipe.cropAspect = .portrait4x5
        let portrait = recipe.apply(to: input)
        #expect(portrait.extent.height == 80)
        #expect(portrait.extent.width == 64)
    }

    @Test func rotationSwapsDimensionsAndCycles() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        var recipe = EditRecipe()
        recipe.rotateQuarterTurns = 1
        let rotated = recipe.apply(to: input)
        #expect(rotated.extent.width == 48)
        #expect(rotated.extent.height == 64)

        recipe.rotateQuarterTurns = 2
        let half = recipe.apply(to: input)
        #expect(half.extent.width == 64)
        #expect(half.extent.height == 48)

        recipe.rotateQuarterTurns = 4
        #expect(!recipe.hasCropOrRotation)
        #expect(recipe.isIdentity)
    }

    @Test func flipAffectsIdentityAndCodable() throws {
        var recipe = EditRecipe()
        recipe.flipHorizontal = true
        #expect(!recipe.isIdentity)
        #expect(recipe.hasCropOrRotation)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)

        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 30))
        let output = recipe.apply(to: input)
        #expect(output.extent.width == 40)
        #expect(output.extent.height == 30)
    }

    @Test func orientationMetadataIsComplete() {
        #expect(CropAspect.allCases.count == 6)
        for aspect in CropAspect.allCases {
            #expect(!aspect.title.isEmpty)
        }
        #expect(CropAspect.square.ratio == 1)
        #expect(CropAspect.original.ratio == nil)
        #expect(CropAspect.wide16x9.ratio != nil)
    }

    // MARK: - Grain

    @Test func grainContributesToIdentityAndExtent() {
        var recipe = EditRecipe()
        recipe.grain = 0.4
        #expect(!recipe.isIdentity)

        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 48, height: 32))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)

        recipe.set(99, for: .grain)
        #expect(recipe.grain == 1.0)
        recipe.set(-1, for: .grain)
        #expect(recipe.grain == 0.0)
        #expect(recipe.isIdentity)
    }

    @Test func filmPresetUsesGrain() {
        #expect(EditPreset.film.recipe.grain > 0)
        #expect(EditPreset.original.recipe.grain == 0)
        #expect(EditPreset.clean.recipe.grain == 0)
    }
}