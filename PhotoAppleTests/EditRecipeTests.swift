import CoreGraphics
import CoreImage
import Foundation
import Testing
import UIKit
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
        #expect(EditPreset.allCases.count == 19)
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
        #expect(EditTool.allCases.count == 13)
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

    // MARK: - Preset intensity, portrait & watermark frames

    @Test func presetIntensityKeepsCropWatermarkAndPortrait() {
        var base = EditRecipe()
        base.cropAspect = .square
        base.watermark.style = .magazine
        base.portrait.smooth = 0.5

        let styled = base.applyingStyle(from: EditPreset.film.recipe, intensity: 0.5)
        #expect(styled.cropAspect == .square)
        #expect(styled.watermark.style == .magazine)
        #expect(styled.portrait.smooth == 0.5)
        #expect(styled.grain == EditPreset.film.recipe.grain * 0.5)

        let full = base.applyingStyle(from: EditPreset.film.recipe, intensity: 1)
        #expect(full.exposure == EditPreset.film.recipe.exposure)
        #expect(full.cropAspect == .square)
    }

    @Test func portraitSettingsContributeToRecipeAndCodable() throws {
        var recipe = EditRecipe()
        #expect(recipe.portrait.isIdentity)
        #expect(!recipe.hasPortrait)
        #expect(recipe.isIdentity)

        recipe.portrait = .oneTapBeauty
        #expect(!recipe.portrait.isIdentity)
        #expect(recipe.hasPortrait)
        #expect(!recipe.isIdentity)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.portrait.smooth > 0)
    }

    @Test func liveFrameSkipsGrainAndWatermark() {
        var recipe = EditRecipe()
        recipe.grain = 1
        recipe.exposure = 0.4
        recipe.watermark.style = .polaroid
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 30))
        let frame = recipe.applyingLiveFrame(to: input, face: nil)
        #expect(frame.extent == input.extent)

        var style = EditRecipe()
        style.grain = 1
        let graded = EditRecipe().applyingStyle(from: style, intensity: 0.2)
        #expect(abs(graded.grain - 0.2) < 0.0001)
    }

    @Test func watermarkFrameStylesAreComplete() {
        #expect(WatermarkFrameStyle.allCases.count == 8)
        for style in WatermarkFrameStyle.allCases {
            #expect(!style.title.isEmpty)
            #expect(!style.subtitle.isEmpty)
        }
    }

    // MARK: - Collage

    @Test func collageTemplatesMatchImageCounts() {
        for template in CollageTemplate.allCases {
            #expect(!template.title.isEmpty)
            #expect(!template.subtitle.isEmpty)
            for count in template.imageCountRange {
                let slots = template.slots(count: count)
                #expect(slots.count == count, "\(template.title) 在 \(count) 张时槽位数量不匹配")
                for slot in slots {
                    #expect(slot.minX >= -0.001 && slot.maxX <= 1.001, "\(template.title) 槽位横向越界")
                    #expect(slot.minY >= -0.001 && slot.maxY <= 1.001, "\(template.title) 槽位纵向越界")
                    #expect(slot.width > 0.01 && slot.height > 0.01, "\(template.title) 槽位尺寸过小")
                }
            }
        }
    }

    @Test func collageComposerRendersExpectedAspect() {
        let images = (0..<3).map { _ in
            UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
                UIColor.systemOrange.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            }
        }
        for template in CollageTemplate.allCases where template.supports(count: 3) {
            let output = CollageComposer.render(template: template, images: images, targetWidth: 600)
            #expect(output != nil, "\(template.title) 渲染失败")
            if let output {
                let ratio = output.size.width / output.size.height
                #expect(abs(ratio - template.canvasAspect) < 0.02, "\(template.title) 画幅比例错误")
            }
        }
    }
}